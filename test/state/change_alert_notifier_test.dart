// S-3 突变提醒的状态编排测试（ProviderContainer + FakeNotifier + 内存 KV）。
//
// 覆盖验收要求：「有突变→排了通知」「无突变→不排」「紧急度低的不排」
// 「重复调用不重复排程」，外加设置开关、敏感度、分类型关闭、失败不记账。
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/core/clock.dart';
import 'package:tianqi/data/cache/key_value_store.dart';
import 'package:tianqi/data/notifications/change_alert_store.dart';
import 'package:tianqi/data/settings/settings_store.dart';
import 'package:tianqi/domain/models/air_quality.dart';
import 'package:tianqi/domain/models/current_weather.dart';
import 'package:tianqi/domain/models/day_point.dart';
import 'package:tianqi/domain/models/forecast_data.dart';
import 'package:tianqi/domain/models/hour_point.dart';
import 'package:tianqi/domain/models/location.dart';
import 'package:tianqi/domain/models/minutely_point.dart';
import 'package:tianqi/domain/models/settings.dart';
import 'package:tianqi/domain/models/weather_alert.dart';
import 'package:tianqi/domain/policy/s02_weather_change.dart';
import 'package:tianqi/state/change_alert_notifier.dart';
import 'package:tianqi/state/city_notifier.dart';
import 'package:tianqi/state/providers.dart';
import 'package:tianqi/state/settings_notifier.dart';

import '../fixtures/fake_notifier.dart';

/// 基准时刻：2026-11-25T00:00+08:00 = 2026-11-24T16:00Z。
const int kNow = 1795536000;

const Location kHangzhou = Location(
  id: 'geo:30.294,120.164',
  name: '杭州',
  lat: 30.294,
  lon: 120.164,
  tz: 'Asia/Shanghai',
  admin1: '浙江',
);

/// 固定时钟。
class _FixedClock implements Clock {
  _FixedClock(this._now);
  final int _now;
  @override
  int now() => _now;
}

/// 固定设置（不触发 SettingsNotifier.build 里的异步读盘）。
class _FixedSettings extends SettingsNotifier {
  _FixedSettings(this._settings);
  final AppSettings _settings;

  @override
  AppSettings build() => _settings;
}

/// 固定城市（只为拿到 tz）。
class _FixedCity extends CityNotifier {
  _FixedCity(this._fixed);
  final CityListState _fixed;
  @override
  CityListState build() => _fixed;
}

CurrentWeather _current({double tempC = 20, double? visibilityM = 20000}) =>
    CurrentWeather(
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
      gustKmh: 10,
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
  int base = kNow,
}) => HourPoint(
  time: base + offsetSec,
  tempC: tempC,
  gustKmh: gustKmh,
  visibilityM: visibilityM,
);

/// 未来 1 小时阵风 60 km/h → 大风突变（warning）。
ForecastData forecastWithStrongWind({int base = kNow}) => _forecast(
  hourly: <HourPoint>[_hour(offsetSec: 3600, gustKmh: 60, base: base)],
);

/// 未来 1 小时降温 8℃ → 降温突变。
///
/// 注意：判定层给「降温」的严重度是 info（幅度 < 1.5 倍阈值），
/// 所以它属于「紧急度低 → 不排」的那一类，专门用来测打扰策略。
ForecastData forecastWithMildTempDrop() => _forecast(
  hourly: <HourPoint>[_hour(offsetSec: 3600, tempC: 13)],
);

/// 风平浪静：无任何突变。
ForecastData forecastCalm() => _forecast(
  hourly: <HourPoint>[_hour(offsetSec: 3600, tempC: 20, gustKmh: 8)],
);

/// 官方预警（提前量 0 → 立即弹）。
List<WeatherAlert> alertList() => <WeatherAlert>[
  WeatherAlert(
    id: 'alert-1',
    title: '暴雨橙色预警',
    severity: AlertSeverity.orange,
    startAt: kNow - 600,
    endAt: kNow + 6 * 3600,
    issuedAt: kNow - 600,
  ),
];

