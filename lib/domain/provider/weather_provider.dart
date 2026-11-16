import '../../core/result.dart';
import '../models/air_quality.dart';
import '../models/forecast_data.dart';
import '../models/geo_point.dart';
import '../models/life_index.dart';
import '../models/minutely_point.dart';
import '../models/weather_alert.dart';
import 'capability.dart';

/// 数据源声明（S-01 打分用）。
class ProviderDescriptor {
  const ProviderDescriptor({
    required this.id,
    required this.label,
    required this.declared,
    required this.verified,
    required this.costPerCallYuan,
    required this.attribution,
    this.domesticOnly = false,
    this.implemented = true,
    this.priority = 0,
  });

  final String id;
  final String label;

  /// 文档声明的能力。
  final CapabilitySet declared;

  /// 契约测试实测的能力（以实测为准）。
  final CapabilitySet verified;

  final double costPerCallYuan;

  /// 署名文本（合规）。
  final String attribution;

  /// 和风/彩云仅国内优先（S-01 regionMatch）。
  final bool domesticOnly;

  /// 未实现的源（如彩云）不进打分池，否则会选出不存在的实现。
  final bool implemented;

  /// 固定优先级（并列时取序；当前只有和风天气一个实现）。
  final int priority;

  CapabilitySet get capabilities => declared.intersect(verified);

  bool covers(GeoPoint p) {
    if (!domesticOnly) return true;
    // 国内 + 港澳台（粗略包围盒，足够 S-01 打分）
    return p.lat >= 3.0 && p.lat <= 54.0 && p.lon >= 73.0 && p.lon <= 136.0;
  }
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

  bool covers(GeoPoint p);

  /// 供 S-04 做成本核算。
  double get costPerCall;

  /// 署名文本（合规）。
  String get attribution;

  Future<ForecastData> fetchForecast(GeoPoint p, {required String tz});

  Future<List<MinutelyPoint>> fetchMinutely(GeoPoint p);

  Future<AirQuality?> fetchAqi(GeoPoint p);

  Future<List<WeatherAlert>> fetchAlerts(GeoPoint p);

  /// 生活指数（P2-4）。源不支持时返回空列表，不抛异常。
  Future<List<LifeIndex>> fetchIndices(GeoPoint p);

  /// 空气质量逐小时预报（P2-5）。源不支持时返回空列表。
  Future<List<AqiHourPoint>> fetchAqiTrend(GeoPoint p);
}
