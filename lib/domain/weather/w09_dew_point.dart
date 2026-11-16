import 'dart:math' as math;

/// W-09 露点（Magnus）。
///
/// 这是**水面**系数，`T < 0°C` 时对冰面略偏（约 0.3°C），文档标注该偏差，
/// 不引入第二套公式（用户感知不到）。
double dewPointMagnus(double t, double rh) {
  const a = 17.62;
  const b = 243.12;
  // ln(0) 会 -inf：湿度先钳到 [1, 100]
  final rhc = rh.clamp(1.0, 100.0);
  final gamma = math.log(rhc / 100) + (a * t) / (b + t);
  final td = (b * gamma) / (a - gamma);
  return td.clamp(-80.0, 60.0);
}
