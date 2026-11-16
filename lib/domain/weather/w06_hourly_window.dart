import '../models/hour_point.dart';
import '../time/t01_time_base.dart';

/// W-06 逐小时窗口切片的结果。
class HourWindow {
  const HourWindow({
    required this.startIndex,
    required this.points,
    required this.requestedCount,
  });

  final int startIndex;
  final List<HourPoint> points;
  final int requestedCount;

  /// 数据不足 count（UI 显示「预报缺段」）。
  bool get isShort => points.length < requestedCount;
  int get shortBy => requestedCount - points.length;
  bool get isEmpty => points.isEmpty;
}

/// W-06 逐小时窗口切片。
///
/// 从「当前整点」开始取 [count] 点；now 正好整点或整点后 59 秒都含当前点。
/// 复杂度：O(log n + k)。
HourWindow hourlyWindow({
  required List<HourPoint> hourly,
  required int now,
  required String tz,
  required TimeBase timeBase,
  int count = 24,
}) {
  if (count <= 0 || hourly.isEmpty) {
    return HourWindow(
      startIndex: 0,
      points: const [],
      requestedCount: count < 0 ? 0 : count,
    );
  }
  final target = timeBase.hourStart(now, tz);
  final i = lowerBoundTime(hourly, target);
  final end = (i + count) > hourly.length ? hourly.length : i + count;
  final slice = i >= hourly.length ? <HourPoint>[] : hourly.sublist(i, end);
  return HourWindow(startIndex: i, points: slice, requestedCount: count);
}

/// 第一个 `time >= target` 的下标（数组严格递增）。
int lowerBoundTime(List<HourPoint> points, int target) {
  var lo = 0;
  var hi = points.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (points[mid].time < target) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  return lo;
}
