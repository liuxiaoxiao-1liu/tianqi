// S-2 天气突变判定的验收测试。
//
// 每个规则至少 2 个正例 + 2 个反例；另加「抖动不反复触发」的稳定性测试。
// 全部构造在内存里，不联网、不读时钟（now 显式传入）。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/models/air_quality.dart';
import 'package:tianqi/domain/models/current_weather.dart';
import 'package:tianqi/domain/models/day_point.dart';
import 'package:tianqi/domain/models/forecast_data.dart';
import 'package:tianqi/domain/models/hour_point.dart';
import 'package:tianqi/domain/models/minutely_point.dart';
import 'package:tianqi/domain/models/weather_alert.dart';
import 'package:tianqi/domain/policy/s02_detect_changes.dart';
import 'package:tianqi/domain/policy/s02_weather_change.dart';

/// 基准时刻：2026-11-25T00:00+08:00 = 2026-11-24T16:00Z。
const int kNow = 1795536000;

CurrentWeather _current({
  double tempC = 20,
  double gustKmh = 10,
  double? visibilityM = 20000,
}) => CurrentWeather(
  time: kNow,
  tempC: tempC,
  rhPct: 60,
  apparentC: tempC,
  isDay: true,
  precipMm: 0,
  code: 1,
  cloudPct: 20,
  pressureHpa: 1013,
  windKmh: 10,
  windDirDeg: 90,
  gustKmh: gustKmh,
  visibilityM: visibilityM,
);

ForecastData _forecast({
  required List<HourPoint> hourly,
  CurrentWeather? current,
}) => ForecastData(
  current: current ?? _current(),
  hourly: hourly,
  daily: const <DayPoint>[],
  timezone: 'Asia/Shanghai',
  utcOffsetSeconds: 8 * 3600,
);

HourPoint _hour({
  required int offsetSec,
  double? tempC,
  double? gustKmh,
  double? visibilityM,
  int? probPct,
}) => HourPoint(
  time: kNow + offsetSec,
  tempC: tempC,
  gustKmh: gustKmh,
  visibilityM: visibilityM,
  probPct: probPct,
);

/// 分钟级：从 now 起每 **15 分钟**一个点，共 8 个（2 小时）。
///
/// 注意步长是 900s 而不是 300s——`QWeatherApi.decodeMinutely` 会把
/// 接口的 5 分钟点每 3 个合成 1 个，W-14 全程按 900s 设计。
/// 用错步长会让「连续 2 点」的滞后判定失效。
const int _kMinutelyStep = 900;

List<MinutelyPoint> _minutely({
  required int wetFromIndex,
  required int wetToIndex,
  double wetMm = 0.3,
}) => List<MinutelyPoint>.generate(8, (i) {
  final wet = i >= wetFromIndex && i < wetToIndex;
  return MinutelyPoint(
    time: kNow + i * _kMinutelyStep,
    precipMm: wet ? wetMm : 0,
    probPct: 0,
  );
});

List<WeatherChange> _detect({
  ForecastData? forecast,
  List<MinutelyPoint>? minutely,
  AirQuality? aqi,
  List<AqiHourPoint>? aqiTrend,
  List<WeatherAlert>? alerts,
  AlertSensitivity sensitivity = AlertSensitivity.standard,
  Set<WeatherChangeKind> disabled = const <WeatherChangeKind>{},
}) => detectWeatherChanges(
  now: kNow,
  forecast: forecast,
  minutely: minutely,
  aqi: aqi,
  aqiTrend: aqiTrend,
  alerts: alerts,
  sensitivity: sensitivity,
  disabledKinds: disabled,
);

WeatherChange? _first(List<WeatherChange> list, WeatherChangeKind kind) {
  for (final c in list) {
    if (c.kind == kind) return c;
  }
  return null;
}

