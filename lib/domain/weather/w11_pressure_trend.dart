import '../models/hour_point.dart';

/// 气压趋势（W-11）。
enum PressureTrend { rising, falling, steady, unknown }

class PressureDelta {
  const PressureDelta({required this.deltaHpa, required this.trend});

  final double? deltaHpa;
  final PressureTrend trend;

  bool get isUnknown => trend == PressureTrend.unknown;
}

/// W-11 气压 3 小时变压趋势。
///
/// 任一值缺失 → unknown（不显示，不猜）。
PressureDelta pressureTrend({
  required List<HourPoint> hourly,
  required int now,
}) {
  if (hourly.isEmpty) {
    return const PressureDelta(deltaHpa: null, trend: PressureTrend.unknown);
  }

  final current = _latestAtOrBefore(hourly, now);
  if (current == null || current.pressureHpa == null) {
    return const PressureDelta(deltaHpa: null, trend: PressureTrend.unknown);
  }
  final threeHoursAgo = _latestAtOrBefore(hourly, now - 3 * 3600);
  if (threeHoursAgo == null || threeHoursAgo.pressureHpa == null) {
    return const PressureDelta(deltaHpa: null, trend: PressureTrend.unknown);
  }
  // 数据不足 3 小时（两个点落在同一时刻）也视为缺值。
  if (threeHoursAgo.time > now - 3 * 3600 + 900) {
    return const PressureDelta(deltaHpa: null, trend: PressureTrend.unknown);
  }

  final delta = current.pressureHpa! - threeHoursAgo.pressureHpa!;
  final trend = delta >= 1.5
      ? PressureTrend.rising
      : delta <= -1.5
      ? PressureTrend.falling
      : PressureTrend.steady;
  return PressureDelta(deltaHpa: delta, trend: trend);
}

HourPoint? _latestAtOrBefore(List<HourPoint> hourly, int t) {
  HourPoint? best;
  for (final p in hourly) {
    if (p.time <= t) {
      if (best == null || p.time > best.time) best = p;
    }
  }
  return best;
}
