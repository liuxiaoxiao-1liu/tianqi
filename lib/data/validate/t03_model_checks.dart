/// T-03 响应校验的「模型级」版本。
///
/// 原 T-03 直接校验供应商原始 JSON（坐标回显、`*_units` 字段、数组等长）。
/// 和风 v1 接口不回显坐标、单位写在每个数值的 `unit` 里，原始 JSON 形态与
/// Open-Meteo 完全不同。因此这里改为校验**已映射到内部模型**的数据：
///
/// - 单位已经归一（°C / km/h / hPa / mm），只校验量级与单调性；
/// - 时间必须落在合理窗口内（防错时区、防缓存串城市）；
/// - 数组必须等长、单调递增（防上游截断）。
///
/// 与 T-03 的原则一致：Invalid 不写缓存、不覆盖旧数据。
library;

import '../../domain/models/air_quality.dart';
import '../../domain/models/forecast_data.dart';
import '../../domain/models/minutely_point.dart';
import 't03_validator.dart';

/// 合理量级（比物理边界略宽，只拦明显的单位漂移/脏数据）。
const double kTempMinC = -90;
const double kTempMaxC = 60;
const double kWindMaxKmh = 250;
const double kGustMaxKmh = 350;
const double kPressureMinHpa = 800;
const double kPressureMaxHpa = 1100;

T03Result _invalid(String reason) => T03Result.invalid(reason);

double? _inRange(double? v, double lo, double hi) =>
    v == null || (v >= lo && v <= hi) ? v : null;

/// 校验映射后的预报模型。
T03Result validateForecastModels(ForecastData data, T03Request req) {
  final current = data.current;

  // ---- 闸门 1：时间窗口（currnet 应接近 now）----
  if ((current.time - req.now).abs() > 2 * 3600) {
    return _invalid('current_time_skew:${current.time} vs ${req.now}');
  }

  // ---- 闸门 2：量级（单位归一后的物理合理性）----
  if (_inRange(current.tempC, kTempMinC, kTempMaxC) == null) {
    return _invalid('temperature_out_of_range:${current.tempC}');
  }
  if (_inRange(current.apparentC, kTempMinC - 10, kTempMaxC + 10) == null) {
    return _invalid('apparent_out_of_range:${current.apparentC}');
  }
  if (current.rhPct < 0 || current.rhPct > 100) {
    return _invalid('humidity_out_of_range:${current.rhPct}');
  }
  if (_inRange(current.windKmh, 0, kWindMaxKmh) == null) {
    return _invalid('wind_out_of_range:${current.windKmh}');
  }
  if (_inRange(current.gustKmh, 0, kGustMaxKmh) == null) {
    return _invalid('gust_out_of_range:${current.gustKmh}');
  }
  if (current.pressureHpa != 0 &&
      _inRange(current.pressureHpa, kPressureMinHpa, kPressureMaxHpa) == null) {
    return _invalid('pressure_out_of_range:${current.pressureHpa}');
  }
  if (current.cloudPct < 0 || current.cloudPct > 100) {
    return _invalid('cloud_out_of_range:${current.cloudPct}');
  }

  // ---- 闸门 3：数组等长与单调 ----
  if (data.hourly.length < 6) {
    return _invalid('hourly_too_short:${data.hourly.length}');
  }
  for (var i = 1; i < data.hourly.length; i++) {
    if (data.hourly[i].time <= data.hourly[i - 1].time) {
      return _invalid('hourly_not_monotonic@$i');
    }
  }
  final firstHour = data.hourly.first.time;
  final lastHour = data.hourly.last.time;
  if (firstHour < req.now - 3 * 3600 || lastHour > req.now + 11 * 24 * 3600) {
    return _invalid('hourly_window:$firstHour..$lastHour');
  }

  if (data.daily.length < 3) {
    return _invalid('daily_too_short:${data.daily.length}');
  }
  for (var i = 0; i < data.daily.length; i++) {
    final d = data.daily[i];
    if (d.tMaxC != null && d.tMinC != null && d.tMaxC! < d.tMinC!) {
      return _invalid('daily_max_lt_min@$i:${d.tMaxC}/${d.tMinC}');
    }
    if (_inRange(d.tMaxC, kTempMinC, kTempMaxC) == null ||
        _inRange(d.tMinC, kTempMinC, kTempMaxC) == null) {
      return _invalid('daily_temp_out_of_range@$i');
    }
    if (i > 0 && d.time <= data.daily[i - 1].time) {
      return _invalid('daily_not_monotonic@$i');
    }
  }

  return const T03Result.valid();
}

/// 校验映射后的空气质量（官方 AQI 取值域 0–500）。
T03Result validateAirModels(AirQuality? aq, T03Request req) {
  if (aq == null) return const T03Result.valid();
  if (aq.cnAqi != null && (aq.cnAqi! < 0 || aq.cnAqi! > 500)) {
    return _invalid('cn_aqi_out_of_range:${aq.cnAqi}');
  }
  for (final v in <double?>[aq.pm25, aq.pm10, aq.o3, aq.no2, aq.so2, aq.co]) {
    if (v != null && v < 0) return _invalid('negative_concentration:$v');
  }
  if ((aq.time - req.now).abs() > 24 * 3600) {
    return _invalid('aqi_time_skew:${aq.time} vs ${req.now}');
  }
  return const T03Result.valid();
}

/// 校验映射后的分钟级降水。
T03Result validateMinutelyModels(List<MinutelyPoint> points, T03Request req) {
  if (points.isEmpty) return const T03Result.valid();
  for (var i = 0; i < points.length; i++) {
    if (points[i].precipMm < 0 || points[i].precipMm > 100) {
      return _invalid('precip_out_of_range@$i:${points[i].precipMm}');
    }
    if (i > 0 && points[i].time <= points[i - 1].time) {
      return _invalid('minutely_not_monotonic@$i');
    }
  }
  if (points.first.time < req.now - 3600 ||
      points.first.time > req.now + 3600) {
    return _invalid('minutely_window:${points.first.time} vs ${req.now}');
  }
  return const T03Result.valid();
}
