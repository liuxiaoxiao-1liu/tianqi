import '../models/air_quality.dart';
import '../models/forecast_data.dart';
import '../models/hour_point.dart';
import '../models/minutely_point.dart';
import '../models/weather_alert.dart';
import '../weather/w14_precip_nowcast.dart';
import 's02_weather_change.dart';

/// S-2 天气突变判定（纯函数）。
///
/// 输入全部来自**已在快照里的数据**（forecast / minutely / aqi / aqiTrend / alerts），
/// 因此判定本身**不产生任何 HTTP 请求**。
///
/// 判定契约（每一项都可被设置里的分类型开关关掉，阈值随 [AlertSensitivity] 缩放）：
///
/// | 类型 | 规则 | 默认阈值 |
/// |---|---|---|
/// | 降雨开始 | `precipNowcast` = starting，且 `at` 在 2h 内 | W-14 的 0.1mm / 连续 2 点 |
/// | 雨将停 | `precipNowcast` = ending，且 `at` 在 2h 内 | 同上 |
/// | 降温 | 未来 3h 内最低温比当前低 | ≥5℃ |
/// | 升温 | 未来 3h 内最高温比当前高 | ≥6℃ |
/// | 大风 | 未来 6h 任一点阵风 | ≥50 km/h（复用 W-16 阈值） |
/// | 起雾 | 未来 6h 任一点能见度 | <1000 m 且当前 ≥1000 m |
/// | 雾霾 | 未来 12h AQI 跨越等级 | 良→中度污染以上 |
/// | 官方预警 | [alerts] 中有未过期且新发布的 | severity ≥ 黄 |
///
/// **幂等**：同一份输入反复调用结果完全一致（不读时钟、不用随机）。

/// 判定窗口（秒）。
const int _kRainWindowSeconds = 2 * 3600;
const int _kTempWindowSeconds = 3 * 3600;
const int _kWindWindowSeconds = 6 * 3600;
const int _kVisibilityWindowSeconds = 6 * 3600;
const int _kAqiWindowSeconds = 12 * 3600;

/// 默认阈值（敏感度标准档）。
const double _kTempDropThresholdC = 5.0;
const double _kTempRiseThresholdC = 6.0;
const double _kGustThresholdKmh = 50.0;
const double _kLowVisibilityM = 1000.0;

/// AQI 等级阈值：达到即算「中度污染」及以上（国标 cn-mee）。
///
/// 值为 **151** 而不是 150：`q03_band.dart` 的分档是右闭区间
/// （101–150 = 轻度污染，151–200 = 中度污染），用 150 会把「恰好 150」
/// 的区域误报成中度污染，与本 App 自己的 AQI 卡片口径打架。
const int _kAqiModeratePollution = 151;

/// 生成文案键（domain → ui 单向依赖，这里只给 key）。
String _titleKeyOf(WeatherChangeKind kind) => switch (kind) {
  WeatherChangeKind.rainStarting => 'changeRainStartingTitle',
  WeatherChangeKind.rainEnding => 'changeRainEndingTitle',
  WeatherChangeKind.temperatureDrop => 'changeTempDropTitle',
  WeatherChangeKind.temperatureRise => 'changeTempRiseTitle',
  WeatherChangeKind.strongWind => 'changeStrongWindTitle',
  WeatherChangeKind.lowVisibility => 'changeLowVisibilityTitle',
  WeatherChangeKind.airQualityWorse => 'changeAqiWorseTitle',
  WeatherChangeKind.officialAlert => 'changeAlertTitle',
};

String _bodyKeyOf(WeatherChangeKind kind) => switch (kind) {
  WeatherChangeKind.rainStarting => 'changeRainStartingBody',
  WeatherChangeKind.rainEnding => 'changeRainEndingBody',
  WeatherChangeKind.temperatureDrop => 'changeTempDropBody',
  WeatherChangeKind.temperatureRise => 'changeTempRiseBody',
  WeatherChangeKind.strongWind => 'changeStrongWindBody',
  WeatherChangeKind.lowVisibility => 'changeLowVisibilityBody',
  WeatherChangeKind.airQualityWorse => 'changeAqiWorseBody',
  WeatherChangeKind.officialAlert => 'changeAlertBody',
};

