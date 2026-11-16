import 'air_quality.dart';
import 'forecast_data.dart';
import 'life_index.dart';
import 'location.dart';
import 'minutely_point.dart';
import 'weather_alert.dart';

/// 分区容器：每类数据各自的时间戳（C-02 分级 TTL 的前提）。
///
/// 若整个 Snapshot 只有一个 fetchedAt，就无法表达「预报新鲜但 AQI 过期」。
class Section<T> {
  const Section({required this.data, required this.fetchedAt});

  final T data;

  /// 抓取时刻，epoch 秒（UTC）。
  final int fetchedAt;

  Section<T> withData(T newData, int newFetchedAt) =>
      Section<T>(data: newData, fetchedAt: newFetchedAt);

  @override
  bool operator ==(Object other) =>
      other is Section<T> && other.data == data && other.fetchedAt == fetchedAt;

  @override
  int get hashCode => Object.hash(data, fetchedAt);
}

/// 可替换的内存快照：仓库层只做「替换某个分区」，其余不动。
class Snapshot {
  const Snapshot({
    required this.schemaVersion,
    required this.key,
    required this.location,
    this.forecast,
    this.minutely,
    this.aqi,
    this.alerts,
    this.indices,
    this.aqiTrend,
  });

  final int schemaVersion;
  final String key;
  final Location location;
  final Section<ForecastData>? forecast;
  final Section<List<MinutelyPoint>>? minutely;
  final Section<AirQuality>? aqi;
  final Section<List<WeatherAlert>>? alerts;

  /// 生活指数（P2-4）：和风 indices 接口，缺失不影响主屏。
  final Section<List<LifeIndex>>? indices;

  /// 空气质量逐小时预报（P2-5）：缺失时整块趋势不渲染。
  final Section<List<AqiHourPoint>>? aqiTrend;

  Snapshot copyWith({
    int? schemaVersion,
    String? key,
    Location? location,
    Section<ForecastData>? forecast,
    Section<List<MinutelyPoint>>? minutely,
    Section<AirQuality>? aqi,
    Section<List<WeatherAlert>>? alerts,
    Section<List<LifeIndex>>? indices,
    Section<List<AqiHourPoint>>? aqiTrend,
  }) => Snapshot(
    schemaVersion: schemaVersion ?? this.schemaVersion,
    key: key ?? this.key,
    location: location ?? this.location,
    forecast: forecast ?? this.forecast,
    minutely: minutely ?? this.minutely,
    aqi: aqi ?? this.aqi,
    alerts: alerts ?? this.alerts,
    indices: indices ?? this.indices,
    aqiTrend: aqiTrend ?? this.aqiTrend,
  );

  /// 缓存序列化（02 §8）：存**原始字段名**，时间一律 int64 秒。
  Map<String, dynamic> toCacheJson() => {
    'schemaVersion': schemaVersion,
    'key': key,
    'location': location.toJson(),
    if (forecast != null)
      'forecast': {
        'fetchedAt': forecast!.fetchedAt,
        'data': forecast!.data.toApiJson(),
      },
    if (minutely != null)
      'minutely': {
        'fetchedAt': minutely!.fetchedAt,
        'data': minutely!.data.map((p) => p.toJson()).toList(),
      },
    if (aqi != null)
      'aqi': {'fetchedAt': aqi!.fetchedAt, 'data': aqi!.data.toApiJson()},
    if (alerts != null)
      'alerts': {
        'fetchedAt': alerts!.fetchedAt,
        'data': alerts!.data.map((a) => a.toJson()).toList(),
      },
    if (indices != null)
      'indices': {
        'fetchedAt': indices!.fetchedAt,
        'data': indices!.data.map((i) => i.toJson()).toList(),
      },
    if (aqiTrend != null)
      'aqiTrend': {
        'fetchedAt': aqiTrend!.fetchedAt,
        'data': aqiTrend!.data.map((p) => p.toJson()).toList(),
      },
  };

  static Snapshot fromCacheJson(Map<String, dynamic> json) {
    final forecastJson = json['forecast'] as Map<String, dynamic>?;
    final minutelyJson = json['minutely'] as Map<String, dynamic>?;
    final aqiJson = json['aqi'] as Map<String, dynamic>?;
    final alertsJson = json['alerts'] as Map<String, dynamic>?;
    final indicesJson = json['indices'] as Map<String, dynamic>?;
    final aqiTrendJson = json['aqiTrend'] as Map<String, dynamic>?;

    return Snapshot(
      schemaVersion: (json['schemaVersion'] as num?)?.toInt() ?? 0,
      key: json['key'] as String? ?? '',
      location: Location.fromJson(json['location'] as Map<String, dynamic>),
      forecast: forecastJson == null
          ? null
          : Section<ForecastData>(
              data: ForecastData.fromApiJson(
                forecastJson['data'] as Map<String, dynamic>,
              ),
              fetchedAt: (forecastJson['fetchedAt'] as num).toInt(),
            ),
      minutely: minutelyJson == null
          ? null
          : Section<List<MinutelyPoint>>(
              data: (minutelyJson['data'] as List<dynamic>)
                  .map((e) => MinutelyPoint.fromJson(e as Map<String, dynamic>))
                  .toList(),
              fetchedAt: (minutelyJson['fetchedAt'] as num).toInt(),
            ),
      aqi: aqiJson == null
          ? null
          : Section<AirQuality>(
              data: AirQuality.fromApiJson(
                aqiJson['data'] as Map<String, dynamic>,
              ),
              fetchedAt: (aqiJson['fetchedAt'] as num).toInt(),
            ),
      alerts: alertsJson == null
          ? null
          : Section<List<WeatherAlert>>(
              data: (alertsJson['data'] as List<dynamic>)
                  .map((e) => WeatherAlert.fromJson(e as Map<String, dynamic>))
                  .toList(),
              fetchedAt: (alertsJson['fetchedAt'] as num).toInt(),
            ),
      indices: indicesJson == null
          ? null
          : Section<List<LifeIndex>>(
              data: (indicesJson['data'] as List<dynamic>)
                  .map((e) => LifeIndex.fromJson(e as Map<String, dynamic>))
                  .whereType<LifeIndex>()
                  .toList(),
              fetchedAt: (indicesJson['fetchedAt'] as num).toInt(),
            ),
      aqiTrend: aqiTrendJson == null
          ? null
          : Section<List<AqiHourPoint>>(
              data: (aqiTrendJson['data'] as List<dynamic>)
                  .map((e) => AqiHourPoint.fromJson(e as Map<String, dynamic>))
                  .whereType<AqiHourPoint>()
                  .toList(),
              fetchedAt: (aqiTrendJson['fetchedAt'] as num).toInt(),
            ),
    );
  }
}
