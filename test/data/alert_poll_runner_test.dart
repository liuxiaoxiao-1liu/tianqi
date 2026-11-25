// S-6 后台轮询编排器（AlertPollRunner）的测试。
//
// 平台调用被隔离在 AlertNotificationSink 接口后面，这里用内存替身，
// 覆盖「离线/401/超时/存储炸了都不许崩」这条后台铁律。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/core/clock.dart';
import 'package:tianqi/data/background/alert_poll_runner.dart';
import 'package:tianqi/data/background/alert_poll_seen_store.dart';
import 'package:tianqi/data/cache/key_value_store.dart';
import 'package:tianqi/data/notifications/change_alert_store.dart';
import 'package:tianqi/domain/models/location.dart';
import 'package:tianqi/domain/models/settings.dart';
import 'package:tianqi/domain/models/weather_alert.dart';
import 'package:tianqi/domain/policy/s02_weather_change.dart';

const int kNow = 1795536000;

const Location kCity = Location(
  id: 'geo:30.294,120.164',
  name: '杭州',
  lat: 30.294,
  lon: 120.164,
  tz: 'Asia/Shanghai',
);

WeatherAlert _alert({
  required String id,
  AlertSeverity severity = AlertSeverity.orange,
  String title = '暴雨橙色预警',
  int? endAt,
}) => WeatherAlert(
  id: id,
  title: title,
  severity: severity,
  startAt: kNow - 60,
  endAt: endAt ?? kNow + 6 * 3600,
  issuedAt: kNow - 60,
);

/// 记录调用的通知替身；可以指定某几条投递失败。
class _FakeNotifier implements AlertNotificationSink {
  _FakeNotifier({this.failIds = const <String>{}});

  final Set<String> failIds;
  final List<WeatherAlert> shown = <WeatherAlert>[];
  final List<String> cityIds = <String>[];

  @override
  Future<void> showWeatherAlert(WeatherAlert alert, {required String cityId}) async {
    if (failIds.contains(alert.id)) throw StateError('channel failed');
    shown.add(alert);
    cityIds.add(cityId);
  }

  List<String> get shownIds =>
      shown.map((WeatherAlert a) => a.id).toList();
}

class _Harness {
  _Harness({
    this.settings = const AppSettings(),
    List<Location>? cities,
    this.currentId = 'geo:30.294,120.164',
    this.alerts,
    this.fetchThrows = false,
    Set<String> failIds = const <String>{},
    this.configured = true,
    this.lastRunAt,
  }) : store = MemoryKeyValueStore(),
       clock = FixedClock(kNow),
       notifier = _FakeNotifier(failIds: failIds),
       cities = cities ?? const <Location>[kCity];

  final MemoryKeyValueStore store;
  final FixedClock clock;
  final _FakeNotifier notifier;
  final List<WeatherAlert>? alerts;
  final bool fetchThrows;
  final bool configured;

  final AppSettings settings;
  final List<Location> cities;
  final String? currentId;

  /// 节流时间（读=当前值，写=后台任务真的落盘了）。
  int? lastRunAt;

  /// 记录每次 fetch 的城市 id。
  final List<String> fetchedCityIds = <String>[];

  late final AlertPollRunner runner = AlertPollRunner(
    clock: clock,
    seenStore: AlertPollSeenStore(store),
    dedupeStore: ChangeAlertDedupeStore(store),
    notifier: notifier,
    configured: configured,
    readSettings: () async => settings,
    readCities: () async => cities,
    readCurrentCityId: () async => currentId,
    fetchAlerts: (Location city) async {
      fetchedCityIds.add(city.id);
      if (fetchThrows) throw StateError('offline');
      return alerts;
    },
    readLastRunAt: () async => lastRunAt,
    writeLastRunAt: (int epoch) async => lastRunAt = epoch,
  );

  AlertPollSeenStore get seenStore => AlertPollSeenStore(store);

  Future<Map<String, int>> readSeen() => seenStore.read(now: clock.now());

  Future<Map<String, int>> readDedupe() =>
      ChangeAlertDedupeStore(store).read(now: clock.now());
}

