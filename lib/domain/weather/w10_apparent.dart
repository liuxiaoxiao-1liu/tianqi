import 'dart:math' as math;

/// W-10 体感温度兜底（Steadman）。
///
/// 仅在接口 `apparent_temperature` 为 null 时使用；两套值不混用、不平均。
double apparentTemperatureSteadman({
  required double tempC,
  required double rhPct,
  required double windKmh,
}) {
  final vMs = windKmh / 3.6;
  final e = (rhPct / 100) * 6.105 * math.exp(17.27 * tempC / (237.7 + tempC));
  return tempC + 0.33 * e - 0.7 * vMs - 4.0;
}

/// 取接口值优先、缺失才兜底的入口。
double resolveApparent({
  required double tempC,
  required double rhPct,
  required double windKmh,
  double? apiApparentC,
}) {
  if (apiApparentC != null && apiApparentC.isFinite) return apiApparentC;
  return apparentTemperatureSteadman(
    tempC: tempC,
    rhPct: rhPct,
    windKmh: windKmh,
  );
}
