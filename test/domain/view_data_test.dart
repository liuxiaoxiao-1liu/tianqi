// T/W/Q 的组合出口 —— buildViewData（03 各算法的集成层，E-06 domain 覆盖率）。
//
// 这里不重复断言单条算法（已在 t*/w*/q* 覆盖），只验证：
// 派生值一次算完、UI 只负责画；缺失/降级不产生异常或空壳。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/core/units.dart';
import 'package:tianqi/domain/cache_policy/c01_cache_key.dart';
import 'package:tianqi/domain/models/air_quality.dart';
import 'package:tianqi/domain/models/forecast_data.dart';
import 'package:tianqi/domain/models/life_index.dart';
import 'package:tianqi/domain/models/location.dart';
import 'package:tianqi/domain/models/minutely_point.dart';
import 'package:tianqi/domain/models/settings.dart';
import 'package:tianqi/domain/models/snapshot.dart';
import 'package:tianqi/domain/models/weather_alert.dart';
import 'package:tianqi/domain/models/weather_kind.dart';
import 'package:tianqi/domain/provider/capability.dart';
import 'package:tianqi/domain/time/t01_time_base.dart';
import 'package:tianqi/domain/view/build_view_data.dart';
import 'package:tianqi/domain/view/view_data.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import '../fixtures/forecast_fixture.dart';

const String kTz = 'Asia/Shanghai';
// 2026-11-15 00:00 +08
const int kDayStart = 1794672000;
const int kNow = kDayStart + 10 * 3600; // 10:00

const Location kLocation = Location(
  id: 'geo:30.294,120.164',
  name: '杭州',
  lat: 30.294,
  lon: 120.164,
  tz: kTz,
  admin1: '浙江',
  countryCode: 'CN',
  nameSource: LocationNameSource.geocode,
);

ForecastData forecast({
  int hours = 240,
  int days = 10,
  int startTime = kDayStart,
}) =>
    ForecastData.fromApiJson(validForecastJson(startTime: startTime, hours: hours, days: days));

ViewData build({
  ForecastData? data,
  Section<AirQuality>? aqi,
  Section<List<MinutelyPoint>>? minutely,
  List<WeatherAlert> alerts = const [],
  Section<List<LifeIndex>>? indices,
  DegradedFlags degraded = const DegradedFlags(),
  UiCapabilities? capabilities,
  AppSettings settings = const AppSettings(),
  int now = kNow,
  Location location = kLocation,
}) {
  final tb = TimeBase();
  return buildViewData(
    forecast: Section<ForecastData>(data: data ?? forecast(), fetchedAt: now),
    location: location,
    settings: settings,
    now: now,
    timeBase: tb,
    aqi: aqi,
    minutely: minutely,
    alerts: alerts,
    indices: indices,
    degraded: degraded,
    capabilities: capabilities,
  );
}