void main() {
  group('正常路径', () {
    test('有新预警 → 弹通知 + 记 seenIds + 记节流时间', () async {
      final _Harness h = _Harness(
        alerts: <WeatherAlert>[_alert(id: 'A1')],
      );
      final AlertPollRunResult result = await h.runner.run();

      expect(result.kind, AlertPollRunKind.notified);
      expect(result.notifiedCount, 1);
      expect(result.cityId, kCity.id);
      expect(h.notifier.shownIds, <String>['A1']);
      expect((await h.readSeen()).containsKey('A1'), isTrue);
      expect(h.lastRunAt, kNow);
    });

    test('同步写入前台去重账本（打开应用不会再弹一遍）', () async {
      final _Harness h = _Harness(
        alerts: <WeatherAlert>[_alert(id: 'A1')],
      );
      await h.runner.run();
      final Map<String, int> dedupe = await h.readDedupe();
      expect(dedupe.containsKey('alert:A1'), isTrue);
    });

    test('没有预警 → nothingNew，不弹也不报错', () async {
      final _Harness h = _Harness(alerts: const <WeatherAlert>[]);
      final AlertPollRunResult result = await h.runner.run();
      expect(result.kind, AlertPollRunKind.nothingNew);
      expect(result.notifiedCount, 0);
      expect(h.notifier.shown, isEmpty);
    });

    test('第二次跑同一条预警 → 不再弹（跨进程也记得）', () async {
      final _Harness h = _Harness(
        alerts: <WeatherAlert>[_alert(id: 'A1')],
      );
      await h.runner.run();
      h.clock.advance(90 * 60);
      final AlertPollRunResult second = await h.runner.run();
      expect(second.kind, AlertPollRunKind.nothingNew);
      expect(h.notifier.shown.length, 1);
    });

    test('多城市：用当前选中城市的坐标拉数据', () async {
      const Location other = Location(
        id: 'geo:39.9,116.4',
        name: '北京',
        lat: 39.9,
        lon: 116.4,
        tz: 'Asia/Shanghai',
      );
      final _Harness h = _Harness(
        cities: const <Location>[kCity, other],
        currentId: other.id,
        alerts: const <WeatherAlert>[],
      );
      await h.runner.run();
      expect(h.fetchedCityIds, <String>[other.id]);
    });
  });

  group('开关：任一关闭都不联网', () {
    test('总开关关闭 → skippedDisabled，一次请求都不发', () async {
      final _Harness h = _Harness(
        settings: const AppSettings(changeAlertsEnabled: false),
        alerts: <WeatherAlert>[_alert(id: 'A1')],
      );
      final AlertPollRunResult result = await h.runner.run();
      expect(result.kind, AlertPollRunKind.skippedDisabled);
      expect(h.fetchedCityIds, isEmpty);
      expect(h.notifier.shown, isEmpty);
    });

    test('「灾害预警」分类关闭 → skippedDisabled', () async {
      final _Harness h = _Harness(
        settings: const AppSettings(
          disabledChangeKinds: <WeatherChangeKind>{
            WeatherChangeKind.officialAlert,
          },
        ),
        alerts: <WeatherAlert>[_alert(id: 'A1')],
      );
      final AlertPollRunResult result = await h.runner.run();
      expect(result.kind, AlertPollRunKind.skippedDisabled);
      expect(h.fetchedCityIds, isEmpty);
    });
  });

  group('静默容错：离线 / 抛异常 / 未配置 / 没城市', () {
    test('拉取抛异常 → fetchFailed，不弹不崩', () async {
      final _Harness h = _Harness(fetchThrows: true);
      final AlertPollRunResult result = await h.runner.run();
      expect(result.kind, AlertPollRunKind.fetchFailed);
      expect(h.notifier.shown, isEmpty);
    });

    test('拉取失败**不写**节流时间（下次唤醒立刻重试）', () async {
      final _Harness h = _Harness(fetchThrows: true);
      await h.runner.run();
      expect(h.lastRunAt, isNull);
    });

    test('数据源未配置 → skippedUnconfigured，不发请求', () async {
      final _Harness h = _Harness(configured: false);
      final AlertPollRunResult result = await h.runner.run();
      expect(result.kind, AlertPollRunKind.skippedUnconfigured);
      expect(h.fetchedCityIds, isEmpty);
    });

    test('没有任何城市 → skippedNoCity，不发请求', () async {
      final _Harness h = _Harness(
        cities: const <Location>[],
        currentId: null,
      );
      final AlertPollRunResult result = await h.runner.run();
      expect(result.kind, AlertPollRunKind.skippedNoCity);
      expect(h.fetchedCityIds, isEmpty);
    });

    test('单条通知投递失败不影响其余，且失败的那条不记账（下轮重试）', () async {
      final _Harness h = _Harness(
        alerts: <WeatherAlert>[
          _alert(id: 'A1', severity: AlertSeverity.red),
          _alert(id: 'A2', severity: AlertSeverity.orange),
          _alert(id: 'A3', severity: AlertSeverity.yellow),
        ],
        failIds: <String>{'A2'},
      );
      final AlertPollRunResult result = await h.runner.run();

      expect(result.notifiedCount, 2);
      expect(result.failedCount, 1);
      expect(h.notifier.shownIds, <String>['A1', 'A3']);
      final Map<String, int> seen = await h.readSeen();
      expect(seen.containsKey('A1'), isTrue);
      expect(seen.containsKey('A3'), isTrue);
      // 失败的 A2 不能被记成已提醒，否则永远不再尝试。
      expect(seen.containsKey('A2'), isFalse);
    });

    test('全部投递失败 → 不崩，结果如实反映', () async {
      final _Harness h = _Harness(
        alerts: <WeatherAlert>[_alert(id: 'A1')],
        failIds: <String>{'A1'},
      );
      final AlertPollRunResult result = await h.runner.run();
      expect(result.notifiedCount, 0);
      expect(result.failedCount, 1);
    });

    test('存储读失败 → 拿空表继续跑（最坏重复提醒一次）', () async {
      final _BrokenHarness h = _BrokenHarness();
      final AlertPollRunResult result = await h.runner.run();
      expect(result.kind, AlertPollRunKind.notified);
      expect(h.notifier.shownIds, <String>['A1']);
    });

    test('读设置抛异常 → 退回默认设置（默认是开的，照常跑）', () async {
      final _ThrowingSettingsHarness h = _ThrowingSettingsHarness();
      final AlertPollRunResult result = await h.runner.run();
      expect(result.cityId, kCity.id);
      expect(h.notifier.shown.length, 1);
    });
  });

  group('节流：补跑不重复请求', () {
    test('20 分钟内跑过 → skippedThrottled，不发请求', () async {
      final _Harness h = _Harness(
        lastRunAt: kNow - 60,
        alerts: <WeatherAlert>[_alert(id: 'A1')],
      );
      final AlertPollRunResult result = await h.runner.run();
      expect(result.kind, AlertPollRunKind.skippedThrottled);
      expect(h.fetchedCityIds, isEmpty);
    });

    test('超过 20 分钟 → 正常跑', () async {
      final _Harness h = _Harness(
        lastRunAt: kNow - 30 * 60,
        alerts: <WeatherAlert>[_alert(id: 'A1')],
      );
      final AlertPollRunResult result = await h.runner.run();
      expect(result.kind, AlertPollRunKind.notified);
    });
  });

  group('去重与前台协调', () {
    test('前台已提醒过的预警 → 后台只记账不弹', () async {
      final _Harness h = _Harness(
        alerts: <WeatherAlert>[_alert(id: 'A1')],
      );
      await ChangeAlertDedupeStore(h.store).mark(
        <String>['alert:A1'],
        now: kNow,
      );
      final AlertPollRunResult result = await h.runner.run();
      expect(result.notifiedCount, 0);
      expect(h.notifier.shown, isEmpty);
      // 仍要记账，避免下一轮又被当成新的。
      expect((await h.readSeen()).containsKey('A1'), isTrue);
    });

    test('蓝色预警：不弹，但记账（不会每小时评估一次）', () async {
      final _Harness h = _Harness(
        alerts: <WeatherAlert>[
          _alert(id: 'B1', severity: AlertSeverity.blue),
        ],
      );
      final AlertPollRunResult result = await h.runner.run();
      expect(result.notifiedCount, 0);
      expect((await h.readSeen()).containsKey('B1'), isTrue);
    });
  });
}

