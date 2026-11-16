/// 逐小时点（02 §4.2）：数组等长，元素可 null（T-02 元素级缺失）。
class HourPoint {
  const HourPoint({
    required this.time,
    this.tempC,
    this.code,
    this.probPct,
    this.pressureHpa,
    this.cloudPct,
    this.rhPct,
    this.windKmh,
  });

  final int time;
  final double? tempC;
  final int? code;
  final int? probPct;
  final double? pressureHpa;
  final int? cloudPct;
  final int? rhPct;
  final double? windKmh;

  /// 缓存/接口同形：按列存原始数组。
  static Map<String, dynamic> listToJson(List<HourPoint> points) => {
    'time': points.map((p) => p.time).toList(),
    'temperature_2m': points.map((p) => p.tempC).toList(),
    'weather_code': points.map((p) => p.code).toList(),
    'precipitation_probability': points.map((p) => p.probPct).toList(),
    'pressure_msl': points.map((p) => p.pressureHpa).toList(),
    'cloud_cover': points.map((p) => p.cloudPct).toList(),
    'relative_humidity_2m': points.map((p) => p.rhPct).toList(),
    'wind_speed_10m': points.map((p) => p.windKmh).toList(),
  };

  static List<HourPoint> listFromJson(Map<String, dynamic> j) {
    final times = _ints(j['time']);
    final temps = _doublesNullable(j['temperature_2m']);
    final codes = _intsNullable(j['weather_code']);
    final probs = _intsNullable(j['precipitation_probability']);
    final pressures = _doublesNullable(j['pressure_msl']);
    final clouds = _intsNullable(j['cloud_cover']);
    final rhs = _intsNullable(j['relative_humidity_2m']);
    final winds = _doublesNullable(j['wind_speed_10m']);

    return List<HourPoint>.generate(times.length, (i) {
      return HourPoint(
        time: times[i],
        tempC: _at(temps, i),
        code: _at(codes, i),
        probPct: _at(probs, i),
        pressureHpa: _at(pressures, i),
        cloudPct: _at(clouds, i),
        rhPct: _at(rhs, i),
        windKmh: _at(winds, i),
      );
    });
  }
}

List<int> _ints(Object? v) =>
    (v as List<dynamic>? ?? const []).map((e) => (e as num).toInt()).toList();

List<int?> _intsNullable(Object? v) => ((v as List<dynamic>?) ?? const [])
    .map((e) => e == null ? null : (e as num).toInt())
    .toList();

List<double?> _doublesNullable(Object? v) => ((v as List<dynamic>?) ?? const [])
    .map((e) => e == null ? null : (e as num).toDouble())
    .toList();

T? _at<T>(List<T?> list, int i) => i < list.length ? list[i] : null;
