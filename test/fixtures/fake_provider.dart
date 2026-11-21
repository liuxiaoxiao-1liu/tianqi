// 假 WeatherProvider：不发网络、可注入失败与计数，供仓库/状态层测试使用。
import 'package:tianqi/core/result.dart';
import 'package:tianqi/domain/models/air_quality.dart';
import 'package:tianqi/domain/models/forecast_data.dart';
import 'package:tianqi/domain/models/geo_point.dart';
import 'package:tianqi/domain/models/minutely_point.dart';
import 'package:tianqi/domain/models/weather_alert.dart';
import 'package:tianqi/domain/provider/capability.dart';
import 'package:tianqi/domain/provider/weather_provider.dart';

class FakeWeatherProvider implements WeatherProvider {
  FakeWeatherProvider({
    required this.forecast,
    this.aqi,
    this.minutely = const [],
    this.alerts = const [],
    this.aqiTrend = const [],
    this.forecastError,
    this.aqiError,
    this.minutelyError,
    this.alertsError,
    this.aqiTrendError,
    this.delay,
  });

  ForecastData forecast;
  AirQuality? aqi;
  List<MinutelyPoint> minutely;
  List<WeatherAlert> alerts;
  List<AqiHourPoint> aqiTrend;

  /// 非 null 时抛出 ProviderFailure（模拟 T-03 反例 / 网络失败）。
  AppError? forecastError;
  AppError? aqiError;
  AppError? minutelyError;
  AppError? alertsError;
  AppError? aqiTrendError;

  /// 用于 single-flight 并发测试：非 null 时先 await 它。
  Future<void>? delay;

  int forecastCalls = 0;
  int aqiCalls = 0;
  int minutelyCalls = 0;
  int alertCalls = 0;
  int aqiTrendCalls = 0;

  static const CapabilitySet _caps = CapabilitySet({
    Capability.forecast,
    Capability.hourly,
    Capability.daily,
    Capability.minutely,
    Capability.alert,
    Capability.aqiCn,
    Capability.geocode,
  });

  static const ProviderDescriptor _descriptor = ProviderDescriptor(
    id: 'fake',
    declared: _caps,
    verified: _caps,
  );

  @override
  ProviderDescriptor get descriptor => _descriptor;

  @override
  CapabilitySet get capabilities => _caps;

  @override
  Future<ForecastData> fetchForecast(GeoPoint p, {required String tz}) async {
    forecastCalls++;
    if (delay != null) await delay;
    if (forecastError != null) throw ProviderFailure(forecastError!);
    return forecast;
  }

  @override
  Future<List<MinutelyPoint>> fetchMinutely(GeoPoint p) async {
    minutelyCalls++;
    if (delay != null) await delay;
    if (minutelyError != null) throw ProviderFailure(minutelyError!);
    return minutely;
  }

  @override
  Future<AirQuality?> fetchAqi(GeoPoint p) async {
    aqiCalls++;
    if (delay != null) await delay;
    if (aqiError != null) throw ProviderFailure(aqiError!);
    return aqi;
  }

  @override
  Future<List<AqiHourPoint>> fetchAqiTrend(GeoPoint p) async {
    aqiTrendCalls++;
    if (delay != null) await delay;
    if (aqiTrendError != null) throw ProviderFailure(aqiTrendError!);
    return aqiTrend;
  }

  @override
  Future<List<WeatherAlert>> fetchAlerts(GeoPoint p) async {
    alertCalls++;
    if (delay != null) await delay;
    if (alertsError != null) throw ProviderFailure(alertsError!);
    return alerts;
  }
}
