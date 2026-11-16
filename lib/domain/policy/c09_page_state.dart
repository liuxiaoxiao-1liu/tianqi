import '../../core/result.dart';
import '../models/forecast_data.dart';
import '../models/page_state.dart';

/// C-09 页面状态合成。
///
/// 三个数据源 × 各自的 5 种状态（loading/fresh/stale/error/absent），
/// 必须收敛成一个 UI 状态，避免指数级分支。
///
/// 规则：
/// 1. forecast == error && 无缓存 → FATAL + 重试；
/// 2. forecast == loading && 无缓存 → LOADING；
/// 3. forecast ∈ {fresh, stale} → READY，并给 aqi/minutely/stale 打降级标记；
/// 4. 否则（forecast error 但有缓存）→ READY + STALE + 重试。
PageState composePageState({
  required Map<SourceKind, SourceStatus> statuses,
  required bool hasForecastCache,
  required PageData? data,
}) {
  final forecast = statuses[SourceKind.forecast] ?? SourceStatus.absent;
  final aqi = statuses[SourceKind.aqi] ?? SourceStatus.absent;
  final minutely = statuses[SourceKind.minutely] ?? SourceStatus.absent;
  final alerts = statuses[SourceKind.alerts] ?? SourceStatus.absent;
  final indices = statuses[SourceKind.indices] ?? SourceStatus.absent;
  final aqiTrend = statuses[SourceKind.aqiTrend] ?? SourceStatus.absent;

  var degraded = data?.degraded ?? const DegradedFlags();

  // 1. 唯一致命项
  if (forecast == SourceStatus.error && !hasForecastCache) {
    return PageState(
      mode: PageMode.fatal,
      degraded: degraded,
      showRetry: true,
      data: data,
      statuses: statuses,
      message: '数据暂时获取失败',
    );
  }

  // 2. 冷启动骨架
  if (forecast == SourceStatus.loading && !hasForecastCache) {
    return PageState(
      mode: PageMode.loading,
      degraded: degraded,
      data: data,
      statuses: statuses,
    );
  }

  // 3./4. 有数据可渲染
  if (aqi == SourceStatus.error || aqi == SourceStatus.absent) {
    degraded = degraded.add(DegradedFlag.aqi);
  }
  if (minutely == SourceStatus.error) {
    degraded = degraded.add(DegradedFlag.minutely);
  }
  if (alerts == SourceStatus.error) {
    degraded = degraded.add(DegradedFlag.alerts);
  }
  if (indices == SourceStatus.error) {
    degraded = degraded.add(DegradedFlag.indices);
  }
  if (aqiTrend == SourceStatus.error) {
    degraded = degraded.add(DegradedFlag.aqiTrend);
  }
  final anyStale = statuses.values.any((s) => s == SourceStatus.stale);
  if (anyStale) {
    degraded = degraded.add(DegradedFlag.stale);
  }

  final needsRetry = forecast == SourceStatus.error && hasForecastCache;

  return PageState(
    mode: PageMode.ready,
    degraded: degraded,
    showRetry: needsRetry,
    data: data,
    statuses: statuses,
  );
}

/// 便捷：从 Result 映射成状态（C-03 → C-09 的桥）。
SourceStatus statusFromResult<T>({
  required Result<T> result,
  required bool hasCache,
  required bool wasStaleFromCache,
}) {
  if (hasCache && wasStaleFromCache) return SourceStatus.stale;
  if (result.isOk) return SourceStatus.fresh;
  return hasCache ? SourceStatus.stale : SourceStatus.error;
}
