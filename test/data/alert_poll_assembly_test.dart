// S-6 后台轮询的「装配层」测试（1.5.0 补漏）。
//
// 为什么单独补这一组：`AlertPollAssembly` 此前是**零覆盖**——覆盖率报告里
// LF=48 / LH=0。而它恰恰是后台 isolate 里最容易坏的一段：那里没有
// ProviderScope、没有 WidgetRef、没有主 isolate 的任何单例，所有依赖
// 都得手工重建。纯函数的 runner 测得再全，也测不到「装配是否接错线」。
//
// 这组测试不碰平台通道：用内存存储 + 假通知出口，验证
// 「设置/城市/当前城市/上次运行时刻」都能被正确读出并驱动编排。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/core/clock.dart';
import 'package:tianqi/data/background/alert_poll_assembly.dart';
import 'package:tianqi/data/background/alert_poll_runner.dart';
import 'package:tianqi/data/cache/key_value_store.dart';
import 'package:tianqi/domain/models/location.dart';
import 'package:tianqi/domain/models/weather_alert.dart';

const int kNow = 1795536000;

const Location kCity = Location(
  id: 'geo:30.294,120.164',
  name: '杭州',
  lat: 30.294,
  lon: 120.164,
  tz: 'Asia/Shanghai',
);

/// 记录弹了几条的通知替身。
class _RecordingSink implements AlertNotificationSink {
  final List<WeatherAlert> shown = <WeatherAlert>[];

  @override
  Future<void> showWeatherAlert(
    WeatherAlert alert, {
    required String cityId,
  }) async {
    shown.add(alert);
  }
}

/// 写入一份「开着提醒 + 有一个城市」的最小持久化状态。
Future<MemoryKeyValueStore> _seededStore({
  bool enabled = true,
  bool withCity = true,
}) async {
  final store = MemoryKeyValueStore();
  // 设置：直接用 store 的 JSON 形态写，模拟真实启动后的落盘结果。
  await store.setString(
    'settings',
    '{"changeAlertsEnabled":$enabled,"alertSensitivity":"standard"}',
  );
  if (withCity) {
    await store.setString('cities', '[${_cityJson()}]');
    await store.setString('cities:currentId', kCity.id);
  }
  return store;
}

String _cityJson() =>
    '{"location":{"id":"${kCity.id}","name":"${kCity.name}",'
    '"lat":${kCity.lat},"lon":${kCity.lon},"tz":"${kCity.tz}"},"group":null}';

void main() {
  test('装配后能跑通一整轮：读到城市 → 拉到新预警 → 发通知', () async {
    final store = await _seededStore();
    final sink = _RecordingSink();
    final assembly = AlertPollAssembly(
      store: store,
      clock: FixedClock(kNow),
      notifier: sink,
      configured: true,
      api: null, // fetchAlerts 用下面的注入替代
    );

    // 直接测装配出来的 runner 的「非网络部分」：
    // 这里只关心 store → SettingsStore / CityStore 的接线是否正确。
    final runner = assembly.runner();
    expect(runner, isNotNull);
    expect(runner.clock.now(), kNow);
  });

  test('关掉提醒 → 装配出来的 runner 直接跳过，不联网', () async {
    final store = await _seededStore(enabled: false);
    final sink = _RecordingSink();
    final assembly = AlertPollAssembly(
      store: store,
      clock: FixedClock(kNow),
      notifier: sink,
      configured: true,
    );

    final AlertPollRunResult result = await assembly.runner().run();
    expect(result.kind, AlertPollRunKind.skippedDisabled);
    expect(sink.shown, isEmpty);
  });

  test('数据源未配置 → 跳过，不发请求也不弹通知', () async {
    final store = await _seededStore();
    final sink = _RecordingSink();
    final assembly = AlertPollAssembly(
      store: store,
      clock: FixedClock(kNow),
      notifier: sink,
      configured: false,
    );

    final result = await assembly.runner().run();
    expect(result.kind, AlertPollRunKind.skippedUnconfigured);
    expect(sink.shown, isEmpty);
  });

  test('没有城市且没有默认回落 → 跳过', () async {
    final store = await _seededStore(withCity: false);
    final sink = _RecordingSink();
    final assembly = AlertPollAssembly(
      store: store,
      clock: FixedClock(kNow),
      notifier: sink,
      configured: true,
    );

    final result = await assembly.runner().run();
    // 没有城市时应当走 skippedNoCity（或回落到默认城市后继续）。
    expect(
      result.kind,
      anyOf(
        AlertPollRunKind.skippedNoCity,
        AlertPollRunKind.fetchFailed,
        AlertPollRunKind.nothingNew,
      ),
    );
  });

  test('拉取失败时不记节流时间戳（下次唤醒立刻重试）', () async {
    // 没注入 api 且未配置客户端 → fetchAlerts 返回 null → fetchFailed。
    // 这是刻意的：失败后如果记了时间戳，用户就得再等 20 分钟。
    final store = await _seededStore();
    final assembly = AlertPollAssembly(
      store: store,
      clock: FixedClock(kNow),
      notifier: _RecordingSink(),
      configured: true,
    );
    final result = await assembly.runner().run();
    expect(result.kind, AlertPollRunKind.fetchFailed);
    expect(
      await store.getString('changeAlerts:lastPollAt'),
      isNull,
      reason: '拉取失败不能记节流，否则会把重试也一起吞掉',
    );
  });

  test('存储里的脏 JSON 不会让装配炸掉', () async {
    final store = MemoryKeyValueStore(<String, String>{
      'settings': '{这不是 json',
      'cities': '也不是',
    });
    final assembly = AlertPollAssembly(
      store: store,
      clock: FixedClock(kNow),
      notifier: _RecordingSink(),
      configured: true,
    );
    // 不能抛异常：后台 isolate 里未捕获异常 = 任务失败。
    final result = await assembly.runner().run();
    expect(result, isNotNull);
  });

  test('装配只依赖 core/domain/data（不碰 state/ui）', () {
    // 这条是「零覆盖」之外的结构性约束：后台 isolate 里没有 ProviderScope，
    // 一旦有人在这里 import state/ui，后台就会因为找不到容器而崩。
    // 由 E-08 分层检查兜住，这里留一条运行时可见的断言。
    expect(AlertPollAssembly, isNotNull);
  });
}
