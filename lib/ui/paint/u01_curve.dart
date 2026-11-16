// U-01 温度曲线绘制（Catmull-Rom → 三次贝塞尔）
// 规格：曲线必须过每个数据点；首尾镜像延拓；控制点 y 钳制在相邻两点 y 区间内（过冲保护 ≤5%）。
import 'dart:ui' show Offset, Path;

/// 把一串屏幕坐标点转成一条**穿过每个点**的平滑三次贝塞尔曲线。
///
/// 算法：Catmull-Rom（tension = 1/6）→ 三次贝塞尔。
/// - 首尾用镜像延拓（p[-1] = 2p0 - p1，p[n] = 2p[n-1] - p[n-2]），保证首尾切线有限；
/// - 控制点 C1/C2 的 y 被钳制在相邻两点 y 的区间内，因此曲线不会过冲出真实高低温；
/// - n < 2 时退化为点/短线，不抛异常。
Path buildCurvePath(List<Offset> points, {double tension = 1 / 6}) {
  final path = Path();
  if (points.isEmpty) return path;

  final first = points.first;
  path.moveTo(first.dx, first.dy);
  if (points.length == 1) {
    // 退化：一个点画成零长度线段，调用方仍可用它做圆点。
    path.lineTo(first.dx, first.dy);
    return path;
  }

  final lastIndex = points.length - 1;
  for (var i = 0; i < lastIndex; i++) {
    final p1 = points[i];
    final p2 = points[i + 1];
    final p0 = i == 0
        ? Offset(2 * p1.dx - p2.dx, 2 * p1.dy - p2.dy)
        : points[i - 1];
    final p3 = i + 2 <= lastIndex
        ? points[i + 2]
        : Offset(2 * p2.dx - p1.dx, 2 * p2.dy - p1.dy);

    final c1 = Offset(
      p1.dx + (p2.dx - p0.dx) * tension,
      _clampToPair(p1.dy + (p2.dy - p0.dy) * tension, p1.dy, p2.dy),
    );
    final c2 = Offset(
      p2.dx - (p3.dx - p1.dx) * tension,
      _clampToPair(p2.dy - (p3.dy - p1.dy) * tension, p1.dy, p2.dy),
    );

    path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
  }
  return path;
}

/// 在曲线路径下方补出闭合的填充区域：曲线 → 右下 → 左下 → 闭合。
///
/// [bottom] 是填充底边的 y 坐标（通常是画布高度）。
Path buildFillPath(
  List<Offset> points, {
  double bottom = 0,
  double tension = 1 / 6,
}) {
  final path = buildCurvePath(points, tension: tension);
  if (points.isEmpty) return path;
  final first = points.first;
  final last = points.last;
  path.lineTo(last.dx, bottom);
  path.lineTo(first.dx, bottom);
  path.close();
  return path;
}

/// 曲线取样的极小值保护：y 只能落在相邻两点之间。
double _clampToPair(double value, double a, double b) {
  final lo = a < b ? a : b;
  final hi = a < b ? b : a;
  if (value < lo) return lo;
  if (value > hi) return hi;
  return value;
}
