import 'air_quality.dart';
import 'current_weather.dart';
import 'day_point.dart';
import 'hour_point.dart';
import 'minutely_point.dart';
import 'life_index.dart';
import 'snapshot.dart';
import 'weather_alert.dart';

/// 请求 A 的数据：实况 + 逐小时 + 逐日 + 时区信息。
class ForecastData {
  const ForecastData({
    required this.current,
    required this.hourly,
    required this.daily,
    required this.timezone,
    required this.utcOffsetSeconds,
    this.units = const {},
  });

  final CurrentWeather current;
  final List<HourPoint> hourly;
  final List<DayPoint> daily;
  final String timezone;
  final int utcOffsetSeconds;

  /// 原始 `*_units` 映射（T-03 闸门 2 的校验依据），仅用于校验与诊断。
  final Map<String, String> units;

  Map<String, dynamic> toApiJson() => {
    'timezone': timezone,
    'utc_offset_seconds': utcOffsetSeconds,
    'units': units,
    'current': current.toJson(),
    'hourly': HourPoint.listToJson(hourly),
    'daily': DayPoint.listToJson(daily),
  };

  static ForecastData fromApiJson(Map<String, dynamic> json) => ForecastData(
    current: CurrentWeather.fromJson(json['current'] as Map<String, dynamic>),
    hourly: HourPoint.listFromJson(json['hourly'] as Map<String, dynamic>),
    daily: DayPoint.listFromJson(json['daily'] as Map<String, dynamic>),
    timezone: json['timezone'] as String? ?? 'UTC',
    utcOffsetSeconds: (json['utc_offset_seconds'] as num?)?.toInt() ?? 0,
    units: {
      for (final e in (json['units'] as Map<String, dynamic>? ?? {}).entries)
        e.key: e.value.toString(),
    },
  );
}

/// T-04 部分成功合并的输出。只有 forecast 是致命项。
class PageData {
  const PageData({
    required this.forecast,
    this.aqi,
    this.minutely,
    this.alerts,
    this.indices,
    this.aqiTrend,
    this.degraded = const DegradedFlags(),
  });

  final Section<ForecastData>? forecast;
  final Section<AirQuality>? aqi;
  final Section<List<MinutelyPoint>>? minutely;
  final Section<List<WeatherAlert>>? alerts;

  /// 生活指数（P2-4）。
  final Section<List<LifeIndex>>? indices;

  /// 空气质量逐小时预报（P2-5）。
  final Section<List<AqiHourPoint>>? aqiTrend;

  final DegradedFlags degraded;
}

/// 降级标记集合（T-04 / C-09）。
class DegradedFlags {
  const DegradedFlags([Set<DegradedFlag>? flags]) : _flags = flags ?? const {};

  final Set<DegradedFlag> _flags;

  bool get isEmpty => _flags.isEmpty;
  bool get isNotEmpty => _flags.isNotEmpty;
  bool contains(DegradedFlag f) => _flags.contains(f);
  Set<DegradedFlag> get values => Set.unmodifiable(_flags);

  DegradedFlags add(DegradedFlag f) => DegradedFlags({..._flags, f});
  DegradedFlags addAll(Iterable<DegradedFlag> fs) =>
      DegradedFlags({..._flags, ...fs});
}

enum DegradedFlag {
  /// 预报用了旧缓存。
  forecastStale,

  /// 空气质量缺失/失败（卡片隐藏）。
  aqi,

  /// 分钟级降水缺失（提示条不出现）。
  minutely,

  /// 生活指数缺失（卡片隐藏，W-16 建议兜底）。
  indices,

  /// 空气质量趋势缺失（趋势条隐藏，当前值不受影响）。
  aqiTrend,

  /// 任意分区处于 stale。
  stale,

  /// 预警数据不可用（W-16 正面文案降级为中性）。
  alerts,
}