WeatherChangeSeverity _severityOf(
  WeatherChangeKind kind, {
  required double intensityRatio,
}) {
  switch (kind) {
    case WeatherChangeKind.rainStarting:
      // 雨强越大越紧急：超过阈值 1.5 倍算 urgent。
      return intensityRatio >= 1.5
          ? WeatherChangeSeverity.urgent
          : WeatherChangeSeverity.warning;
    case WeatherChangeKind.rainEnding:
      // 雨要停了是**有行动价值**的信息（可以出门/收伞），不该只当「知道一下」。
      // 之前给 info，会被提醒策略丢弃，而设置页里它属于「降雨」开关——
      // 用户关掉这个开关看不到任何差别，等于死开关。
      return WeatherChangeSeverity.warning;
    case WeatherChangeKind.temperatureDrop:
      // 刚过阈值（<1.5 倍）只算 info：不推送、不打扰；
      // 幅度明显（≥1.5 倍阈值，默认 ≥7.5℃）才升到 warning 推送。
      return intensityRatio >= 1.5
          ? WeatherChangeSeverity.warning
          : WeatherChangeSeverity.info;
    case WeatherChangeKind.temperatureRise:
      // 与 temperatureDrop 对齐：明显升温（默认 ≥6℃）同样值得主动提醒。
      // 之前恒为 info 被丢弃，导致「温度变化」开关里的「升温」半边是死的。
      return WeatherChangeSeverity.warning;
    case WeatherChangeKind.strongWind:
      return intensityRatio >= 1.4
          ? WeatherChangeSeverity.urgent
          : WeatherChangeSeverity.warning;
    case WeatherChangeKind.lowVisibility:
      return WeatherChangeSeverity.urgent;
    case WeatherChangeKind.airQualityWorse:
      return WeatherChangeSeverity.warning;
    case WeatherChangeKind.officialAlert:
      return WeatherChangeSeverity.urgent;
  }
}

