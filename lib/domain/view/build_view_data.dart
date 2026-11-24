import '../advice/w16_advice.dart';
import '../../core/units.dart';
import '../aqi/aqi_types.dart';
import '../aqi/q01_decide.dart';
import '../aqi/q03_band.dart';
import '../aqi/q04_sort.dart';
import '../data/t02_missing.dart';
import '../format/t06_format.dart';
import '../models/air_quality.dart';
import '../models/current_weather.dart';
import '../models/day_point.dart';
import '../models/forecast_data.dart';
import '../models/hour_point.dart';
import '../models/location.dart';
import '../models/minutely_point.dart';
import '../models/settings.dart';
import '../models/snapshot.dart';
import '../models/weather_alert.dart';
import '../models/weather_kind.dart';
import '../provider/capability.dart';
import '../provider/s07_alerts.dart';
import '../time/t01_time_base.dart';
import '../weather/w01_wmo.dart';
import '../weather/w02_intensity.dart';
import '../weather/w03_theme_tokens.dart';
import '../weather/w04_sun.dart';
import '../weather/w05_wind_dir.dart';
import '../weather/w06_hourly_window.dart';
import '../weather/w07_curve_mapping.dart';
import '../weather/w08_daily_range.dart';
import '../weather/w09_dew_point.dart';
import '../weather/w10_apparent.dart';
import '../weather/w11_pressure_trend.dart';
import '../weather/w12_daylight_uv.dart';
import '../weather/w13_sun_progress.dart';
import '../weather/w14_precip_nowcast.dart';
import 'view_data.dart';