void main() {
  setUpAll(tzdata.initializeTimeZones);

  group('P2-4 生活指数', () {
    test('有指数 → 映射为渲染数据，等级 ≥4 标记强调', () {
      final v = build(
        indices: Section<List<LifeIndex>>(
          data: const <LifeIndex>[
            LifeIndex(type: '1', name: '运动', level: 3, category: '较适宜', text: '天气不错'),
            LifeIndex(type: '2', name: '洗车', level: 5, category: '适宜'),
          ],
          fetchedAt: kNow,
        ),
      );
      expect(v.indices, hasLength(2));
      expect(v.indices.first.name, '运动');
      expect(v.indices.first.category, '较适宜');
      expect(v.indices.first.text, '天气不错');
      expect(v.indices.first.isStrong, isFalse);
      expect(v.indices.last.isStrong, isTrue);
    });

    test('无指数 / 空列表 → 空（卡片整块不渲染，不是空壳）', () {
      expect(build().indices, isEmpty);
      expect(
        build(
          indices: Section<List<LifeIndex>>(
            data: const <LifeIndex>[],
            fetchedAt: kNow,
          ),
        ).indices,
        isEmpty,
      );
    });
  });

  group('主屏基础字段', () {
    test('城市名 / 温度 / 体感 / 天气文案 / 今日高低温', () {
      final v = build();
      expect(v.cityName, '浙江·杭州');
      expect(v.tempLabel, '16°C');
      expect(v.feelsLabel, '体感 17°C');
      expect(v.conditionLabel, '阴'); // code 3 → overcast，强度 none
      expect(v.kind, WeatherKind.overcast);
      expect(v.highLowLabel, '20°C / 10°C');
      expect(v.dateHeader, '11-15 周日');
      expect(v.updatedLabel, '刚刚');
      expect(v.isStale, isFalse);
    });

    test('W-04：接口 is_day=0 但太阳几何判定为白天 → 以几何为准', () {
      final v = build();
      expect(v.isDay, isTrue);
      expect(v.localHour, closeTo(10.0, 1e-9));
    });

    test('英制单位：温度 / 风 / 气压同时切换（切单位不发请求）', () {
      final v = build(settings: const AppSettings(units: UnitSet.imperial));
      expect(v.tempLabel, '61°F'); // 16.3°C
      expect(v.metrics.firstWhere((m) => m.key == 'pressure').value, '30inHg');
    });

    test('中文城市名按 nameSource 生成（当前位置 / 附近）', () {
      final cur = build(
        location: kLocation.copyWith(name: '当前位置', nameSource: LocationNameSource.coords),
      );
      expect(cur.cityName, '当前位置');

      final near = build(
        location: kLocation.copyWith(name: '杭州', nameSource: LocationNameSource.nearby),
      );
      expect(near.cityName, '附近 · 杭州');
    });
  });

  group('逐小时（W-06）', () {
    test('24 个点，首点标「现在」，其余为「N时」', () {
      final v = build();
      expect(v.hours, hasLength(24));
      expect(v.hours.first.isNow, isTrue);
      expect(v.hours.first.hourLabel, '现在');
      expect(v.hours[1].hourLabel, '11时');
      expect(v.hours[1].tempLabel, endsWith('°C'));
      expect(v.hourlyShort, isFalse);
    });

    test('probLabel 缺失时为 null（T-02 不显示 0%）', () {
      final json = validForecastJson(startTime: kDayStart, hours: 48, days: 2);
      final probs = (json['hourly'] as Map)['precipitation_probability'] as List;
      probs[10] = null;
      final v = build(data: ForecastData.fromApiJson(json));
      expect(v.hours.first.probLabel, isNull);
    });

    test('数据不足 → hourlyShort 标记（UI 显示「预报缺段」）', () {
      final v = build(data: forecast(hours: 6, days: 1));
      expect(v.hours.length, lessThan(24));
      expect(v.hourlyShort, isTrue);
    });

    test('温度曲线与个小时点等长，且坐标在 [0,1]', () {
      final v = build();
      expect(v.curve, hasLength(v.hours.length));
      expect(v.hasCurve, isTrue);
      for (final p in v.curve) {
        expect(p.x, inInclusiveRange(0, 1));
        expect(p.y, inInclusiveRange(0, 1));
      }
    });
  });

  group('逐日（W-08）', () {
    test('最多 7 天，首两天为「今天/明天」', () {
      final v = build();
      expect(v.days, hasLength(7));
      expect(v.days[0].dayLabel, '今天');
      expect(v.days[1].dayLabel, '明天');
      expect(v.days[2].dayLabel, startsWith('周'));
      expect(v.days[0].dateLabel, '11-15');
      expect(v.days[0].highLabel, '20°C');
      expect(v.days[0].lowLabel, '10°C');
    });

    test('归一化区间落在 [0,1] 且 l <= r', () {
      final v = build();
      for (final d in v.days) {
        expect(d.rangeL, inInclusiveRange(0, 1));
        expect(d.rangeR, inInclusiveRange(0, 1));
        expect(d.rangeR, greaterThanOrEqualTo(d.rangeL));
      }
    });

    test('uvLabel 与 probLabel 缺失时为 null', () {
      final json = validForecastJson(startTime: kDayStart, hours: 48, days: 3);
      final daily = json['daily'] as Map;
      (daily['uv_index_max'] as List)[0] = null;
      (daily['precipitation_probability_max'] as List)[0] = null;
      final v = build(data: ForecastData.fromApiJson(json));
      expect(v.days.first.uvLabel, isNull);
      expect(v.days.first.probLabel, isNull);
    });
  });

  group('指标网格（W-05/W-09/W-11/W-12）', () {
    test('七项指标齐全，值符合手册格式', () {
      final v = build();
      final byKey = {for (final m in v.metrics) m.key: m};
      expect(byKey.keys, containsAll(['humidity', 'wind', 'pressure', 'uv', 'dew', 'sunrise', 'daylight']));

      expect(byKey['humidity']!.value, '96%');
      expect(byKey['wind']!.value, '北 10km/h');
      expect(byKey['wind']!.semanticsLabel, contains('北风'));
      expect(byKey['pressure']!.value, '1017hPa');
      expect(byKey['pressure']!.trend, '下降'); // 3 小时变压 -7hPa
      expect(byKey['uv']!.value, startsWith('弱'));
      expect(byKey['dew']!.value, endsWith('°C'));
      expect(byKey['sunrise']!.value, '06:00 / 18:00');
      expect(byKey['daylight']!.value, '12小时00分');
    });

    test('气压趋势：数据不足 3 小时 → 不显示 trend', () {
      final data = forecast(hours: 6, days: 1, startTime: kNow - 3600);
      final v = build(data: data, now: kNow);
      final pressure = v.metrics.firstWhere((m) => m.key == 'pressure');
      expect(pressure.trend, isNull);
    });

    test('缺 UV 时指标显示「—」', () {
      final json = validForecastJson(startTime: kDayStart, hours: 48, days: 2);
      ((json['daily'] as Map)['uv_index_max'] as List)[0] = null;
      final v = build(data: ForecastData.fromApiJson(json));
      expect(v.metrics.firstWhere((m) => m.key == 'uv').value, '—');
    });

    test('每项都有读屏标签（E-05）', () {
      for (final m in build().metrics) {
        expect(m.accessibilityLabel, isNotEmpty, reason: m.key);
      }
    });
  });

  group('AQI 卡片（Q-01…Q-04）', () {
    test('有 AQ 数据 → AqiView 字段齐全，口径标注为自算', () {
      final v = build(
        aqi: Section<AirQuality>(
          data: AirQuality.fromApiJson(validAqiJson(startTime: kDayStart - 24 * 3600)),
          fetchedAt: kNow,
        ),
      );
      final aqi = v.aqi!;
      expect(aqi.value, isNotEmpty);
      expect(aqi.bandLabel, isNotEmpty);
      expect(aqi.colorKey, startsWith('aqi.'));
      expect(aqi.advice, isNotEmpty);
      expect(aqi.isOfficial, isFalse);
      expect(aqi.items, isNotEmpty);
      expect(aqi.items.length, lessThanOrEqualTo(4));
      expect(aqi.items.first.concentrationLabel, endsWith('μg/m³'));
    });

    test('无 AQ 数据 → aqi 为 null（整块隐藏，不显示空壳）', () {
      expect(build().aqi, isNull);
    });

    test('官方国标口径 → isOfficial=true', () {
      final v = build(
        aqi: Section<AirQuality>(
          data: const AirQuality(time: kNow, cnAqi: 42),
          fetchedAt: kNow,
        ),
      );
      expect(v.aqi!.isOfficial, isTrue);
      expect(v.aqi!.value, '42');
    });
  });

  group('分钟级降水（W-14）', () {
    test('30 分钟后开始下雨 → 文案带分钟数', () {
      final points = List<MinutelyPoint>.generate(
        6,
        (i) => MinutelyPoint(
          time: kNow + i * 900,
          precipMm: (i == 2 || i == 3) ? 0.5 : 0.0,
          probPct: i >= 2 ? 80 : 0,
        ),
      );
      final v = build(minutely: Section(data: points, fetchedAt: kNow));
      expect(v.minutelyLabel, '约 30 分钟后开始下雨');
    });

    test('正在下雨 → 「正在下雨」', () {
      final points = List<MinutelyPoint>.generate(
        6,
        (i) => MinutelyPoint(time: kNow + i * 900, precipMm: 0.5, probPct: 90),
      );
      final v = build(minutely: Section(data: points, fetchedAt: kNow));
      expect(v.minutelyLabel, '正在下雨');
    });

    test('无降水 → 提示条整条不出现（null）', () {
      final points = List<MinutelyPoint>.generate(
        6,
        (i) => MinutelyPoint(time: kNow + i * 900, precipMm: 0, probPct: 0),
      );
      expect(build(minutely: Section(data: points, fetchedAt: kNow)).minutelyLabel, isNull);
    });

    test('minutely 未请求 → null', () {
      expect(build().minutelyLabel, isNull);
    });
  });

  group('预警（S-07 + W-16）', () {
    WeatherAlert alert(AlertSeverity s) => WeatherAlert(
          id: 'a',
          title: '暴雨${s.name}预警',
          severity: s,
          startAt: kNow - 3600,
          endAt: kNow + 3600,
          eventCode: 'rain',
          source: '中央气象台',
        );

    test('橙色预警 → 预警条一条，建议让位为预警标题', () {
      final v = build(alerts: [alert(AlertSeverity.orange)]);
      expect(v.alerts, hasLength(1));
      expect(v.alerts.single.colorKey, 'alert.orange');
      expect(v.alerts.single.source, '中央气象台');
      expect(v.advice, hasLength(1));
      expect(v.advice.single, contains('暴雨'));
      expect(v.alertOverflow, 0);
    });

    test('多条预警 → 只展示 1 条 + overflow 计数', () {
      final v = build(alerts: [
        alert(AlertSeverity.orange),
        WeatherAlert(
          id: 'b',
          title: '大风黄色预警',
          severity: AlertSeverity.yellow,
          startAt: kNow - 3600,
          endAt: kNow + 3600,
          eventCode: 'wind',
        ),
      ]);
      expect(v.alerts, hasLength(1));
      expect(v.alertOverflow, 1);
    });

    test('能力位缺失 ALERT → 整块不渲染', () {
      final v = build(
        alerts: [alert(AlertSeverity.red)],
        capabilities: UiCapabilities(CapabilitySet.of([Capability.forecast])),
      );
      expect(v.alerts, isEmpty);
    });

    test('预警数据不可用 → 中性文案（不给错误安心感）', () {
      final v = build(degraded: const DegradedFlags({DegradedFlag.alerts}));
      expect(v.advice.single, '暂未获取到预警信息');
    });
  });

  group('降级与 stale（T-04 / C-03）', () {
    test('五个降级标记各自的角标文案', () {
      final v = build(
        degraded: const DegradedFlags({
          DegradedFlag.forecastStale,
          DegradedFlag.aqi,
          DegradedFlag.minutely,
          DegradedFlag.alerts,
          DegradedFlag.stale,
        }),
      );
      expect(v.isStale, isTrue);
      expect(v.degradedNotes, hasLength(4));
      expect(v.degradedNotes.join('|'), contains('显示的是上次数据'));
      expect(v.degradedNotes.join('|'), contains('空气质量暂不可用'));
      expect(v.degradedNotes.join('|'), contains('降水提示暂不可用'));
      expect(v.degradedNotes.join('|'), contains('预警信息暂不可用'));
    });

    test('无降级 → 无角标', () {
      expect(build().degradedNotes, isEmpty);
    });
  });

  group('边界数据不抛', () {
    test('只有 1 个逐小时点（当前点之后无数据）→ 小时列表为空但页面不崩', () {
      final data = forecast(hours: 1, days: 1);
      final v = build(data: data);
      expect(v.cityName, isNotEmpty);
      expect(v.hours, isEmpty);
      expect(v.hourlyShort, isTrue);
      expect(v.days, hasLength(1));
      expect(v.curve, isEmpty);
      expect(v.hasCurve, isFalse);
    });

    test('温度元素全为 null（02 §4.2 元素可空）→ 解码不崩、曲线不产生 NaN', () {
      final json = validForecastJson(startTime: kDayStart, hours: 48, days: 2);
      final temps = (json['hourly'] as Map)['temperature_2m'] as List;
      for (var i = 0; i < temps.length; i++) {
        temps[i] = null;
      }
      final v = build(data: ForecastData.fromApiJson(json));
      for (final p in v.curve) {
        expect(p.y.isNaN, isFalse);
      }
      expect(v.tempLabel, '16°C'); // current 仍有效
    });

    test('缓存键版本常量在 ViewData 构建后保持不变（C-01）', () {
      build();
      expect(kCacheSchemaVersion, 4);
    });
  });
}
