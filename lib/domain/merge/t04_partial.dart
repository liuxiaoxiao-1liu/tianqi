import '../../core/result.dart';
import '../models/air_quality.dart';
import '../models/forecast_data.dart';
import '../models/life_index.dart';
import '../models/minutely_point.dart';
import '../models/snapshot.dart';
import '../models/weather_alert.dart';

/// T-04 部分成功合并。
///
/// 用途：预报成功、空气质量失败时不能让整页变成错误态（用户最想看的是温度）。
/// 只有 forecast 是致命项：它失败且无缓存时返回 `forecast == null`，由 C-09 判 FATAL。
class PartialMergeInput {
  const PartialMergeInput({
    required this.forecast,
    this.cachedForecast,
    required this.aqi,
    this.minutely,
    this.alerts,
    this.cachedAlerts,
    this.indices,
    this.aqiTrend,
  });

  final Result<Section<ForecastData>> forecast;
  final Section<ForecastData>? cachedForecast;
  final Result<Section<AirQuality>> aqi;

  /// null = 本次未请求（条件请求未触发），不视为失败。
  final Result<Section<List<MinutelyPoint>>>? minutely;

  /// null = 该源无预警能力（S-02 能力位缺失），不视为失败。
  final Result<Section<List<WeatherAlert>>>? alerts;

  final Section<List<WeatherAlert>>? cachedAlerts;

  /// null = 源不支持生活指数（能力位缺失），不视为失败。
  final Result<Section<List<LifeIndex>>>? indices;

  /// null = 源不支持空气质量预报，不视为失败。
  final Result<Section<List<AqiHourPoint>>>? aqiTrend;
}

PageData mergePartial(PartialMergeInput input) {
  var degraded = const DegradedFlags();

  // ---- 预报（唯一致命项）----
  Section<ForecastData>? forecast;
  if (input.forecast.isOk) {
    forecast = input.forecast.valueOrNull;
  } else if (input.cachedForecast != null) {
    forecast = input.cachedForecast;
    degraded = degraded.addAll([
      DegradedFlag.forecastStale,
      DegradedFlag.stale,
    ]);
  }

  // ---- 空气质量（任意失败 → 整卡隐藏，其他区块不受影响）----
  Section<AirQuality>? aqi;
  if (input.aqi.isOk) {
    aqi = input.aqi.valueOrNull;
  } else {
    degraded = degraded.add(DegradedFlag.aqi);
  }

  // ---- 分钟级降水（失败 → 提示语整条不出现）----
  Section<List<MinutelyPoint>>? minutely;
  final minutelyResult = input.minutely;
  if (minutelyResult != null) {
    if (minutelyResult.isOk) {
      minutely = minutelyResult.valueOrNull;
    } else {
      degraded = degraded.add(DegradedFlag.minutely);
    }
  }

  // ---- 预警（失败不算致命，但 W-16 要把强正面文案降级为中性，R-S8）----
  Section<List<WeatherAlert>>? alerts;
  final alertsResult = input.alerts;
  if (alertsResult == null) {
    alerts = input.cachedAlerts;
  } else if (alertsResult.isOk) {
    alerts = alertsResult.valueOrNull;
  } else {
    degraded = degraded.add(DegradedFlag.alerts);
    alerts = input.cachedAlerts;
  }

  // ---- 生活指数（失败 → 卡片隐藏；W-16 建议仍在）----
  Section<List<LifeIndex>>? indices;
  final indicesResult = input.indices;
  if (indicesResult != null) {
    if (indicesResult.isOk) {
      indices = indicesResult.valueOrNull;
    } else {
      degraded = degraded.add(DegradedFlag.indices);
    }
  }

  // ---- 空气质量趋势（失败 → 趋势条隐藏）----
  Section<List<AqiHourPoint>>? aqiTrend;
  final aqiTrendResult = input.aqiTrend;
  if (aqiTrendResult != null) {
    if (aqiTrendResult.isOk) {
      aqiTrend = aqiTrendResult.valueOrNull;
    } else {
      degraded = degraded.add(DegradedFlag.aqiTrend);
    }
  }

  return PageData(
    forecast: forecast,
    aqi: aqi,
    minutely: minutely,
    alerts: alerts,
    indices: indices,
    aqiTrend: aqiTrend,
    degraded: degraded,
  );
}
