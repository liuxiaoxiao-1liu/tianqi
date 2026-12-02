/// 实况（对应接口 `current`，docs/05-接口与数据契约.md）。
///
/// 字段名带单位后缀防止误用（docs/05-接口与数据契约.md）。
class CurrentWeather {
  const CurrentWeather({
    required this.time,
    required this.tempC,
    required this.rhPct,
    required this.apparentC,
    required this.isDay,
    required this.precipMm,
    required this.code,
    required this.cloudPct,
    required this.pressureHpa,
    required this.windKmh,
    required this.windDirDeg,
    required this.gustKmh,
    this.visibilityM,
  });

  final int time;
  final double tempC;
  final int rhPct;
  final double apparentC;
  final bool isDay;
  final double precipMm;
  final int code;
  final int cloudPct;
  final double pressureHpa;
  final double windKmh;
  final int windDirDeg;
  final double gustKmh;

  /// 能见度（米）。源缺失时为 null。
  final double? visibilityM;

  static CurrentWeather fromJson(Map<String, dynamic> j) => CurrentWeather(
    time: (j['time'] as num).toInt(),
    tempC: (j['temperature_2m'] as num).toDouble(),
    rhPct: (j['relative_humidity_2m'] as num).toInt(),
    apparentC: (j['apparent_temperature'] as num).toDouble(),
    isDay: ((j['is_day'] as num?)?.toInt() ?? 1) == 1,
    precipMm: (j['precipitation'] as num?)?.toDouble() ?? 0,
    code: (j['weather_code'] as num).toInt(),
    cloudPct: (j['cloud_cover'] as num?)?.toInt() ?? 0,
    pressureHpa: (j['pressure_msl'] as num?)?.toDouble() ?? 0,
    windKmh: (j['wind_speed_10m'] as num?)?.toDouble() ?? 0,
    windDirDeg: (j['wind_direction_10m'] as num?)?.toInt() ?? 0,
    gustKmh: (j['wind_gusts_10m'] as num?)?.toDouble() ?? 0,
    visibilityM: (j['visibility'] as num?)?.toDouble(),
  );

  Map<String, dynamic> toJson() => {
    'time': time,
    'temperature_2m': tempC,
    'relative_humidity_2m': rhPct,
    'apparent_temperature': apparentC,
    'is_day': isDay ? 1 : 0,
    'precipitation': precipMm,
    'weather_code': code,
    'cloud_cover': cloudPct,
    'pressure_msl': pressureHpa,
    'wind_speed_10m': windKmh,
    'wind_direction_10m': windDirDeg,
    'wind_gusts_10m': gustKmh,
    'visibility': visibilityM,
  };
}
