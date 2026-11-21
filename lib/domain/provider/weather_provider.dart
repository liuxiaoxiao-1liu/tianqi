import '../../core/result.dart';
import '../models/air_quality.dart';
import '../models/forecast_data.dart';
import '../models/geo_point.dart';
import '../models/minutely_point.dart';
import '../models/weather_alert.dart';
import 'capability.dart';

/// 数据源声明（S-01 打分用）。
class ProviderDescriptor {
  const ProviderDescriptor({
    required this.id,
    required this.declared,
    required this.verified,
  });

  final String id;

  /// 文档声明的能力。
  final CapabilitySet declared;

  /// 契约测试实测的能力（以实测为准）。
  final CapabilitySet verified;

  CapabilitySet get capabilities => declared.intersect(verified);
}

/// provider 抽象：ui 与 domain 只依赖这个接口，不 import 具体实现（E-08 会检查）。
/// provider 实现的统一失败类型：仓库层捕获后转成 [AppError]。
class ProviderFailure implements Exception {
  const ProviderFailure(this.error);

  final AppError error;

  @override
  String toString() => 'ProviderFailure($error)';
}

abstract class WeatherProvider {
  ProviderDescriptor get descriptor;

  CapabilitySet get capabilities;

  Future<ForecastData> fetchForecast(GeoPoint p, {required String tz});

  Future<List<MinutelyPoint>> fetchMinutely(GeoPoint p);

  Future<AirQuality?> fetchAqi(GeoPoint p);

  Future<List<WeatherAlert>> fetchAlerts(GeoPoint p);

  /// 空气质量逐小时预报（P2-5）。源不支持时返回空列表。
  Future<List<AqiHourPoint>> fetchAqiTrend(GeoPoint p);
}
