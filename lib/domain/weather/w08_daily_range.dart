/// W-08 日温区间归一化。
///
/// 7 天温度条各日的高低温暖色段要**跨天可比**，所以用整周的极值做分母。
class DailyRange {
  const DailyRange(this.l, this.r);

  /// 低温位置，∈ [0,1]。
  final double l;

  /// 高温位置，∈ [0,1]。
  final double r;

  double get width => (r - l).abs();
}

List<DailyRange> normalizeDailyRanges({
  required List<double?> mins,
  required List<double?> maxs,
}) {
  final n = mins.length < maxs.length ? mins.length : maxs.length;
  if (n == 0) return const [];

  // min > max 属数据异常：交换并打点（不抛异常，不丢天）。
  final lows = <double>[];
  final highs = <double>[];
  for (var i = 0; i < n; i++) {
    final a = mins[i];
    final b = maxs[i];
    if (a == null || b == null) {
      lows.add(double.nan);
      highs.add(double.nan);
      continue;
    }
    lows.add(a <= b ? a : b);
    highs.add(a <= b ? b : a);
  }

  final validLows = lows.where((e) => !e.isNaN).toList();
  final validHighs = highs.where((e) => !e.isNaN).toList();
  if (validLows.isEmpty || validHighs.isEmpty) return const [];

  final lo = validLows.reduce((a, b) => a < b ? a : b);
  final hi = validHighs.reduce((a, b) => a > b ? a : b);
  final span = (hi - lo).abs() < 1e-6 ? 1e-6 : (hi - lo);

  return List<DailyRange>.generate(n, (i) {
    if (lows[i].isNaN || highs[i].isNaN) return const DailyRange(0.5, 0.5);
    return DailyRange((lows[i] - lo) / span, (highs[i] - lo) / span);
  });
}
