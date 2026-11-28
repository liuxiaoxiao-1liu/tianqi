// S-3 突变提醒的状态编排测试（ProviderContainer + FakeNotifier + 内存 KV）。
//
// 重点覆盖审计报告里点名的生命周期问题：
// - 类型被关掉 → 该类型**已排的 id 被取消**
// - 预报改口（要下雨 → 不下雨）→ 旧闹钟被撤
// - 同一场雨 atEpoch 漂移 → 只排一条、id 不变
// - 两个城市同类突变 → 两个不同 id，都排上
// - 一条排程失败 → 其余仍照常排、账本如实记录
// - 权限被拒 → lastError == permissionDenied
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
import 'package:tianqi/domain/notifications/change_alert_schedule.dart';
import 'package:tianqi/domain/policy/s02_weather_change.dart';
import 'package:tianqi/state/change_alert_notifier.dart';
import 'package:tianqi/state/city_notifier.dart';
import 'package:tianqi/state/providers.dart';
import 'package:tianqi/state/settings_notifier.dart';

import '../fixtures/fake_notifier.dart';

/// 基准时刻：2026-11-25T00:00+08:00 = 2026-11-24T16:00Z。
const int kNow = 1795536000;

const Location kCityA = Location(
  id: 'cityA',
  name: '杭州',
  lat: 30.294,
  lon: 120.164,
  tz: 'Asia/Shanghai',
  admin1: '浙江',
);

const Location kCityB = Location(
  id: 'cityB',
  name: '厦门',
  lat: 24.479,
  lon: 118.089,
  tz: 'Asia/Shanghai',
  admin1: '福建',
);

class _FixedClock implements Clock {
  _FixedClock(this._now);
  final int _now;
  @override
  int now() => _now;
}

class _FixedSettings extends SettingsNotifier {
  _FixedSettings(this._settings);
  final AppSettings _settings;
  @override
  AppSettings build() => _settings;
}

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
ForecastData forecastWithStrongWind({int base = kNow, int offset = 3600}) =>
    _forecast(
      hourly: <HourPoint>[_hour(offsetSec: offset, gustKmh: 60, base: base)],
    );

/// 起雾（能见度骤降 → urgent）。
ForecastData forecastWithFog({int offset = 3600}) => _forecast(
  hourly: <HourPoint>[_hour(offsetSec: offset, visibilityM: 400)],
);

/// 风平浪静：无任何突变。
ForecastData forecastCalm() => _forecast(
  hourly: <HourPoint>[_hour(offsetSec: 3600, tempC: 20, gustKmh: 8)],
);

/// 未来 1 小时降温 8℃ → info 级（会被策略层丢弃）。
ForecastData forecastWithMildTempDrop() => _forecast(
  hourly: <HourPoint>[_hour(offsetSec: 3600, tempC: 13)],
);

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

/// 从 now 起 30 分钟后开始下雨（提前量 10 分钟 → 提醒时刻在未来）。
List<MinutelyPoint> rainStartingMinutely({int now = kNow}) =>
    List<MinutelyPoint>.generate(
      8,
      (int i) => MinutelyPoint(
        time: now + i * 900,
        precipMm: i >= 2 ? 0.5 : 0,
        probPct: 0,
      ),
    );