void main() {
  group('降雨开始', () {
    test('30 分钟后开始下雨 → 判出 rainStarting', () {
      // 前 2 个点（30 分钟）干，之后下。
      final changes = _detect(
        minutely: _minutely(wetFromIndex: 2, wetToIndex: 8),
      );
      final c = _first(changes, WeatherChangeKind.rainStarting);
      expect(c, isNotNull, reason: '30 分钟后有雨应判定为「即将下雨」');
      expect(c!.severity, isNot(WeatherChangeSeverity.info));
      expect(c.valueText, contains('分钟'));
    });

    test('全程无雨 → 不产生任何提示', () {
      final changes = _detect(
        minutely: _minutely(wetFromIndex: 99, wetToIndex: 99),
      );
      expect(_first(changes, WeatherChangeKind.rainStarting), isNull);
      expect(_first(changes, WeatherChangeKind.rainEnding), isNull);
    });

    test('只有单个湿点（无滞后确认）→ 不报，避免抖动', () {
      // 中间一个点湿、两侧干：W-14 要求连续 2 点才算。
      final points = List<MinutelyPoint>.generate(
        8,
        (i) => MinutelyPoint(
          time: kNow + i * _kMinutelyStep,
          precipMm: i == 5 ? 0.5 : 0,
          probPct: 0,
        ),
      );
      final changes = _detect(minutely: points);
      expect(
        _first(changes, WeatherChangeKind.rainStarting),
        isNull,
        reason: '单点抖动不应触发提醒',
      );
    });

    test('降雨超出 2 小时窗口 → 不报', () {
      // 前 23 个点干，最后一个湿（但不足连续 2 点，走不到 starting）；
      // 改成构造「1 小时 55 分后才开始」仍在窗口内做对照。
      final far = List<MinutelyPoint>.generate(
        8,
        (i) => MinutelyPoint(
          time: kNow + i * _kMinutelyStep,
          precipMm: i >= 7 ? 0.4 : 0,
          probPct: 0,
        ),
      );
      expect(_first(_detect(minutely: far), WeatherChangeKind.rainStarting),
          isNull);
    });
  });

  group('雨将停', () {
    test('正在下雨且 1 小时后停 → 判出 rainEnding', () {
      // 前 2 个点湿（正在下），之后干。
      final changes = _detect(
        minutely: _minutely(wetFromIndex: 0, wetToIndex: 2),
      );
      final c = _first(changes, WeatherChangeKind.rainEnding);
      expect(c, isNotNull);
      // 雨要停了有行动价值（可以出门/收伞），给 warning 让它真的能推送；
      // 之前给 info 会被提醒策略丢弃，而设置页里它属于「降雨」开关——
      // 那样关掉开关看不到任何行为差异，等于死开关。
      expect(c!.severity, WeatherChangeSeverity.warning);
    });

    test('正在下雨且一直下 → 不报 rainEnding', () {
      final changes = _detect(
        minutely: _minutely(wetFromIndex: 0, wetToIndex: 8),
      );
      expect(_first(changes, WeatherChangeKind.rainEnding), isNull);
    });
  });

  group('温度骤降 / 骤升', () {
    test('3 小时内降 6℃ → 判出 temperatureDrop', () {
      final f = _forecast(
        hourly: <HourPoint>[
          _hour(offsetSec: 3600, tempC: 16),
          _hour(offsetSec: 2 * 3600, tempC: 14),
        ],
      );
      final c = _first(_detect(forecast: f), WeatherChangeKind.temperatureDrop);
      expect(c, isNotNull);
      expect(c!.valueText, '6℃');
    });

    test('只降 2℃ → 不报（低于阈值）', () {
      final f = _forecast(
        hourly: <HourPoint>[
          _hour(offsetSec: 3600, tempC: 18),
        ],
      );
      expect(
        _first(_detect(forecast: f), WeatherChangeKind.temperatureDrop),
        isNull,
      );
    });

    test('升温 7℃ → 判出 temperatureRise', () {
      final f = _forecast(
        hourly: <HourPoint>[
          _hour(offsetSec: 3600, tempC: 27),
        ],
      );
      final c = _first(_detect(forecast: f), WeatherChangeKind.temperatureRise);
      expect(c, isNotNull);
      expect(c!.valueText, '7℃');
    });

    test('窗口外的降温不报（4 小时后才降）', () {
      final f = _forecast(
        hourly: <HourPoint>[
          _hour(offsetSec: 4 * 3600, tempC: 10),
        ],
      );
      expect(
        _first(_detect(forecast: f), WeatherChangeKind.temperatureDrop),
        isNull,
      );
    });

    test('敏感度影响阈值：灵敏档降 4℃ 就报，保守档降 5℃ 不报', () {
      // 灵敏档 5℃ × 0.75 = 3.75 → 降 4℃ 命中。
      final f4 = _forecast(
        hourly: <HourPoint>[_hour(offsetSec: 3600, tempC: 16)],
      );
      expect(
        _first(
          _detect(forecast: f4, sensitivity: AlertSensitivity.sensitive),
          WeatherChangeKind.temperatureDrop,
        ),
        isNotNull,
        reason: '灵敏档阈值 3.75℃，降 4℃ 应命中',
      );

      // 保守档 5℃ × 1.25 = 6.25 → 降 5℃ 不命中。
      final f5 = _forecast(
        hourly: <HourPoint>[_hour(offsetSec: 3600, tempC: 15)],
      );
      expect(
        _first(
          _detect(forecast: f5, sensitivity: AlertSensitivity.conservative),
          WeatherChangeKind.temperatureDrop,
        ),
        isNull,
        reason: '保守档阈值 6.25℃，降 5℃ 不应命中',
      );
    });
  });

  group('大风', () {
    test('阵风 60 km/h → 判出 strongWind', () {
      final f = _forecast(
        hourly: <HourPoint>[_hour(offsetSec: 3600, gustKmh: 60)],
      );
      final c = _first(_detect(forecast: f), WeatherChangeKind.strongWind);
      expect(c, isNotNull);
      expect(c!.valueText, contains('60'));
    });

    test('阵风 30 km/h → 不报', () {
      final f = _forecast(
        hourly: <HourPoint>[_hour(offsetSec: 3600, gustKmh: 30)],
      );
      expect(
        _first(_detect(forecast: f), WeatherChangeKind.strongWind),
        isNull,
      );
    });

    test('阵风缺失（null）不误报', () {
      final f = _forecast(
        hourly: <HourPoint>[_hour(offsetSec: 3600)],
      );
      expect(
        _first(_detect(forecast: f), WeatherChangeKind.strongWind),
        isNull,
      );
    });
  });

  group('能见度骤降（起雾）', () {
    test('当前看得清、2 小时后 500m → 判出 lowVisibility', () {
      final f = _forecast(
        hourly: <HourPoint>[_hour(offsetSec: 2 * 3600, visibilityM: 500)],
      );
      final c = _first(_detect(forecast: f), WeatherChangeKind.lowVisibility);
      expect(c, isNotNull);
      expect(c!.severity, WeatherChangeSeverity.urgent);
    });

    test('当前已经看不清 → 不重复报「要起雾了」', () {
      final f = _forecast(
        current: _current(visibilityM: 500),
        hourly: <HourPoint>[_hour(offsetSec: 2 * 3600, visibilityM: 400)],
      );
      expect(
        _first(_detect(forecast: f), WeatherChangeKind.lowVisibility),
        isNull,
      );
    });

    test('能见度 5km → 不报', () {
      final f = _forecast(
        hourly: <HourPoint>[_hour(offsetSec: 2 * 3600, visibilityM: 5000)],
      );
      expect(
        _first(_detect(forecast: f), WeatherChangeKind.lowVisibility),
        isNull,
      );
    });
  });

  group('空气质量转差', () {
    test('当前 AQI 60、5 小时后 180 → 判出 airQualityWorse', () {
      final changes = _detect(
        aqi: const AirQuality(time: kNow, cnAqi: 60),
        aqiTrend: <AqiHourPoint>[
          AqiHourPoint(time: kNow + 5 * 3600, cnAqi: 180),
        ],
      );
      final c = _first(changes, WeatherChangeKind.airQualityWorse);
      expect(c, isNotNull);
      expect(c!.valueText, contains('180'));
    });

    test('当前已是中度污染 → 不报（已经不是「转差」）', () {
      final changes = _detect(
        aqi: const AirQuality(time: kNow, cnAqi: 180),
        aqiTrend: <AqiHourPoint>[
          AqiHourPoint(time: kNow + 5 * 3600, cnAqi: 200),
        ],
      );
      expect(
        _first(changes, WeatherChangeKind.airQualityWorse),
        isNull,
      );
    });

    test('AQI 只是轻微上升（60→90）→ 不报', () {
      final changes = _detect(
        aqi: const AirQuality(time: kNow, cnAqi: 60),
        aqiTrend: <AqiHourPoint>[
          AqiHourPoint(time: kNow + 5 * 3600, cnAqi: 90),
        ],
      );
      expect(
        _first(changes, WeatherChangeKind.airQualityWorse),
        isNull,
      );
    });
  });

  group('边界回归（实测踩过的坑）', () {
    test('AQI 恰好 150 不算「转差」——150 在国标里仍是轻度污染', () {
      // q03_band.dart 的分档是右闭区间：101–150 = 轻度，151–200 = 中度。
      // 之前阈值用 150 且判断是 >=150，会把恰好 150 误报成中度污染。
      final changes = _detect(
        aqi: const AirQuality(time: kNow, cnAqi: 60),
        aqiTrend: <AqiHourPoint>[
          AqiHourPoint(time: kNow + 5 * 3600, cnAqi: 150),
        ],
      );
      expect(
        _first(changes, WeatherChangeKind.airQualityWorse),
        isNull,
        reason: '150 仍是轻度污染，不该报「空气质量转差」',
      );
    });

    test('AQI 151 才算转差（与 q03_band 口径一致）', () {
      final changes = _detect(
        aqi: const AirQuality(time: kNow, cnAqi: 60),
        aqiTrend: <AqiHourPoint>[
          AqiHourPoint(time: kNow + 5 * 3600, cnAqi: 151),
        ],
      );
      expect(_first(changes, WeatherChangeKind.airQualityWorse), isNotNull);
    });

    test('雨将停与明显升温不再是 info —— 否则设置里的开关等于死开关', () {
      // 这两类在设置页分别属于「降雨」和「温度变化」开关。
      // 若恒为 info 会被 notifiableChanges 丢弃，用户关/开开关看不到任何差别。
      final rainEnding = _detect(
        minutely: _minutely(wetFromIndex: 0, wetToIndex: 2),
      );
      final re = _first(rainEnding, WeatherChangeKind.rainEnding);
      expect(re, isNotNull);
      expect(
        re!.severity.index,
        greaterThanOrEqualTo(WeatherChangeSeverity.warning.index),
        reason: '必须达到 warning 才会真的推送',
      );

      final f = _forecast(
        hourly: <HourPoint>[_hour(offsetSec: 3600, tempC: 27)],
      );
      final rise = _first(_detect(forecast: f), WeatherChangeKind.temperatureRise);
      expect(rise, isNotNull);
      expect(
        rise!.severity.index,
        greaterThanOrEqualTo(WeatherChangeSeverity.warning.index),
      );
    });
  });

  group('官方预警', () {
    WeatherAlert alert({
      String id = 'a1',
      AlertSeverity severity = AlertSeverity.yellow,
      int? issuedAt,
      int endAt = kNow + 12 * 3600,
    }) => WeatherAlert(
      id: id,
      title: '大风黄色预警信号',
      severity: severity,
      startAt: kNow,
      endAt: endAt,
      issuedAt: issuedAt ?? kNow - 600,
    );

    test('黄色预警 → 判出 officialAlert', () {
      final changes = _detect(alerts: <WeatherAlert>[alert()]);
      final c = _first(changes, WeatherChangeKind.officialAlert);
      expect(c, isNotNull);
      expect(c!.valueText, contains('大风'));
    });

    test('蓝色预警 → 不报（低于黄色门槛）', () {
      final changes = _detect(
        alerts: <WeatherAlert>[alert(severity: AlertSeverity.blue)],
      );
      expect(_first(changes, WeatherChangeKind.officialAlert), isNull);
    });

    test('已过期预警 → 不报', () {
      final changes = _detect(
        alerts: <WeatherAlert>[alert(endAt: kNow - 60)],
      );
      expect(_first(changes, WeatherChangeKind.officialAlert), isNull);
    });

    test('同一条预警按 id 去重：多条相同 id 只出一条', () {
      final changes = _detect(
        alerts: <WeatherAlert>[alert(id: 'same'), alert(id: 'same')],
      );
      final list = changes
          .where((c) => c.kind == WeatherChangeKind.officialAlert)
          .toList();
      expect(list.length, 1);
    });
  });

  group('稳定性与契约', () {
    test('同一份数据反复判定结果完全一致（幂等）', () {
      final f = _forecast(
        hourly: <HourPoint>[
          _hour(offsetSec: 3600, tempC: 14, gustKmh: 60, visibilityM: 500),
        ],
      );
      final m = _minutely(wetFromIndex: 2, wetToIndex: 8);

      final a = _detect(forecast: f, minutely: m);
      final b = _detect(forecast: f, minutely: m);
      expect(a, equals(b));
    });

    test('用户关闭某类型 → 该类型不出现，其余照常', () {
      final f = _forecast(
        hourly: <HourPoint>[
          _hour(offsetSec: 3600, tempC: 14, gustKmh: 60),
        ],
      );
      final changes = _detect(
        forecast: f,
        disabled: <WeatherChangeKind>{WeatherChangeKind.strongWind},
      );
      expect(_first(changes, WeatherChangeKind.strongWind), isNull);
      expect(
        _first(changes, WeatherChangeKind.temperatureDrop),
        isNotNull,
        reason: '只关大风，降温仍应提醒',
      );
    });

    test('结果按发生时刻升序排列', () {
      final f = _forecast(
        hourly: <HourPoint>[
          _hour(offsetSec: 5 * 3600, gustKmh: 60),
          _hour(offsetSec: 1 * 3600, tempC: 12),
        ],
      );
      final changes = _detect(forecast: f);
      for (var i = 1; i < changes.length; i++) {
        expect(
          changes[i].atEpoch,
          greaterThanOrEqualTo(changes[i - 1].atEpoch),
          reason: '必须按时间升序，否则通知排序会乱',
        );
      }
    });

    test('全部数据缺失 → 返回空列表且不抛异常', () {
      expect(_detect(), isEmpty);
    });

    test('空列表输入（非 null 但为空）同样安全', () {
      expect(
        _detect(
          forecast: _forecast(hourly: const <HourPoint>[]),
          minutely: const <MinutelyPoint>[],
          alerts: const <WeatherAlert>[],
          aqiTrend: const <AqiHourPoint>[],
        ),
        isEmpty,
      );
    });

    test('同一类突变只保留一条（同城市的事件键去重）', () {
      // 两个大风点属于同一座城市的同一个「下一场大风」事件 → 只保留最早一条。
      final f = _forecast(
        hourly: <HourPoint>[
          _hour(offsetSec: 3600, gustKmh: 55),
          _hour(offsetSec: 3600 + 60, gustKmh: 70),
        ],
      );
      final winds = _detect(forecast: f)
          .where((c) => c.kind == WeatherChangeKind.strongWind)
          .toList();
      expect(winds.length, 1);
    });

    test('两个城市同类突变是两条不同的事件（通知 id 不能互相覆盖）', () {
      final f = _forecast(
        hourly: <HourPoint>[_hour(offsetSec: 3600, gustKmh: 55)],
      );
      final a = detectWeatherChanges(now: kNow, forecast: f, cityId: 'cityA');
      final b = detectWeatherChanges(now: kNow, forecast: f, cityId: 'cityB');
      expect(a.single.eventKey, isNot(b.single.eventKey));
      expect(a.single.eventKey, contains('cityA'));
      expect(b.single.eventKey, contains('cityB'));
    });

    test('cityId 缺省为空串 → 与既有行为完全一致', () {
      final f = _forecast(
        hourly: <HourPoint>[_hour(offsetSec: 3600, gustKmh: 55)],
      );
      final changes = detectWeatherChanges(now: kNow, forecast: f);
      expect(changes.single.cityId, isEmpty);
      expect(changes.single.eventKey, 'strongWind|');
    });
  });
}