/// 存储读永远抛异常：验证「读不出来也要继续跑」。
class _BrokenHarness {
  _BrokenHarness() {
    _runner = AlertPollRunner(
      clock: FixedClock(kNow),
      seenStore: AlertPollSeenStore(_ThrowingStore()),
      dedupeStore: ChangeAlertDedupeStore(_ThrowingStore()),
      notifier: notifier,
      configured: true,
      readSettings: () async => const AppSettings(),
      readCities: () async => const <Location>[kCity],
      readCurrentCityId: () async => kCity.id,
      fetchAlerts: (Location city) async => <WeatherAlert>[_alert(id: 'A1')],
      readLastRunAt: () async => null,
      writeLastRunAt: (int epoch) async {},
    );
  }

  final _FakeNotifier notifier = _FakeNotifier();
  late final AlertPollRunner _runner;

  AlertPollRunner get runner => _runner;
}

/// 读设置就炸：验证「读设置失败退回默认值」。
class _ThrowingSettingsHarness {
  _ThrowingSettingsHarness() {
    final MemoryKeyValueStore store = MemoryKeyValueStore();
    _runner = AlertPollRunner(
      clock: FixedClock(kNow),
      seenStore: AlertPollSeenStore(store),
      dedupeStore: ChangeAlertDedupeStore(store),
      notifier: notifier,
      configured: true,
      readSettings: () async => throw StateError('prefs broken'),
      readCities: () async => const <Location>[kCity],
      readCurrentCityId: () async => kCity.id,
      fetchAlerts: (Location city) async => <WeatherAlert>[_alert(id: 'A1')],
      readLastRunAt: () async => null,
      writeLastRunAt: (int epoch) async {},
    );
  }

  final _FakeNotifier notifier = _FakeNotifier();
  late final AlertPollRunner _runner;

  AlertPollRunner get runner => _runner;
}

/// 所有方法都抛异常的键值存储。
class _ThrowingStore implements KeyValueStore {
  @override
  Future<String?> getString(String key) async => throw StateError('read failed');

  @override
  Future<void> setString(String key, String value) async =>
      throw StateError('write failed');

  @override
  Future<void> remove(String key) async => throw StateError('remove failed');

  @override
  Future<Set<String>> keys() async => throw StateError('keys failed');
}