/// 构建主屏渲染数据。所有派生值在这里一次算完，UI 只负责画。
ViewData buildViewData({
  required Section<ForecastData> forecast,
  required Location location,
  required AppSettings settings,
  required int now,
  required TimeBase timeBase,
  Section<AirQuality>? aqi,
  Section<List<MinutelyPoint>>? minutely,
  List<WeatherAlert> alerts = const [],
  Section<List<AqiHourPoint>>? aqiTrend,
  DegradedFlags degraded = const DegradedFlags(),
  UiCapabilities? capabilities,
}) {
  final fmt = ValueFormatter();
  final units = settings.units;
  final data = forecast.data;
  final tz = location.tz.isNotEmpty ? location.tz : data.timezone;

  final current = data.current;
  final kind = weatherKindOf(current.code);
  final intensity = intensityOf(current.code, kind);

  // W-04：不盲信接口 is_day，用太阳高度角交叉校验。
  final sun = const SolarCalculator().position(
    now,
    location.lat,
    location.lon,
    apiIsDay: current.isDay,
  );
  final gradient = gradientFor(kind, isDay: sun.isDay);

  // 今日高低：优先匹配当地日界的那一条 daily。
  final todayStart = timeBase.localDayStart(now, tz);
  DayPoint? today;
  for (final d in data.daily) {
    if (d.time == todayStart) {
      today = d;
      break;
    }
  }
  today ??= data.daily.isNotEmpty ? data.daily.first : null;

  // W-10：接口值优先，缺失才兜底。
  final feelsC = resolveApparent(
    tempC: current.tempC,
    rhPct: current.rhPct.toDouble(),
    windKmh: current.windKmh,
    apiApparentC: current.apparentC,
  );

  // W-06 逐小时窗口
  final window = hourlyWindow(
    hourly: data.hourly,
    now: now,
    tz: tz,
    timeBase: timeBase,
    count: 24,
  );

  final hours = <HourView>[];
  for (var i = 0; i < window.points.length; i++) {
    final p = window.points[i];
    final wall = timeBase.wallClock(p.time, tz);
    final isNow =
        i == 0 && window.points.first.time == timeBase.hourStart(now, tz);
    hours.add(
      HourView(
        time: p.time,
        hourLabel: isNow ? '现在' : '${wall.hour}时',
        tempLabel: fmt.format(p.tempC, ValueStyle.temperature, units: units),
        iconKey:
            (kThemeTokens[weatherKindOf(p.code)] ??
                    kThemeTokens[WeatherKind.unknown]!)
                .iconKey,
        probLabel: p.probPct == null ? null : '${p.probPct}%',
        isNow: isNow,
      ),
    );
  }

  // W-07 曲线：归一化到 0..1（UI 乘以实际画布尺寸）
  final normalizedCurve = mapTemperatureCurve(
    points: window.points,
    width: 1,
    height: 1,
    padTop: 0,
    padBottom: 0,
  ).map((p) => (x: p.x, y: p.y)).toList();

  // W-08 日温归一（只取展示的 7 天）：7 与 `QWeatherApi.forecastDays` 一致；
  // domain 不能 import ui（也不能反向依赖 data 常量），故保留字面量。
  final days = data.daily
      .where((d) => d.time >= todayStart - 86400)
      .take(7)
      .toList();
  final ranges = normalizeDailyRanges(
    mins: days.map((d) => d.tMinC).toList(),
    maxs: days.map((d) => d.tMaxC).toList(),
  );

  final dayViews = <DayView>[];
  for (var i = 0; i < days.length; i++) {
    final d = days[i];
    final dayStart = timeBase.localDayStart(d.time, tz);
    final diffDays = ((dayStart - todayStart) / 86400).round();
    final weekday = ValueFormatter.weekdayZh(timeBase.localWeekday(d.time, tz));
    final dayLabel = switch (diffDays) {
      0 => '今天',
      1 => '明天',
      _ => weekday,
    };
    final range = i < ranges.length ? ranges[i] : const DailyRange(0.5, 0.5);
    dayViews.add(
      DayView(
        time: d.time,
        dayLabel: dayLabel,
        dateLabel: timeBase.mmdd(d.time, tz),
        isToday: diffDays == 0,
        iconKey:
            (kThemeTokens[weatherKindOf(d.code)] ??
                    kThemeTokens[WeatherKind.unknown]!)
                .iconKey,
        highLabel: fmt.format(d.tMaxC, ValueStyle.temperature, units: units),
        lowLabel: fmt.format(d.tMinC, ValueStyle.temperature, units: units),
        rangeL: range.l,
        rangeR: range.r,
        probLabel: d.probMaxPct == null ? null : '${d.probMaxPct}%',
        uvLabel: d.uvMax == null ? null : fmt.format(d.uvMax, ValueStyle.uv),
        windLabel: d.windMaxKmh == null
            ? null
            : fmt.format(d.windMaxKmh, ValueStyle.wind, units: units),
      ),
    );
  }

  // 指标网格
  final metrics = <MetricView>[];
  final wind = windDirectionOf(current.windDirDeg.toDouble());
  final pressure = pressureTrend(hourly: data.hourly, now: now);
  final pressureTrendText = switch (pressure.trend) {
    PressureTrend.rising => '上升',
    PressureTrend.falling => '下降',
    PressureTrend.steady => '稳定',
    PressureTrend.unknown => null,
  };
  final dew = dewPointMagnus(current.tempC, current.rhPct.toDouble());
  final uvMax = today?.uvMax;
  final daylight = daylightInfo(
    sunrise: today?.sunrise,
    sunset: today?.sunset,
    uvMax: uvMax,
    daylightSec: today?.daylightSec,
  );
  final sunProgressValue = sunProgress(
    now: now,
    sunrise: today?.sunrise,
    sunset: today?.sunset,
    daylightSec: today?.daylightSec,
  );

  metrics.add(
    MetricView(
      key: 'humidity',
      label: '湿度',
      value: fmt.format(current.rhPct.toDouble(), ValueStyle.percent),
      iconKey: 'humidity',
      semanticsLabel: '湿度 ${current.rhPct}%',
    ),
  );
  // 能见度（S-1）：源缺失时按「—」显示，不隐藏该项。
  final visM = current.visibilityM;
  metrics.add(
    MetricView(
      key: 'visibility',
      label: '能见度',
      value: visM == null
          ? kAbsentDash
          : fmt.format(visM / 1000, ValueStyle.distance, units: units),
      iconKey: 'visibility',
      semanticsLabel: visM == null
          ? '能见度 暂无数据'
          : '能见度 ${fmt.format(visM / 1000, ValueStyle.distance, units: units)}',
    ),
  );
  metrics.add(
    MetricView(
      key: 'wind',
      label: '风',
      value: _windValue(current, wind, fmt, units),
      iconKey: 'wind',
      semanticsLabel: _windSemantics(current, wind, fmt, units),
    ),
  );
  metrics.add(
    MetricView(
      key: 'pressure',
      label: '气压',
      value: fmt.format(current.pressureHpa, ValueStyle.pressure, units: units),
      iconKey: 'pressure',
      trend: pressureTrendText,
      semanticsLabel: [
        '气压 ${fmt.format(current.pressureHpa, ValueStyle.pressure, units: units)}',
        ?pressureTrendText,
      ].join(' '),
    ),
  );
  metrics.add(
    MetricView(
      key: 'uv',
      label: '紫外线',
      value: uvMax == null
          ? kAbsentDash
          : '${uvBandLabel(daylight.uvBand)} ${fmt.format(uvMax, ValueStyle.uv)}',
      iconKey: 'uv',
      semanticsLabel: '紫外线 ${uvBandLabel(daylight.uvBand)}',
    ),
  );
  metrics.add(
    MetricView(
      key: 'dew',
      label: '露点',
      value: fmt.format(dew, ValueStyle.temperature, units: units),
      iconKey: 'dew',
      semanticsLabel:
          '露点 ${fmt.format(dew, ValueStyle.temperature, units: units)}',
    ),
  );
  metrics.add(
    MetricView(
      key: 'sunrise',
      label: '日出日落',
      value: _sunLabel(today, timeBase, tz),
      iconKey: 'sunrise',
      semanticsLabel: '日出日落 ${_sunLabel(today, timeBase, tz)}',
    ),
  );
  metrics.add(
    MetricView(
      key: 'daylight',
      label: '日照',
      value: daylight.daylightLabel,
      iconKey: 'daylight',
      semanticsLabel: '日照时长 ${daylight.daylightLabel}',
    ),
  );

  // 空气质量（Q-01…Q-04）
  AqiView? aqiView;
  final aq = aqi?.data;
  if (aq != null) {
    final reading = decideAqi(aq: aq, now: now);
    if (reading.isAvailable) {
      final band = bandOf(reading);
      final sorted = sortPollutants(
        items: reading.items,
        primary: reading.primary,
      );
      // P2-5：未来 24 小时趋势（只取有数值的点，没有就不渲染）。
      final trendPoints = aqiTrend?.data ?? const <AqiHourPoint>[];
      AqiTrendView? trendView;
      if (trendPoints.isNotEmpty) {
        final views = <AqiTrendPointView>[];
        int? bestAqi;
        int? bestHour;
        int? worstAqi;
        int? worstHour;
        for (final point in trendPoints.take(24)) {
          final value = point.cnAqi;
          if (value == null) continue;
          final hour = (((point.time + data.utcOffsetSeconds) % 86400) ~/ 3600);
          views.add(
            AqiTrendPointView(
              hour: hour,
              aqi: value,
              colorKey: aqiBandInfo(value).colorKey,
            ),
          );
          if (bestAqi == null || value < bestAqi) {
            bestAqi = value;
            bestHour = hour;
          }
          if (worstAqi == null || value > worstAqi) {
            worstAqi = value;
            worstHour = hour;
          }
        }
        if (views.isNotEmpty) {
          trendView = AqiTrendView(
            points: views,
            bestLabel:
                '${_two(bestHour!)}:00 ${aqiBandInfo(bestAqi).label} $bestAqi',
            worstLabel:
                '${_two(worstHour!)}:00 ${aqiBandInfo(worstAqi).label} $worstAqi',
          );
        }
      }

      aqiView = AqiView(
        trend: trendView,
        value: fmt.format(reading.value!.toDouble(), ValueStyle.aqi),
        bandLabel: band.label,
        colorKey: band.colorKey,
        advice: band.advice,
        isOfficial: reading.standard == AqiStandard.cnOfficial,
        isWindowShort: reading.windowShort,
        primaryLabel: reading.primary == null
            ? null
            : AqiItem.label(reading.primary!),
        items: sorted
            .map(
              (e) => AqiItemView(
                label: AqiItem.label(e.pollutant),
                value: '${e.iaqi}',
                isPrimary: e.isPrimary,
                concentrationLabel: e.pollutant == Pollutant.co
                    ? '${e.concentration.toStringAsFixed(1)}mg/m³'
                    : '${e.concentration.toStringAsFixed(0)}μg/m³',
              ),
            )
            .toList(),
      );
    }
  }

  // 分钟级降水（W-14）
  String? minutelyLabel;
  final minutelyPoints = minutely?.data;
  if (minutelyPoints != null && minutelyPoints.isNotEmpty) {
    final nowcast = precipNowcast(points: minutelyPoints, now: now);
    minutelyLabel = _nowcastLabel(nowcast, now);
  }

  // 预警（S-07）：无能力位时整块不渲染
  var alertViews = <AlertView>[];
  var alertOverflow = 0;
  final showAlerts = capabilities?.showAlerts ?? true;
  if (showAlerts && alerts.isNotEmpty) {
    final merged = mergeAlerts(alerts, now: now, displayLimit: 1);
    alertViews = merged.alerts
        .take(1)
        .map(
          (a) => AlertView(
            title: a.title,
            severity: a.severity,
            colorKey: _alertColorKey(a.severity),
            source: a.source,
            description: a.description,
            endAt: a.endAt,
            issuedAt: a.issuedAt,
            eventCode: a.eventCode,
          ),
        )
        .toList();
    alertOverflow = merged.overflowCount;
  }

  // 建议（W-16）
  final advice = buildAdvice(
    AdviceInput(
      apparentC: feelsC,
      precipProbMax: _maxProbNext6h(data.hourly, now),
      windKmh: current.windKmh,
      gustKmh: current.gustKmh,
      uvMax: uvMax,
      kind: kind,
      precipState: minutelyPoints == null || minutelyPoints.isEmpty
          ? null
          : precipNowcast(points: minutelyPoints, now: now).state,
      alerts: alerts,
      alertsUnavailable: degraded.contains(DegradedFlag.alerts),
    ),
  ).map((a) => a.text).toList();

  // 降级提示（角标）
  final notes = <String>[];
  if (degraded.contains(DegradedFlag.forecastStale)) notes.add('显示的是上次数据');
  if (degraded.contains(DegradedFlag.aqi)) notes.add('空气质量暂不可用');
  if (degraded.contains(DegradedFlag.minutely)) notes.add('降水提示暂不可用');
  if (degraded.contains(DegradedFlag.alerts)) notes.add('预警信息暂不可用');

  final highLow = today == null
      ? '— / —'
      : '${fmt.format(today.tMaxC, ValueStyle.temperature, units: units)} / '
            '${fmt.format(today.tMinC, ValueStyle.temperature, units: units)}';

  return ViewData(
    cityName: location.displayName,
    updatedLabel: fmt.relativeTime(now, forecast.fetchedAt, tz, timeBase),
    tempLabel: fmt.format(current.tempC, ValueStyle.temperature, units: units),
    feelsLabel:
        '体感 ${fmt.format(feelsC, ValueStyle.temperature, units: units)}',
    conditionLabel: intensityLabel(kind, intensity),
    highLowLabel: highLow,
    kind: kind,
    isDay: sun.isDay,
    gradientBase: gradient,
    localHour: timeBase.localHourFraction(now, tz),
    cloudCover: current.cloudPct,
    hours: hours,
    days: dayViews,
    metrics: metrics,
    advice: advice,
    minutelyLabel: minutelyLabel,
    aqi: aqiView,
    alerts: alertViews,
    alertOverflow: alertOverflow,
    dateHeader: fmt.dateHeader(now, tz, timeBase),
    isStale:
        degraded.contains(DegradedFlag.stale) ||
        degraded.contains(DegradedFlag.forecastStale),
    hourlyShort: window.isShort,
    curve: normalizedCurve,
    sunProgress: sunProgressValue is SunProgressValue
        ? sunProgressValue.progress
        : null,
    degradedNotes: notes,
  );
}

