import '../models/hour_point.dart';

/// 曲线坐标（域层自有的点类型，避免依赖 Flutter 的 `Offset`）。
class CurvePoint {
  const CurvePoint(this.x, this.y);

  final double x;
  final double y;

  @override
  bool operator ==(Object other) =>
      other is CurvePoint && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(x, y);

  @override
  String toString() => 'CurvePoint($x, $y)';
}

/// W-07 温度曲线坐标映射。
///
/// 纵轴用**窗口内**极值而不是绝对零点：天气曲线关注相对起伏，用绝对零点会把曲线压平。
/// 输出与输入等长、顺序一致；全等温时 span 兜底为 1e-6 防止除零。
List<CurvePoint> mapTemperatureCurve({
  required List<HourPoint> points,
  required double width,
  required double height,
  double padLeft = 0,
  double padRight = 0,
  double padTop = 0,
  double padBottom = 0,
}) {
  if (points.isEmpty) return const [];
  final temps = points.map((p) => p.tempC).toList();
  final valid = temps
      .where((e) => e != null && e.isFinite)
      .cast<double>()
      .toList();
  // 全缺失：压成中线，不让 UI 抛异常。
  if (valid.isEmpty) {
    final midY = padTop + (height - padTop - padBottom) / 2;
    return List<CurvePoint>.generate(
      points.length,
      (i) => CurvePoint(_x(i, points, width, padLeft, padRight), midY),
    );
  }

  final tMax = valid.reduce((a, b) => a > b ? a : b);
  final tMin = valid.reduce((a, b) => a < b ? a : b);
  final span = (tMax - tMin).abs() < 1e-6 ? 1e-6 : (tMax - tMin);
  final usableH = height - padTop - padBottom;

  return List<CurvePoint>.generate(points.length, (i) {
    final x = _x(i, points, width, padLeft, padRight);
    final temp = temps[i];
    // 缺失点用前一个有效值（保持曲线连续），没有前值则用窗口均值。
    final effective = temp ?? _nearestValid(temps, i) ?? tMin;
    final y = padTop + (tMax - effective) / span * usableH;
    return CurvePoint(x, y);
  });
}

double _x(
  int i,
  List<HourPoint> points,
  double width,
  double padLeft,
  double padRight,
) {
  if (points.length == 1) return padLeft;
  final t0 = points.first.time;
  final t1 = points.last.time;
  final span = (t1 - t0).abs() < 1e-6 ? 1e-6 : (t1 - t0);
  final t = points[i].time;
  return padLeft + (t - t0) / span * (width - padLeft - padRight);
}

double? _nearestValid(List<double?> temps, int index) {
  for (var d = 1; d < temps.length; d++) {
    final before = index - d;
    if (before >= 0 && temps[before] != null) return temps[before];
    final after = index + d;
    if (after < temps.length && temps[after] != null) return temps[after];
  }
  return null;
}
