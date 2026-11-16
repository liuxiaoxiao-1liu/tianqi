import 'forecast_data.dart';

/// 页面模式（C-09）。
enum PageMode {
  /// 首屏骨架。
  loading,

  /// 有数据可渲染（可为 stale）。
  ready,

  /// 无缓存且预报失败：错误页 + 重试。
  fatal,
}

/// 每个数据源的状态（C-03/C-09）。
enum SourceStatus { loading, fresh, stale, error, absent }

/// C-09 的输出：三源收敛后的单一页面状态。
class PageState {
  const PageState({
    required this.mode,
    this.degraded = const DegradedFlags(),
    this.showRetry = false,
    this.data,
    this.statuses = const {},
    this.message,
  });

  final PageMode mode;
  final DegradedFlags degraded;
  final bool showRetry;
  final PageData? data;

  /// 诊断用：每个源的状态。
  final Map<SourceKind, SourceStatus> statuses;

  /// FATAL 时的提示文案 key。
  final String? message;

  bool get isReady => mode == PageMode.ready;
  bool get isFatal => mode == PageMode.fatal;
  bool get isLoading => mode == PageMode.loading;

  PageState copyWith({
    PageMode? mode,
    DegradedFlags? degraded,
    bool? showRetry,
    PageData? data,
    Map<SourceKind, SourceStatus>? statuses,
    String? message,
  }) => PageState(
    mode: mode ?? this.mode,
    degraded: degraded ?? this.degraded,
    showRetry: showRetry ?? this.showRetry,
    data: data ?? this.data,
    statuses: statuses ?? this.statuses,
    message: message ?? this.message,
  );
}

/// 三类数据源（C-09：只有 forecast 是致命项）。
enum SourceKind { forecast, aqi, minutely, alerts, indices, aqiTrend }
