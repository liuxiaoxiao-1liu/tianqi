/// 逐日点（docs/05-接口与数据契约.md）。`sunrise`/`sunset` 在极昼极夜可为 null（W-12）。
class DayPoint {
  const DayPoint({
    required this.time,
    this.code,
    this.tMaxC,
    this.tMinC,
    this.sunrise,
    this.sunset,
    this.uvMax,
    this.probMaxPct,
    this.windMaxKmh,
    this.daylightSec,
  });

  final int time;
  final int? code;
  final double? tMaxC;
  final double? tMinC;
  final int? sunrise;
  final int? sunset;
  final double? uvMax;
  final int? probMaxPct;
  final double? windMaxKmh;

  /// 接口给的当日日照秒数（`daylight_duration`）。
  ///
  /// 实测（2026-11）：极昼 = 86400；极夜 = 0；且此时 `sunrise == sunset == 当地 00:00`。
  /// 只靠 sunrise/sunset 无法区分极昼与极夜，所以这个字段是 W-12 的首选依据。
  final int? daylightSec;

  static Map<String, dynamic> listToJson(List<DayPoint> points) => {
    'time': points.map((p) => p.time).toList(),
    'weather_code': points.map((p) => p.code).toList(),
    'temperature_2m_max': points.map((p) => p.tMaxC).toList(),
    'temperature_2m_min': points.map((p) => p.tMinC).toList(),
    'sunrise': points.map((p) => p.sunrise).toList(),
    'sunset': points.map((p) => p.sunset).toList(),
    'uv_index_max': points.map((p) => p.uvMax).toList(),
    'precipitation_probability_max': points.map((p) => p.probMaxPct).toList(),
    'wind_speed_10m_max': points.map((p) => p.windMaxKmh).toList(),
    'daylight_duration': points.map((p) => p.daylightSec).toList(),
  };

  static List<DayPoint> listFromJson(Map<String, dynamic> j) {
    final times = (j['time'] as List<dynamic>? ?? const [])
        .map((e) => (e as num).toInt())
        .toList();
    final codes = _intsNullable(j['weather_code']);
    final tMax = _doublesNullable(j['temperature_2m_max']);
    final tMin = _doublesNullable(j['temperature_2m_min']);
    final sunrise = _intsNullable(j['sunrise']);
    final sunset = _intsNullable(j['sunset']);
    final uv = _doublesNullable(j['uv_index_max']);
    final prob = _intsNullable(j['precipitation_probability_max']);
    final wind = _doublesNullable(j['wind_speed_10m_max']);
    final daylight = _doublesNullable(j['daylight_duration']);

    return List<DayPoint>.generate(times.length, (i) {
      return DayPoint(
        time: times[i],
        code: _at(codes, i),
        tMaxC: _at(tMax, i),
        tMinC: _at(tMin, i),
        sunrise: _at(sunrise, i),
        sunset: _at(sunset, i),
        uvMax: _at(uv, i),
        probMaxPct: _at(prob, i),
        windMaxKmh: _at(wind, i),
        daylightSec: _at(daylight, i)?.round(),
      );
    });
  }
}

List<int?> _intsNullable(Object? v) => ((v as List<dynamic>?) ?? const [])
    .map((e) => e == null ? null : (e as num).toInt())
    .toList();

List<double?> _doublesNullable(Object? v) => ((v as List<dynamic>?) ?? const [])
    .map((e) => e == null ? null : (e as num).toDouble())
    .toList();

T? _at<T>(List<T?> list, int i) => i < list.length ? list[i] : null;
