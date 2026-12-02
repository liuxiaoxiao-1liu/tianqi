// 测试夹具：按**历史 Open-Meteo 结构**（旧版 docs/05-接口与数据契约.md）构造，现用于 T-03 四道闸门回归 / T-04 / 仓库层。
//
// 优先用 Dart 构造器而不是 .json 文件：便于参数化出「差 0.049 / 缺 1 个元素 / 60 个越界点」
// 这类边界夹具，且改一个参数就能生成一份反例，不用手工维护几十份 JSON。
library;

/// 默认请求坐标（与 docs/05-接口与数据契约.md 回显一致；差 0.013，正是容差 0.05 的依据）。
const double kFixtureRespLat = 30.280952;
const double kFixtureRespLon = 120.13083;

/// 请求侧坐标（真实请求值）。
const double kFixtureReqLat = 30.294;
const double kFixtureReqLon = 120.164;

/// 一份「全绿」的请求 A 响应：240 个逐小时点 + 10 天逐日 + 实况。
///
/// 所有数值都落在 T-03 闸门 4 的合理区间内；时间窗口默认 `now - 2h`。
Map<String, dynamic> validForecastJson({
  required int startTime,
  int hours = 240,
  int days = 10,
  double latitude = kFixtureRespLat,
  double longitude = kFixtureRespLon,
  String timeUnit = 'unixtime',
  String currentTempUnit = '°C',
  String hourlyWindUnit = 'km/h',
  String dailyTempUnit = '°C',
}) {
  final hourlyTime = List<int>.generate(hours, (i) => startTime + i * 3600);
  final dailyTime = List<int>.generate(days, (i) => startTime + i * 86400);

  return <String, dynamic>{
    'latitude': latitude,
    'longitude': longitude,
    'utc_offset_seconds': 28800,
    'timezone': 'Asia/Shanghai',
    'timezone_abbreviation': 'GMT+8',
    'elevation': 11.0,
    'current_units': {
      'time': timeUnit,
      'temperature_2m': currentTempUnit,
      'wind_speed_10m': hourlyWindUnit,
    },
    'hourly_units': {
      'time': timeUnit,
      'temperature_2m': currentTempUnit,
      'weather_code': 'wmo code',
      'precipitation_probability': '%',
      'pressure_msl': 'hPa',
      'cloud_cover': '%',
      'relative_humidity_2m': '%',
      'wind_speed_10m': hourlyWindUnit,
    },
    'daily_units': {
      'time': timeUnit,
      'weather_code': 'wmo code',
      'temperature_2m_max': dailyTempUnit,
      'temperature_2m_min': dailyTempUnit,
      'sunrise': timeUnit,
      'sunset': timeUnit,
      'uv_index_max': '',
      'precipitation_probability_max': '%',
      'wind_speed_10m_max': hourlyWindUnit,
      'daylight_duration': 's',
    },
    'current': {
      'time': startTime + 2 * 3600,
      'interval': 900,
      'temperature_2m': 16.3,
      'relative_humidity_2m': 96,
      'apparent_temperature': 16.8,
      'is_day': 0,
      'precipitation': 0.0,
      'weather_code': 3,
      'cloud_cover': 89,
      'pressure_msl': 1017.2,
      'wind_speed_10m': 9.8,
      'wind_direction_10m': 355,
      'wind_gusts_10m': 21.2,
    },
    'hourly': {
      'time': hourlyTime,
      'temperature_2m': List<double?>.generate(hours, (i) => 15.0 + (i % 10)),
      'weather_code': List<int?>.generate(hours, (i) => const [0, 1, 2, 3, 51, 61, 80][i % 7]),
      'precipitation_probability': List<int?>.generate(hours, (i) => i % 101),
      'pressure_msl': List<double?>.generate(hours, (i) => 1010.0 + (i % 10)),
      'cloud_cover': List<int?>.generate(hours, (i) => (i * 7) % 101),
      'relative_humidity_2m': List<int?>.generate(hours, (i) => 40 + (i % 50)),
      'wind_speed_10m': List<double?>.generate(hours, (i) => (i % 40).toDouble()),
    },
    'daily': {
      'time': dailyTime,
      'weather_code': List<int?>.generate(days, (i) => 80 - (i % 3)),
      'temperature_2m_max': List<double?>.generate(days, (i) => 20.0 + i),
      'temperature_2m_min': List<double?>.generate(days, (i) => 10.0 + i),
      'sunrise': List<int?>.generate(days, (i) => dailyTime[i] + 6 * 3600),
      'sunset': List<int?>.generate(days, (i) => dailyTime[i] + 18 * 3600),
      'uv_index_max': List<double?>.generate(days, (i) => 2.0 + (i % 8)),
      'precipitation_probability_max': List<int?>.generate(days, (i) => (i * 11) % 101),
      'wind_speed_10m_max': List<double?>.generate(days, (i) => 10.0 + i),
      // 与 sunrise(06:00)/sunset(18:00) 一致的 43200 秒（W-12 首选依据）
      'daylight_duration': List<double?>.generate(days, (i) => 12 * 3600.0),
    },
  };
}

