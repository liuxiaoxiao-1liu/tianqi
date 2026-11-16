import '../models/weather_alert.dart';

/// S-07 预警合并与排序。
///
/// 去重键 = (event_code, 生效开始时间取整到小时)。
/// 排序：严重级降序 → 同级别按生效时间升序 → 同时间按标题字典序（稳定）。
/// 展示上限：首屏 1 条（最高级）+「还有 N 条」。
class AlertMergeResult {
  const AlertMergeResult({required this.alerts, required this.overflowCount});

  final List<WeatherAlert> alerts;

  /// 超出首屏展示条数（UI 显示「还有 N 条」）。
  final int overflowCount;

  WeatherAlert? get top => alerts.isEmpty ? null : alerts.first;
}

AlertMergeResult mergeAlerts(
  List<WeatherAlert> alerts, {
  required int now,
  int displayLimit = 1,
  int endOfDedupHour = 3600,
}) {
  // 1. 过期过滤（接口可能仍返回已过期预警）
  final active = alerts.where((a) => a.endAt == 0 || a.endAt >= now).toList();

  // 2. 去重：(event_code, startAt 取整到小时)，保留信息更全的（描述更长者优先）
  final byKey = <String, WeatherAlert>{};
  for (final a in active) {
    final hourBucket = (a.startAt ~/ endOfDedupHour) * endOfDedupHour;
    final key = '${a.eventCode}|$hourBucket';
    final existing = byKey[key];
    if (existing == null ||
        a.description.length > existing.description.length) {
      byKey[key] = a;
    }
  }

  // 3. 排序
  final merged = byKey.values.toList()
    ..sort((a, b) {
      final bySeverity = b.severity.weight.compareTo(a.severity.weight);
      if (bySeverity != 0) return bySeverity;
      final byStart = a.startAt.compareTo(b.startAt);
      if (byStart != 0) return byStart;
      return a.title.compareTo(b.title);
    });

  final overflow = merged.length > displayLimit
      ? merged.length - displayLimit
      : 0;
  return AlertMergeResult(alerts: merged, overflowCount: overflow);
}

/// 是否存在生效中的预警（W-16 让位判定用）。
bool hasActiveDisplacingAlert(List<WeatherAlert> alerts, {required int now}) =>
    alerts.any((a) => a.isActiveAt(now) && a.severity.displacesAdvice);