class _Env {
  _Env({
    AppSettings settings = const AppSettings(),
    bool throwOnScheduleChange = false,
    Map<String, String>? initialKv,
  }) {
    kv = MemoryKeyValueStore(initialKv);
    notifier = FakeNotifier(throwOnScheduleChange: throwOnScheduleChange);
    container = ProviderContainer(
      overrides: [
        keyValueStoreProvider.overrideWithValue(kv),
        notificationServiceProvider.overrideWithValue(notifier),
        clockProvider.overrideWithValue(_FixedClock(kNow)),
        settingsProvider.overrideWith(() => _FixedSettings(settings)),
        cityListProvider.overrideWith(
          () => _FixedCity(
            const CityListState(
              records: <LocationRecord>[
                LocationRecord(location: kHangzhou, order: 0),
              ],
              currentId: 'geo:30.294,120.164',
              isInitialized: true,
            ),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
  }

  late final MemoryKeyValueStore kv;
  late final FakeNotifier notifier;
  late final ProviderContainer container;

  ChangeAlertNotifier get subject =>
      container.read(changeAlertProvider.notifier);

  ChangeAlertState get state => container.read(changeAlertProvider);
}

void main() {
  group('有突变 → 排了通知', () {
    test('大风突变 → 调用排程一次，且排到预警渠道的 id 段', () async {
      final _Env env = _Env();
      await env.subject.evaluate(forecast: forecastWithStrongWind());

      expect(env.notifier.changeSchedules, hasLength(1));
      final FakeChangeSchedule schedule = env.notifier.lastChangeSchedule!;
      expect(schedule.changes, isNotEmpty);
      expect(schedule.scheduledIds, isNotEmpty);
      for (final int id in schedule.scheduledIds) {
        expect(id, inInclusiveRange(2001, 2099));
      }
      expect(env.state.scheduledCount, greaterThan(0));
      expect(env.state.lastEvaluatedAt, kNow);
      expect(env.state.lastError, isNull);
    });

    test('官方预警 → 立即弹，不进定时排程', () async {
      final _Env env = _Env();
      await env.subject.evaluate(alerts: alertList());

      expect(env.notifier.immediate, hasLength(1));
      expect(
        env.notifier.immediate.single.kind,
        WeatherChangeKind.officialAlert,
      );
      expect(env.notifier.lastChangeSchedule!.immediateIds, isNotEmpty);
      expect(env.notifier.lastChangeSchedule!.scheduledIds, isEmpty);
      expect(env.state.changes.single.valueText, '暴雨橙色预警');
    });

    test('去重记录落盘：同一 dedupeKey 被写进 SharedPreferences', () async {
      final _Env env = _Env();
      await env.subject.evaluate(forecast: forecastWithStrongWind());

      final String? raw = await env.kv.getString(ChangeAlertDedupeStore.key);
      expect(raw, isNotNull);
      expect(raw, contains('strongWind'));
    });

    test('用当前城市时区排程（跨时区不会错点）', () async {
      final _Env env = _Env();
      await env.subject.evaluate(forecast: forecastWithStrongWind());
      expect(env.notifier.lastChangeSchedule!.tzName, 'Asia/Shanghai');
    });
  });

  group('无突变 / 紧急度低 → 不排', () {
    test('风平浪静 → 根本不调用排程', () async {
      final _Env env = _Env();
      await env.subject.evaluate(forecast: forecastCalm());

      expect(env.notifier.changeSchedules, isEmpty);
      expect(env.state.scheduledCount, 0);
      expect(env.state.changes, isEmpty);
      expect(env.state.lastEvaluatedAt, kNow);
      expect(await env.kv.getString(ChangeAlertDedupeStore.key), isNull);
    });

    test('无任何输入 → 不排，也不写去重记录', () async {
      final _Env env = _Env();
      await env.subject.evaluate();

      expect(env.notifier.changeSchedules, isEmpty);
      expect(env.state.scheduledCount, 0);
    });

    test('只判出 info 级（小幅降温）→ 不打扰', () async {
      final _Env env = _Env();
      await env.subject.evaluate(forecast: forecastWithMildTempDrop());

      expect(env.notifier.changeSchedules, isEmpty);
      expect(env.state.scheduledCount, 0);
    });

    test('大雨但已来不及（提前量已过）→ 判定有结果但通知不排', () async {
      final _Env env = _Env();
      // 5 分钟后开始下雨，但降雨开始要提前 10 分钟：赶不上。
      final List<MinutelyPoint> minutely = List<MinutelyPoint>.generate(
        8,
        (int i) => MinutelyPoint(
          time: kNow + i * 900,
          precipMm: i >= 1 ? 0.5 : 0,
          probPct: 0,
        ),
      );
      // 把「现在」推到 10 分钟后：此时降雨已开始，提前量彻底过期。
      await env.subject.evaluate(minutely: minutely, now: kNow + 600);

      // 判定层确实认为「要下雨了」……
      expect(env.state.changes, isNotEmpty);
      // ……但排程计划里没有可排的动作（要么空、要么无定时项）。
      final FakeChangeSchedule? s = env.notifier.lastChangeSchedule;
      expect(s?.scheduledIds ?? const <int>[], isEmpty);
      expect(env.state.scheduledCount, 0);
    });
  });

  group('重复调用不重复排程', () {
    test('同一份数据连跑三次 → 只排一次', () async {
      final _Env env = _Env();
      for (var i = 0; i < 3; i++) {
        await env.subject.evaluate(forecast: forecastWithStrongWind());
      }

      expect(env.notifier.changeSchedules, hasLength(1));
      // 第一次确实排进去了；后两次被去重挡下（只记录、不再排程）。
      expect(env.notifier.changeSchedules.single.scheduledIds, isNotEmpty);
    });

    test('第二次调用后，去重集合里仍然只有一条记录', () async {
      final _Env env = _Env();
      await env.subject.evaluate(forecast: forecastWithStrongWind());
      await env.subject.evaluate(forecast: forecastWithStrongWind());

      final Map<String, int> notified = await ChangeAlertDedupeStore(
        env.kv,
      ).read(now: kNow);
      expect(notified, hasLength(1));
    });

    test('过了 24 小时，同样的突变可以再提醒一次', () async {
      final _Env env = _Env();
      await env.subject.evaluate(forecast: forecastWithStrongWind());
      expect(env.notifier.changeSchedules, hasLength(1));

      // 用超过去重 TTL 的时刻重新判定（模拟第二天：数据也是新一天的）。
      final int tomorrow = kNow + ChangeAlertDedupeStore.ttlSeconds + 60;
      await env.subject.evaluate(
        forecast: forecastWithStrongWind(base: tomorrow),
        now: tomorrow,
      );
      expect(env.notifier.changeSchedules, hasLength(2));
    });

    test('排程失败不记去重：下次刷新还能重试', () async {
      final _Env env = _Env(throwOnScheduleChange: true);
      await env.subject.evaluate(forecast: forecastWithStrongWind());
      expect(env.state.lastError, ChangeAlertError.schedulingFailed);
      expect(await env.kv.getString(ChangeAlertDedupeStore.key), isNull);

      // 修好后重试能排上。
      env.notifier.throwOnScheduleChange = false;
      await env.subject.evaluate(forecast: forecastWithStrongWind());
      expect(env.state.lastError, isNull);
      expect(env.state.scheduledCount, greaterThan(0));
    });
  });

  group('设置联动', () {
    test('总开关关闭 → 清掉已排的突变提醒，且不再判定', () async {
      final _Env env = _Env(
        settings: const AppSettings(changeAlertsEnabled: false),
      );
      await env.subject.evaluate(forecast: forecastWithStrongWind());

      expect(env.notifier.cancelChangeCalls, 1);
      expect(env.notifier.changeSchedules, isEmpty);
      expect(env.state.isDisabled, isTrue);
      expect(env.state.scheduledCount, 0);
    });

    test('总开关关闭 → 去重记录也清空（重开后能立刻提醒）', () async {
      final String saved =
          '{"strongWind@${kNow ~/ kDedupeBucketSeconds}": $kNow}';
      final _Env off = _Env(
        settings: const AppSettings(changeAlertsEnabled: false),
        initialKv: <String, String>{ChangeAlertDedupeStore.key: saved},
      );
      expect(await off.kv.getString(ChangeAlertDedupeStore.key), isNotNull);

      await off.subject.evaluate(forecast: forecastWithStrongWind());
      expect(await off.kv.getString(ChangeAlertDedupeStore.key), isNull);
    });

    test('分类型关闭：关掉大风 → 大风不再排（别的类型不受影响）', () async {
      final _Env onlyWindOff = _Env(
        settings: const AppSettings(
          disabledChangeKinds: <WeatherChangeKind>{
            WeatherChangeKind.strongWind,
          },
        ),
      );
      await onlyWindOff.subject.evaluate(forecast: forecastWithStrongWind());
      expect(onlyWindOff.notifier.changeSchedules, isEmpty);
      expect(onlyWindOff.state.changes, isEmpty);
    });

    test('敏感度：conservative 下同样的风不判，sensitive 下判', () async {
      // 45 km/h：标准阈值 50 不触发；conservative=62.5 更不触发；sensitive=37.5 触发。
      final ForecastData wind45 = _forecast(
        hourly: <HourPoint>[_hour(offsetSec: 3600, gustKmh: 45)],
      );

      final _Env standard = _Env();
      await standard.subject.evaluate(forecast: wind45);
      expect(standard.state.changes, isEmpty);

      final _Env sensitive = _Env(
        settings: const AppSettings(
          alertSensitivity: AlertSensitivity.sensitive,
        ),
      );
      await sensitive.subject.evaluate(forecast: wind45);
      expect(sensitive.state.changes, isNotEmpty);
      expect(sensitive.notifier.changeSchedules, isNotEmpty);

      final _Env conservative = _Env(
        settings: const AppSettings(
          alertSensitivity: AlertSensitivity.conservative,
        ),
      );
      await conservative.subject.evaluate(forecast: wind45);
      expect(conservative.state.changes, isEmpty);
    });
  });

  group('状态与生命周期', () {
    test('初始状态：从未判定过', () {
      final _Env env = _Env();
      expect(env.state.lastEvaluatedAt, isNull);
      expect(env.state.scheduledCount, 0);
      expect(env.state.changes, isEmpty);
      expect(env.state.lastError, isNull);
    });

    test('cancelAll 会调 data 层取消并清去重', () async {
      final _Env env = _Env();
      await env.subject.evaluate(forecast: forecastWithStrongWind());
      await env.subject.cancelAll();

      expect(env.notifier.cancelChangeCalls, 1);
      expect(await env.kv.getString(ChangeAlertDedupeStore.key), isNull);
    });

    test('showImmediate 直接弹一条', () async {
      final _Env env = _Env();
      final WeatherChange change = WeatherChange(
        kind: WeatherChangeKind.officialAlert,
        severity: WeatherChangeSeverity.urgent,
        atEpoch: kNow,
        titleKey: 'changeAlertTitle',
        bodyKey: 'changeAlertBody',
        valueText: '暴雨橙色预警',
      );
      expect(await env.subject.showImmediate(change), isTrue);
      expect(env.notifier.immediate.single, change);
    });

    test('AQI 转差也走同一条链路', () async {
      final _Env env = _Env();
      final AirQuality aqi = AirQuality(time: kNow, cnAqi: 80);
      // 4 小时后转差：提前量 1 小时，提醒时刻在未来，才排得上。
      final List<AqiHourPoint> trend = <AqiHourPoint>[
        AqiHourPoint(time: kNow + 4 * 3600, cnAqi: 180),
      ];
      await env.subject.evaluate(aqi: aqi, aqiTrend: trend);

      expect(
        env.state.changes.map((WeatherChange c) => c.kind),
        contains(WeatherChangeKind.airQualityWorse),
      );
      expect(env.notifier.lastChangeSchedule!.scheduledIds, isNotEmpty);
    });
  });
}
