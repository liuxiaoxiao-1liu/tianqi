import '../../core/result.dart';
import '../../domain/models/air_quality.dart';
import '../../domain/models/forecast_data.dart';
import '../../domain/models/geo_point.dart';
import '../../domain/models/life_index.dart';
import '../../domain/models/minutely_point.dart';
import '../../domain/models/weather_alert.dart';
import '../../domain/provider/capability.dart';
import '../../domain/provider/weather_provider.dart';
import '../../domain/time/t01_time_base.dart';
import '../api/qweather_api.dart';

/// 和风天气 provider（**唯一主源**）。
///
/// 能力位（S-02）：forecast/hourly/daily/minutely/alert/aqiCn/geocode。
/// 预警区块随 `alert` 能力位出现；AQI 走 Q-01 第 0 步（官方中国国标，不再 Q-02 自算）。
///
/// 未配置 `QWEATHER_HOST/QWEATHER_KEY` 时 [api] 为 null：所有抓取直接失败为
/// `ErrorKind.configMissing`，UI 角标提示「数据源未配置」，而不是伪装成网络错误。
class QWeatherProvider implements WeatherProvider {
  QWeatherProvider({this.api, TimeBase? timeBase})
    : _timeBase = timeBase ?? TimeBase();

  /// null = 编译期未注入 Host/Key（开发态忘记 `--dart-define`）。
  final QWeatherApi? api;

  final TimeBase _timeBase;

  static const CapabilitySet _declared = CapabilitySet({
    Capability.forecast,
    Capability.hourly,
    Capability.daily,
    Capability.minutely,
    Capability.alert,
    Capability.aqiCn,
    Capability.geocode,
    Capability.indices,
  });

  static const ProviderDescriptor _descriptor = ProviderDescriptor(
    id: 'qweather',
    label: '和风天气',
    declared: _declared,
    verified: _declared,
    costPerCallYuan: 0.0007,
    attribution: '数据来源：和风天气 QWeather（QWeather Developers License）',
    domesticOnly: false,
    implemented: true,
    priority: 0,
  );

  @override
  ProviderDescriptor get descriptor => _descriptor;

  @override
  CapabilitySet get capabilities => _descriptor.capabilities;

  @override
  bool covers(GeoPoint p) => true;

  @override
  double get costPerCall => _descriptor.costPerCallYuan;

  @override
  String get attribution => _descriptor.attribution;

  @override
  Future<ForecastData> fetchForecast(GeoPoint p, {required String tz}) async {
    final client = _requireApi();
    final now = _nowSeconds();
    final result = await client.fetchForecast(
      p,
      tz: tz,
      now: now,
      utcOffsetSeconds: _offsetSeconds(tz, now),
    );
    final value = result.valueOrNull;
    if (value == null) throw ProviderFailure(result.errorOrNull!);
    return value;
  }

  @override
  Future<List<MinutelyPoint>> fetchMinutely(GeoPoint p) async {
    final client = _requireApi();
    final result = await client.fetchMinutely(p, now: _nowSeconds());
    final value = result.valueOrNull;
    if (value == null) throw ProviderFailure(result.errorOrNull!);
    return value;
  }

  @override
  Future<AirQuality?> fetchAqi(GeoPoint p) async {
    final client = _requireApi();
    final result = await client.fetchAqi(p, now: _nowSeconds());
    final value = result.valueOrNull;
    if (result.isErr) throw ProviderFailure(result.errorOrNull!);
    return value;
  }

  @override
  Future<List<WeatherAlert>> fetchAlerts(GeoPoint p) async {
    final client = _requireApi();
    final result = await client.fetchAlerts(p);
    final value = result.valueOrNull;
    if (value == null) throw ProviderFailure(result.errorOrNull!);
    return value;
  }

  @override
  Future<List<AqiHourPoint>> fetchAqiTrend(GeoPoint p) async {
    final client = _requireApi();
    final result = await client.fetchAqiTrend(p);
    final value = result.valueOrNull;
    if (value == null) throw ProviderFailure(result.errorOrNull!);
    return value;
  }

  @override
  Future<List<LifeIndex>> fetchIndices(GeoPoint p) async {
    final client = _requireApi();
    final result = await client.fetchIndices(p);
    final value = result.valueOrNull;
    if (value == null) throw ProviderFailure(result.errorOrNull!);
    return value;
  }

  QWeatherApi _requireApi() {
    final client = api;
    if (client == null) {
      throw const ProviderFailure(
        AppError(
          kind: ErrorKind.configMissing,
          message: 'qweather_not_configured: QWEATHER_HOST / QWEATHER_KEY',
        ),
      );
    }
    return client;
  }

  int _offsetSeconds(String tz, int now) {
    if (tz.isEmpty) return 0;
    try {
      return _timeBase.offsetAt(now, tz);
    } catch (_) {
      return 0;
    }
  }

  static int _nowSeconds() => DateTime.now().millisecondsSinceEpoch ~/ 1000;
}
