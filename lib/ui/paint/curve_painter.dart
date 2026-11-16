// U-01 的 CustomPainter 封装：曲线 + 渐变填充 + 数据点。
import 'package:flutter/foundation.dart' show listEquals;

import '../material.dart';
import 'u01_curve.dart';

/// 温度曲线画笔。
///
/// 只在点集或颜色变化时重绘（U-05：数据不变不重建 Path）。
class TemperatureCurvePainter extends CustomPainter {
  const TemperatureCurvePainter({
    required this.points,
    required this.lineColor,
    required this.fillColor,
    this.dotColor,
    this.strokeWidth = 2,
    this.showDots = true,
  });

  final List<Offset> points;
  final Color lineColor;
  final Color fillColor;
  final Color? dotColor;
  final double strokeWidth;
  final bool showDots;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;

    final fillPath = buildFillPath(points, bottom: size.height);
    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[fillColor, fillColor.withValues(alpha: 0)],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawPath(fillPath, fillPaint);

    final linePaint = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(buildCurvePath(points), linePaint);

    if (showDots) {
      final dotPaint = Paint()..color = dotColor ?? lineColor;
      for (final point in points) {
        canvas.drawCircle(point, 2.4, dotPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant TemperatureCurvePainter oldDelegate) {
    return !listEquals(points, oldDelegate.points) ||
        lineColor != oldDelegate.lineColor ||
        fillColor != oldDelegate.fillColor ||
        dotColor != oldDelegate.dotColor ||
        strokeWidth != oldDelegate.strokeWidth ||
        showDots != oldDelegate.showDots;
  }
}