String _sunLabel(DayPoint? day, TimeBase timeBase, String tz) {
  if (day?.sunrise == null || day?.sunset == null) return kAbsentDash;
  return '${timeBase.hhmm(day!.sunrise!, tz)} / ${timeBase.hhmm(day.sunset!, tz)}';
}

String? _nowcastLabel(PrecipNowcast nowcast, int now) {
  final at = nowcast.at;
  final minutes = at == null ? null : ((at - now) / 60).round();
  switch (nowcast.state) {
    case PrecipState.none:
      return null;
    case PrecipState.starting:
      if (minutes == null) return '即将下雨';
      return minutes <= 1 ? '马上开始下雨' : '约 $minutes 分钟后开始下雨';
    case PrecipState.ongoing:
      return '正在下雨';
    case PrecipState.ending:
      if (minutes == null) return '雨势即将减弱';
      return '约 $minutes 分钟后雨停';
  }
}

int? _maxProbNext6h(List<HourPoint> hourly, int now) {
  int? best;
  for (final p in hourly) {
    if (p.time < now || p.time > now + 6 * 3600) continue;
    final prob = p.probPct;
    if (prob == null) continue;
    if (best == null || prob > best) best = prob;
  }
  return best;
}

String _alertColorKey(AlertSeverity severity) => switch (severity) {
  AlertSeverity.red => 'alert.red',
  AlertSeverity.orange => 'alert.orange',
  AlertSeverity.yellow => 'alert.yellow',
  AlertSeverity.blue => 'alert.blue',
};