/// 请求 C（空气质量）响应：48 个整点（past_days=1，docs/05-接口与数据契约.md 实测口径）。
Map<String, dynamic> validAqiJson({
  required int startTime,
  int hours = 48,
  double latitude = kFixtureRespLat,
  double longitude = kFixtureRespLon,
  double? pm25 = 43.8,
  double? pm10 = 44.1,
  double? ozone = 0.0,
  double? no2 = 85.4,
  double? so2 = 8.7,
  double? co = 726.0,
  double? eaqi = 73,
}) {
  final time = List<int>.generate(hours, (i) => startTime + i * 3600);
  List<double?> series(double? v) => List<double?>.generate(hours, (i) => v == null ? null : v + i);
  return <String, dynamic>{
    'latitude': latitude,
    'longitude': longitude,
    'timezone': 'Asia/Shanghai',
    'utc_offset_seconds': 28800,
    'current': {
      'time': startTime + (hours - 1) * 3600,
      'interval': 3600,
      if (eaqi != null) ...{'european_aqi': eaqi},
      'us_aqi': 181,
      'pm2_5': pm25,
      'pm10': pm10,
      'ozone': ozone,
      'nitrogen_dioxide': no2,
      'sulphur_dioxide': so2,
      'carbon_monoxide': co,
    },
    'hourly': {
      'time': time,
      'pm2_5': series(pm25),
      'pm10': series(pm10),
      'ozone': series(ozone),
      'nitrogen_dioxide': series(no2),
      'sulphur_dioxide': series(so2),
      'carbon_monoxide': series(co),
    },
  };
}

/// 请求 B（分钟级降水）响应：步长 900。
Map<String, dynamic> validMinutelyJson({
  required int startTime,
  int points = 96,
  double latitude = kFixtureRespLat,
  double longitude = kFixtureRespLon,
  List<double>? precip,
  List<int>? prob,
}) {
  final time = List<int>.generate(points, (i) => startTime + i * 900);
  return <String, dynamic>{
    'latitude': latitude,
    'longitude': longitude,
    'timezone': 'Asia/Shanghai',
    'utc_offset_seconds': 28800,
    'minutely_15': {
      'time': time,
      'precipitation': precip ?? List<double>.generate(points, (i) => 0.0),
      'precipitation_probability': prob ?? List<int>.generate(points, (i) => 0),
    },
  };
}

/// 深拷贝一份夹具，便于在测试里就地改坏一个字段而不互相污染。
Map<String, dynamic> cloneJson(Map<String, dynamic> src) {
  Map<String, dynamic> copy(Map<String, dynamic> m) => {
        for (final e in m.entries)
          e.key: e.value is Map<String, dynamic>
              ? copy(e.value as Map<String, dynamic>)
              : e.value is List
                  ? List<dynamic>.from(e.value as List)
                  : e.value,
      };
  return copy(src);
}