class _Env {
  _Env({
    AppSettings settings = const AppSettings(),
    bool throwOnScheduleChange = false,
    bool hasPermissionValue = true,
    Set<int> failIds = const <int>{},
    Map<String, String>? initialKv,
    Location current = kCityA,
  }) {
    kv = MemoryKeyValueStore(initialKv);
    notifier = FakeNotifier(
      throwOnScheduleChange: throwOnScheduleChange,
      hasPermissionValue: hasPermissionValue,
      failIds: failIds,
    );
    container = ProviderContainer(
      overrides: [
        keyValueStoreProvider.overrideWithValue(kv),
        notificationServiceProvider.overrideWithValue(notifier),
        clockProvider.overrideWithValue(_FixedClock(kNow)),
        settingsProvider.overrideWith(() => _FixedSettings(settings)),
        cityListProvider.overrideWith(
          () => _FixedCity(
            CityListState(
              records: <LocationRecord>[
                LocationRecord(location: current, order: 0),
              ],
              currentId: current.id,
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

  /// 直接读账本（断言「系统里还剩什么」）。
  Future<ChangeAlertBook> book({int? now}) =>
      ChangeAlertBookStore(kv).read(now: now ?? kNow);
}

void main() {
  group('有突变 → 排了通知', () {
    test('大风突变 → 排进 2001–2990 段，state 记录条数', () async {
      final _Env env = _Env();
      await env.subject.evaluate(forecast: forecastWithStrongWind());

      expect(env.notifier.changeSchedules, hasLength(1));
      final FakeChangeSchedule s = env.notifier.lastChangeSchedule!;
      expect(s.scheduledIds, isNotEmpty);
      for (final int id in s.scheduledIds) {
        expect(id, inInclusiveRange(2001, 2990));
      }
      expect(env.state.scheduledCount, greaterThan(0));
      expect(env.state.lastEvaluatedAt, kNow);
      expect(env.state.lastError, isNull);
    });

    test('官方预警 → 立即弹，不定时排程', () async {
      final _Env env = _Env();
      await env.subject.evaluate(alerts: alertList());

      expect(env.notifier.immediate, hasLength(1));
      expect(env.notifier.immediate.single.kind, WeatherChangeKind.officialAlert);
      expect(env.notifier.lastChangeSchedule!.immediateIds, isNotEmpty);
      expect(env.notifier.lastChangeSchedule!.scheduledIds, isEmpty);
    });

    test('排完之后账本落盘（下次启动能对账）', () async {
      final _Env env = _Env();
      await env.subject.evaluate(forecast: forecastWithStrongWind());

      final ChangeAlertBook book = await env.book();
      expect(book.isEmpty, isFalse);
      expect(book.entries.keys.single, contains('strongWind|cityA'));
    });

    test('用当前城市时区排程', () async {
      final _Env env = _Env();
      await env.subject.evaluate(forecast: forecastWithStrongWind());
      expect(env.notifier.lastChangeSchedule!.tzName, 'Asia/Shanghai');
    });
  });

  group('P0-1 生命周期：该撤的必须撤', () {
    test('关掉「大风」类型 → 该类型已排的 id 被取消', () async {
      // 先开着排上大风。
      final _Env on = _Env();
      await on.subject.evaluate(forecast: forecastWithStrongWind());
      final int windId = on.notifier.lastChangeSchedule!.scheduledIds.single;
      expect((await on.book()).isEmpty, isFalse);

      // 换成「大风被关掉」的设置，带着上一步的账本重新判定。
      final _Env off = _Env(
        settings: const AppSettings(
          disabledChangeKinds: <WeatherChangeKind>{WeatherChangeKind.strongWind},
        ),
        initialKv: <String, String>{
          ChangeAlertBookStore.key: (await on.kv.getString(
            ChangeAlertBookStore.key,
          ))!,
        },
      );
      await off.subject.evaluate(forecast: forecastWithStrongWind());

      // 关键断言：撤销调用里带着那个 id。
      expect(off.notifier.cancelledChangeIds, contains(windId));
      // 撤完之后账本清空，也不会再排新的。
      expect((await off.book()).isEmpty, isTrue);
      expect(off.notifier.changeSchedules, isEmpty);
    });

    test('预报改口：要下雨 → 不下雨 → 旧闹钟被撤', () async {
      final _Env env = _Env();
      await env.subject.evaluate(minutely: rainStartingMinutely(now: kNow));
      final List<int> rainIds = env.notifier.lastChangeSchedule!.scheduledIds;
      expect(rainIds, isNotEmpty);
      final int rainId = rainIds.first;

      // 12 分钟后刷新：全程无雨。
      final int later = kNow + 12 * 60;
      final List<MinutelyPoint> dry = List<MinutelyPoint>.generate(
        8,
        (int i) => MinutelyPoint(time: later + i * 900, precipMm: 0, probPct: 0),
      );
      await env.subject.evaluate(minutely: dry, now: later);

      expect(env.notifier.cancelledChangeIds, contains(rainId));
      final ChangeAlertBook book = await env.book(now: later);
      expect(book.isEmpty, isTrue, reason: '账本不能留下已撤的幽灵条目');
    });

    test('事件过期（不再需要）→ 也被撤，不会到点照响', () async {
      final _Env env = _Env();
      await env.subject.evaluate(forecast: forecastWithStrongWind());
      final int id = env.notifier.lastChangeSchedule!.scheduledIds.single;

      // 大风吹过、数据变平。
      await env.subject.evaluate(forecast: forecastCalm(), now: kNow + 7200);
      expect(env.notifier.cancelledChangeIds, contains(id));
    });

    test('对账不误伤：数据没变时第二次 evaluate 不碰系统通道', () async {
      final _Env env = _Env();
      await env.subject.evaluate(forecast: forecastWithStrongWind());
      expect(env.notifier.changeSchedules, hasLength(1));

      await env.subject.evaluate(forecast: forecastWithStrongWind());
      // 第二次没有任何动作（既不排也不撤）。
      expect(env.notifier.changeSchedules, hasLength(1));
      expect(env.notifier.cancelledChangeIds, isEmpty);
    });

    test('总开关关闭 → cancelAllChangeAlerts 被调、账本清空', () async {
      final _Env env = _Env(
        settings: const AppSettings(changeAlertsEnabled: false),
      );
      await env.subject.evaluate(forecast: forecastWithStrongWind());

      expect(env.notifier.cancelAllChangeCalls, 1);
      expect(env.notifier.changeSchedules, isEmpty);
      expect(env.state.isDisabled, isTrue);
      expect((await env.book()).isEmpty, isTrue);
    });
  });

  group('P1-3 同一场雨只排一条（事件键去重）', () {
    test('atEpoch 从 14:00 漂到 14:15 → 只排一条、id 不变', () async {
      final _Env env = _Env();
      final int t0 = kNow;
      // 30 分钟后下雨。
      await env.subject.evaluate(minutely: rainStartingMinutely(now: t0));
      final int firstId = env.notifier.lastChangeSchedule!.scheduledIds.single;
      expect(env.notifier.changeSchedules, hasLength(1));

      // 15 分钟后刷新，雨推后到 45 分钟后（跨了一个时间桶）。
      final int t1 = t0 + 15 * 60;
      final List<MinutelyPoint> shifted = List<MinutelyPoint>.generate(
        8,
        (int i) => MinutelyPoint(
          time: t1 + i * 900,
          precipMm: i >= 4 ? 0.5 : 0,
          probPct: 0,
        ),
      );
      await env.subject.evaluate(minutely: shifted, now: t1);

      // 没排新的（防抖：只往后挪 <2h，保留更早的），也没撤。
      expect(env.notifier.changeSchedules, hasLength(1));
      expect(env.notifier.cancelledChangeIds, isEmpty);
      final ChangeAlertBook book = await env.book(now: t1);
      expect(book.entries, hasLength(1), reason: '同一场雨只能占一个账本条目');
      expect(book.entries.values.single.id, firstId);
    });

    test('雨提前（漂移 ≥900s）→ 用同一个 id 重排，不新增条目', () async {
      final _Env env = _Env();
      // 1 小时后下雨（wet 从第 4 个点开始）→ 提醒时刻 = now + 50min。
      final List<MinutelyPoint> farRain = List<MinutelyPoint>.generate(
        8,
        (int i) => MinutelyPoint(
          time: kNow + i * 900,
          precipMm: i >= 4 ? 0.5 : 0,
          probPct: 0,
        ),
      );
      await env.subject.evaluate(minutely: farRain);
      final int firstId = env.notifier.lastChangeSchedule!.scheduledIds.single;

      // 10 分钟后刷新：雨提前到 40 分钟后 → 提醒时刻前移 20min（1200s > 900s）。
      //
      // 注意：1.5.0 起提前量抬到 15 分钟（原来 10 分钟短于 inexact 闹钟的
      // 系统抖动，提醒可能落在事件之后）。因此这里的「雨」必须仍处在
      // 「发生时刻 − 15 分钟」之后，否则会被「不排过去时刻」的守卫跳过。
      final int later = kNow + 10 * 60;
      final List<MinutelyPoint> nearer = List<MinutelyPoint>.generate(
        8,
        (int i) => MinutelyPoint(
          time: later + i * 900,
          precipMm: i >= 2 ? 0.5 : 0,
          probPct: 0,
        ),
      );
      await env.subject.evaluate(minutely: nearer, now: later);

      expect(env.notifier.changeSchedules, hasLength(2));
      expect(env.notifier.lastChangeSchedule!.scheduledIds.single, firstId,
          reason: '同一事件必须复用同一个 id（覆盖而不是新增）');
      final ChangeAlertBook book = await env.book(now: later);
      expect(book.entries, hasLength(1));
      expect(book.entries.values.single.id, firstId);
    });

    test('去重记录不再按 15 分钟桶拆开（同一场雨不会双响）', () async {
      final _Env env = _Env();
      await env.subject.evaluate(minutely: rainStartingMinutely(now: kNow));
      final int firstId = env.notifier.lastChangeSchedule!.scheduledIds.single;

      // 15 分钟后同一个「要下雨」再判一次，落在另一个时间桶。
      final int t1 = kNow + 900;
      final List<MinutelyPoint> shifted = List<MinutelyPoint>.generate(
        8,
        (int i) => MinutelyPoint(
          time: t1 + i * 900,
          precipMm: i >= 2 ? 0.5 : 0,
          probPct: 0,
        ),
      );
      await env.subject.evaluate(minutely: shifted, now: t1);

      // 全部排程调用里，第一场的 id 只出现过一次，且没有第二个 id 出现。
      expect(env.notifier.allScheduledChangeIds, <int>[firstId]);
    });
  });

  group('P1-1 多城市：同类突变互不覆盖', () {
    test('两个城市同类突变 → 两个不同 id，都被排上', () async {
      final _Env a = _Env(current: kCityA);
      await a.subject.evaluate(forecast: forecastWithStrongWind());
      final int idA = a.notifier.lastChangeSchedule!.scheduledIds.single;

      final _Env b = _Env(current: kCityB);
      await b.subject.evaluate(forecast: forecastWithStrongWind());
      final int idB = b.notifier.lastChangeSchedule!.scheduledIds.single;

      expect(idA, isNot(idB));
      expect(idA, inInclusiveRange(2001, 2990));
      expect(idB, inInclusiveRange(2001, 2990));
    });

    test('城市维度体现在账本键上', () async {
      final _Env a = _Env(current: kCityA);
      await a.subject.evaluate(forecast: forecastWithStrongWind());
      expect(
        (await a.book()).entries.keys.single,
        contains('cityA'),
      );
    });
  });

  group('P1-5 批量容错：一条失败不影响其余', () {
    test('一条排程失败 → 其余仍排上，state 报 schedulingFailed', () async {
      // 先算一遍拿到 id（用一份不落盘的临时环境）。
      final _Env probe = _Env();
      await probe.subject.evaluate(forecast: forecastWithFog());
      final int fogId = probe.notifier.lastChangeSchedule!.scheduledIds.single;

      final _Env env = _Env(failIds: <int>{fogId});
      await env.subject.evaluate(
        forecast: _forecast(hourly: <HourPoint>[
          _hour(offsetSec: 3600, gustKmh: 60),
          _hour(offsetSec: 7200, visibilityM: 400),
        ]),
      );

      final List<int> attempted = env.notifier.lastChangeSchedule!.scheduledIds;
      expect(attempted, hasLength(2));

      // 失败的那条不写账本，成功的这条写了。
      final ChangeAlertBook book = await env.book();
      expect(book.entries, hasLength(1));
      expect(book.entries.values.single.id, isNot(fogId));
      expect(env.state.lastError, ChangeAlertError.schedulingFailed);
    });

    test('失败的条目下轮刷新会重试', () async {
      final _Env probe = _Env();
      await probe.subject.evaluate(forecast: forecastWithFog());
      final int fogId = probe.notifier.lastChangeSchedule!.scheduledIds.single;

      final _Env env = _Env(failIds: <int>{fogId});
      await env.subject.evaluate(forecast: forecastWithFog());
      expect((await env.book()).isEmpty, isTrue);

      // 平台恢复正常。
      env.notifier.failIds = <int>{};
      await env.subject.evaluate(forecast: forecastWithFog());
      expect((await env.book()).isEmpty, isFalse);
      expect(env.state.lastError, isNull);
    });
  });

  group('P0-2 权限', () {
    test('系统未授权 → lastError == permissionDenied，且一笔都不排', () async {
      final _Env env = _Env(hasPermissionValue: false);
      await env.subject.evaluate(forecast: forecastWithStrongWind());

      expect(env.state.lastError, ChangeAlertError.permissionDenied);
      expect(env.state.hasPermission, isFalse);
      expect(env.notifier.changeSchedules, isEmpty);
      expect(env.state.scheduledCount, 0);
    });

    test('requestPermissionForChangeAlerts：被拒返回 false 并置错误', () async {
      final _Env env = _Env();
      env.notifier.permissionGranted = false;

      expect(await env.subject.requestPermissionForChangeAlerts(), isFalse);
      expect(env.state.lastError, ChangeAlertError.permissionDenied);
      expect(env.state.hasPermission, isFalse);
    });

    test('授权成功 → 清掉 permissionDenied 错误', () async {
      final _Env env = _Env(hasPermissionValue: false);
      await env.subject.evaluate(forecast: forecastWithStrongWind());
      expect(env.state.lastError, ChangeAlertError.permissionDenied);

      env.notifier.permissionGranted = true;
      expect(await env.subject.requestPermissionForChangeAlerts(), isTrue);
      expect(env.state.hasPermission, isTrue);
    });
  });

  group('无突变 / 紧急度低 → 不排', () {
    test('风平浪静 → 根本不排程', () async {
      final _Env env = _Env();
      await env.subject.evaluate(forecast: forecastCalm());

      expect(env.notifier.changeSchedules, isEmpty);
      expect(env.state.scheduledCount, 0);
      expect(env.state.changes, isEmpty);
    });

    test('只判出 info 级（小幅降温）→ 不打扰', () async {
      final _Env env = _Env();
      await env.subject.evaluate(forecast: forecastWithMildTempDrop());

      expect(env.notifier.changeSchedules, isEmpty);
      expect(env.state.scheduledCount, 0);
      expect(env.state.changes, isEmpty, reason: 'info 级连 state 都不进');
    });

    test('大雨但已来不及（提前量已过）→ 判定有结果但通知不排', () async {
      final _Env env = _Env();
      final List<MinutelyPoint> minutely = List<MinutelyPoint>.generate(
        8,
        (int i) => MinutelyPoint(
          time: kNow + i * 900,
          precipMm: i >= 1 ? 0.5 : 0,
          probPct: 0,
        ),
      );
      // 把「现在」推到 10 分钟后：降雨已开始，提前量彻底过期。
      await env.subject.evaluate(minutely: minutely, now: kNow + 600);

      expect(env.state.changes, isNotEmpty);
      final FakeChangeSchedule? s = env.notifier.lastChangeSchedule;
      expect(s?.scheduledIds ?? const <int>[], isEmpty);
      expect(env.state.scheduledCount, 0);
      expect((await env.book()).isEmpty, isTrue);
    });
  });

  group('重复调用 / 幂等', () {
    test('同一份数据连跑三次 → 只真正排一次', () async {
      final _Env env = _Env();
      for (var i = 0; i < 3; i++) {
        await env.subject.evaluate(forecast: forecastWithStrongWind());
      }
      expect(env.notifier.changeSchedules, hasLength(1));
      expect(env.notifier.changeSchedules.single.scheduledIds, isNotEmpty);
    });

    test('并发 evaluate 被串行化，不会互相覆盖账本', () async {
      final _Env env = _Env();
      // 同时发起两次（模拟刷新 + 设置变化撞在一起）。
      await Future.wait<void>(<Future<void>>[
        env.subject.evaluate(forecast: forecastWithStrongWind()),
        env.subject.evaluate(forecast: forecastWithStrongWind()),
      ]);
      final ChangeAlertBook book = await env.book();
      expect(book.entries, hasLength(1));
      expect(env.notifier.changeSchedules, hasLength(1));
    });

    test('官方预警（强 dedupeKey）只提醒一次', () async {
      final _Env env = _Env();
      await env.subject.evaluate(alerts: alertList());
      await env.subject.evaluate(alerts: alertList());
      expect(env.notifier.immediate, hasLength(1));
    });
  });

  group('异常不外溢（evaluate 永不抛）', () {
    test('init 抛错 → evaluate 不抛，state 记 schedulingFailed', () async {
      final _Env env = _Env();
      env.notifier.throwOnInit = true;

      await env.subject.evaluate(forecast: forecastWithStrongWind());

      expect(env.state.lastError, ChangeAlertError.schedulingFailed);
      expect(env.state.lastEvaluatedAt, kNow);
    });

    test('整批排程抛错 → evaluate 不抛，账本为空（下轮重试）', () async {
      final _Env env = _Env(throwOnScheduleChange: true);
      await env.subject.evaluate(forecast: forecastWithStrongWind());

      expect(env.state.lastError, ChangeAlertError.schedulingFailed);
      expect((await env.book()).isEmpty, isTrue);
    });

    test('抛错之后下一轮仍能正常排（链没断）', () async {
      final _Env env = _Env(throwOnScheduleChange: true);
      await env.subject.evaluate(forecast: forecastWithStrongWind());
      expect(env.state.lastError, ChangeAlertError.schedulingFailed);

      env.notifier.throwOnScheduleChange = false;
      await env.subject.evaluate(forecast: forecastWithStrongWind());
      expect(env.state.lastError, isNull);
      expect((await env.book()).isEmpty, isFalse);
    });
  });

  group('设置联动', () {
    test('敏感度：conservative 不判、sensitive 判（45 km/h 风）', () async {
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
      expect(env.state.hasPermission, isTrue);
    });

    test('cancelAll 会调 data 层清空并清账本', () async {
      final _Env env = _Env();
      await env.subject.evaluate(forecast: forecastWithStrongWind());
      await env.subject.cancelAll();

      expect(env.notifier.cancelAllChangeCalls, 1);
      expect((await env.book()).isEmpty, isTrue);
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
        cityId: 'cityA',
      );
      expect(await env.subject.showImmediate(change), isTrue);
      expect(env.notifier.immediate.single, change);
    });

    test('AQI 转差也走同一条链路', () async {
      final _Env env = _Env();
      final AirQuality aqi = AirQuality(time: kNow, cnAqi: 80);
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