/// 两位小时（0 → "00"）。
String _two(int value) => value.toString().padLeft(2, '0');

/// 风指标的值：平均风 +「阵风」括号（S-1）。
///
/// 只在阵风明显大于平均风（≥1.4 倍且差值 ≥15km/h）时追加，
/// 否则日常数据每行都带括号，反而成噪音。
String _windValue(
  CurrentWeather current,
  WindDirection wind,
  ValueFormatter fmt,
  UnitSet units,
) {
  final base =
      '${wind.label} ${fmt.format(current.windKmh, ValueStyle.wind, units: units)}';
  final gust = current.gustKmh;
  if (gust <= 0 || gust < current.windKmh * 1.4 || gust - current.windKmh < 15) {
    return base;
  }
  return '$base（阵风 ${fmt.format(gust, ValueStyle.wind, units: units)}）';
}

/// 风指标的读屏标签，与 [_windValue] 保持一致（E-05）。
String _windSemantics(
  CurrentWeather current,
  WindDirection wind,
  ValueFormatter fmt,
  UnitSet units,
) {
  final base =
      '${wind.label}风 ${fmt.format(current.windKmh, ValueStyle.wind, units: units)}';
  final gust = current.gustKmh;
  if (gust <= 0 || gust < current.windKmh * 1.4 || gust - current.windKmh < 15) {
    return base;
  }
  return '$base，阵风 ${fmt.format(gust, ValueStyle.wind, units: units)}';
}
