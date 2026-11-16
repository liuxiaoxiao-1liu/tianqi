import 'dart:math' as math;

/// W-04 昼夜判定与太阳高度角（NOAA 简化式）。
///
/// 用途：不盲信接口的 `is_day`，用太阳高度角交叉校验；同时给「日出日落进度」提供几何量。
class SunPosition {
  const SunPosition({required this.isDay, required this.elevationDeg});

  final bool isDay;
  final double elevationDeg;
}

class SolarCalculator {
  const SolarCalculator();

  /// 太阳高度角（度）。`t` 为 epoch 秒。
  double elevationDeg(int t, double lat, double lon) {
    final n = _dayOfYear(t);
    final decl = 23.44 * math.sin(_rad(360 / 365 * (284 + n)));
    final b = _rad(360 / 365 * (n - 81));
    final eot =
        9.87 * math.sin(2 * b) - 7.53 * math.cos(b) - 1.5 * math.sin(b); // 分钟
    final utcHour = t / 3600.0;
    final lst = utcHour + lon / 15.0 + eot / 60.0;
    final hAngle = _rad(15 * (lst - 12));
    final sinE =
        math.sin(_rad(lat)) * math.sin(_rad(decl)) +
        math.cos(_rad(lat)) * math.cos(_rad(decl)) * math.cos(hAngle);
    return _deg(math.asin(sinE.clamp(-1.0, 1.0)));
  }

  /// 判定昼夜：民用日出阈值 -0.833°（含大气折射与日面半径）。
  SunPosition position(int t, double lat, double lon, {bool? apiIsDay}) {
    final e = elevationDeg(t, lat, lon);
    final day = e > -0.833;
    // 与接口不一致且差异显著（|E| > 2°）时以太阳高度角为准（并打点）。
    if (apiIsDay != null && apiIsDay != day && e.abs() > 2) {
      return SunPosition(isDay: day, elevationDeg: e);
    }
    return SunPosition(isDay: apiIsDay ?? day, elevationDeg: e);
  }

  static int _dayOfYear(int t) {
    final dt = DateTime.fromMillisecondsSinceEpoch(t * 1000, isUtc: true);
    return dt.difference(DateTime.utc(dt.year)).inDays + 1;
  }

  static double _rad(double deg) => deg * math.pi / 180;
  static double _deg(double rad) => rad * 180 / math.pi;
}