/// 判定入口。
///
/// [now] 由调用方传入（epoch 秒），保证纯函数与可测。
/// [disabledKinds] 为设置里被用户关闭的类型；命中则跳过。
/// [cityId] 是这条突变所属城市（`Location.id`）；通知调度靠它区分多城市，
/// 缺省空串时保持既有行为（单城市/测试）。
/// 返回值按「发生时刻」升序排列，同一 dedupeKey 只保留最早一条。
List<WeatherChange> detectWeatherChanges({
  required int now,
  String cityId = '',
  ForecastData? forecast,
  List<MinutelyPoint>? minutely,
  AirQuality? aqi,
  List<AqiHourPoint>? aqiTrend,
  List<WeatherAlert>? alerts,
  AlertSensitivity sensitivity = AlertSensitivity.standard,
  Set<WeatherChangeKind> disabledKinds = const <WeatherChangeKind>{},
}) {
  final out = <WeatherChange>[];

  void add(WeatherChange change) {
    if (disabledKinds.contains(change.kind)) return;
    // 统一在出口补城市归属：各条规则不必重复传参，也不会漏。
    out.add(change.cityId.isEmpty ? change.withCityId(cityId) : change);
  }

  // ---------- 1. 降雨开始 / 雨将停（W-14 复用）----------
  if (minutely != null && minutely.isNotEmpty) {
    final nowcast = precipNowcast(points: minutely, now: now);
    final at = nowcast.at;
    final withinWindow = at != null && at > now && at <= now + _kRainWindowSeconds;

    switch (nowcast.state) {
      case PrecipState.starting:
        if (withinWindow) {
          // 用窗口内最大降水强度表征紧急度。
          final peak = _peakPrecipMm(minutely, now, now + _kRainWindowSeconds);
          final ratio = peak <= 0 ? 1.0 : (peak / 0.1).clamp(1.0, 3.0);
          add(
            WeatherChange(
              kind: WeatherChangeKind.rainStarting,
              severity: _severityOf(
                WeatherChangeKind.rainStarting,
                intensityRatio: ratio,
              ),
              atEpoch: at,
              titleKey: _titleKeyOf(WeatherChangeKind.rainStarting),
              bodyKey: _bodyKeyOf(WeatherChangeKind.rainStarting),
              valueText: _minutesText(at, now),
            ),
          );
        }
      case PrecipState.ending:
        if (withinWindow) {
          add(
            WeatherChange(
              kind: WeatherChangeKind.rainEnding,
              severity: _severityOf(
                WeatherChangeKind.rainEnding,
                intensityRatio: 1.0,
              ),
              atEpoch: at,
              titleKey: _titleKeyOf(WeatherChangeKind.rainEnding),
              bodyKey: _bodyKeyOf(WeatherChangeKind.rainEnding),
              valueText: _minutesText(at, now),
            ),
          );
        }
      case PrecipState.ongoing:
      case PrecipState.none:
        break;
    }
  }

  final hours = forecast?.hourly ?? const <HourPoint>[];

  // ---------- 2. 温度骤降 / 骤升 ----------
  if (hours.isNotEmpty && forecast != null) {
    final currentTemp = forecast.current.tempC;
    final windowEnd = now + _kTempWindowSeconds;

    final dropThreshold = _kTempDropThresholdC * sensitivity.thresholdScale;
    final riseThreshold = _kTempRiseThresholdC * sensitivity.thresholdScale;

    // 找窗口内最极端的点（不只看第一个，避免中间回落漏判）。
    HourPoint? coldest;
    HourPoint? hottest;
    for (final h in hours) {
      if (h.time <= now || h.time > windowEnd) continue;
      final t = h.tempC;
      if (t == null) continue;
      if (coldest == null || t < coldest.tempC!) coldest = h;
      if (hottest == null || t > hottest.tempC!) hottest = h;
    }

    final coldDelta = coldest?.tempC == null
        ? 0.0
        : currentTemp - coldest!.tempC!;
    if (coldest != null && coldDelta >= dropThreshold) {
      add(
        WeatherChange(
          kind: WeatherChangeKind.temperatureDrop,
          severity: _severityOf(
            WeatherChangeKind.temperatureDrop,
            intensityRatio: coldDelta / _kTempDropThresholdC,
          ),
          atEpoch: coldest.time,
          titleKey: _titleKeyOf(WeatherChangeKind.temperatureDrop),
          bodyKey: _bodyKeyOf(WeatherChangeKind.temperatureDrop),
          valueText: '${coldDelta.round()}℃',
        ),
      );
    }

    final hotDelta = hottest?.tempC == null ? 0.0 : hottest!.tempC! - currentTemp;
    if (hottest != null && hotDelta >= riseThreshold) {
      add(
        WeatherChange(
          kind: WeatherChangeKind.temperatureRise,
          severity: _severityOf(
            WeatherChangeKind.temperatureRise,
            intensityRatio: hotDelta / _kTempRiseThresholdC,
          ),
          atEpoch: hottest.time,
          titleKey: _titleKeyOf(WeatherChangeKind.temperatureRise),
          bodyKey: _bodyKeyOf(WeatherChangeKind.temperatureRise),
          valueText: '${hotDelta.round()}℃',
        ),
      );
    }
  }

  // ---------- 3. 大风 ----------
  if (hours.isNotEmpty) {
    final gustThreshold = _kGustThresholdKmh * sensitivity.thresholdScale;
    final windowEnd = now + _kWindWindowSeconds;
    HourPoint? windiest;
    for (final h in hours) {
      if (h.time <= now || h.time > windowEnd) continue;
      final g = h.gustKmh;
      if (g == null) continue;
      if (g >= gustThreshold &&
          (windiest == null || g > (windiest.gustKmh ?? 0))) {
        windiest = h;
      }
    }
    if (windiest != null) {
      final gust = windiest.gustKmh!;
      add(
        WeatherChange(
          kind: WeatherChangeKind.strongWind,
          severity: _severityOf(
            WeatherChangeKind.strongWind,
            intensityRatio: gust / _kGustThresholdKmh,
          ),
          atEpoch: windiest.time,
          titleKey: _titleKeyOf(WeatherChangeKind.strongWind),
          bodyKey: _bodyKeyOf(WeatherChangeKind.strongWind),
          valueText: '${gust.round()} km/h',
        ),
      );
    }
  }

  // ---------- 4. 能见度骤降（起雾）----------
  if (hours.isNotEmpty && forecast != null) {
    final currentVis = forecast.current.visibilityM;
    // 当前已经看不清就不重复提醒「要起雾了」。
    final currentOk = currentVis == null || currentVis >= _kLowVisibilityM;
    if (currentOk) {
      final windowEnd = now + _kVisibilityWindowSeconds;
      HourPoint? foggiest;
      for (final h in hours) {
        if (h.time <= now || h.time > windowEnd) continue;
        final v = h.visibilityM;
        if (v == null || v >= _kLowVisibilityM) continue;
        if (foggiest == null || v < foggiest.visibilityM!) foggiest = h;
      }
      if (foggiest != null) {
        add(
          WeatherChange(
            kind: WeatherChangeKind.lowVisibility,
            severity: _severityOf(
              WeatherChangeKind.lowVisibility,
              intensityRatio: 1.0,
            ),
            atEpoch: foggiest.time,
            titleKey: _titleKeyOf(WeatherChangeKind.lowVisibility),
            bodyKey: _bodyKeyOf(WeatherChangeKind.lowVisibility),
            valueText: '${(foggiest.visibilityM! / 1000).toStringAsFixed(1)} km',
          ),
        );
      }
    }
  }

  // ---------- 5. 空气质量转差 ----------
  if (aqi != null && aqiTrend != null && aqiTrend.isNotEmpty) {
    final currentAqi = aqi.cnAqi;
    if (currentAqi != null && currentAqi < _kAqiModeratePollution) {
      final windowEnd = now + _kAqiWindowSeconds;
      AqiHourPoint? worst;
      for (final p in aqiTrend) {
        if (p.time <= now || p.time > windowEnd) continue;
        final v = p.cnAqi;
        if (v == null || v < _kAqiModeratePollution) continue;
        if (worst == null || v > (worst.cnAqi ?? 0)) worst = p;
      }
      if (worst != null) {
        add(
          WeatherChange(
            kind: WeatherChangeKind.airQualityWorse,
            severity: _severityOf(
              WeatherChangeKind.airQualityWorse,
              intensityRatio: 1.0,
            ),
            atEpoch: worst.time,
            titleKey: _titleKeyOf(WeatherChangeKind.airQualityWorse),
            bodyKey: _bodyKeyOf(WeatherChangeKind.airQualityWorse),
            valueText: 'AQI ${worst.cnAqi}',
          ),
        );
      }
    }
  }

  // ---------- 6. 官方预警（本地只做「已拿到但还没提醒过」的转换）----------
  if (alerts != null && alerts.isNotEmpty) {
    for (final a in alerts) {
      if (a.endAt <= now) continue; // 已过期
      if (a.severity.weight < AlertSeverity.yellow.weight) continue;
      add(
        WeatherChange(
          kind: WeatherChangeKind.officialAlert,
          severity: a.severity.weight >= AlertSeverity.orange.weight
              ? WeatherChangeSeverity.urgent
              : WeatherChangeSeverity.warning,
          // 用发布时刻（没有则用生效时刻）作为发生时刻：预警没有提前量。
          atEpoch: a.issuedAt ?? a.startAt,
          titleKey: _titleKeyOf(WeatherChangeKind.officialAlert),
          bodyKey: _bodyKeyOf(WeatherChangeKind.officialAlert),
          valueText: a.title,
          // 预警按 id 去重：同一条预警永远只提醒一次。
          dedupeKey: 'alert:${a.id}',
        ),
      );
    }
  }

  // 去重 + 按发生时刻排序。
  final seen = <String>{};
  final deduped = <WeatherChange>[];
  for (final c in out) {
    if (seen.add(c.effectiveDedupeKey)) deduped.add(c);
  }
  deduped.sort((a, b) => a.atEpoch.compareTo(b.atEpoch));
  return deduped;
}

/// 窗口内峰值降水量（mm/5min 累加后的最大值）。
double _peakPrecipMm(List<MinutelyPoint> points, int from, int to) {
  var peak = 0.0;
  for (final p in points) {
    if (p.time < from || p.time > to) continue;
    if (p.precipMm > peak) peak = p.precipMm;
  }
  return peak;
}

/// 「约 N 分钟后」的数值文本。
String _minutesText(int at, int now) {
  final minutes = ((at - now) / 60).round();
  if (minutes <= 0) return '即将';
  return '约 $minutes 分钟后';
}
