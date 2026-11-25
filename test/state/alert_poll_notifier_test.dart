// S-6 状态层：设置变化 → 注册/取消后台周期任务。
//
// 平台通道用替身（继承 AlertPollScheduler 只覆写两个动作），
// 这里验证的是「什么时候该注册、什么时候该取消、失败也不许抛」。
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tianqi/data/background/alert_poll_scheduler.dart';
import 'package:tianqi/data/cache/key_value_store.dart';
import 'package:tianqi/domain/models/settings.dart';
import 'package:tianqi/domain/notifications/alert_poll.dart';
import 'package:tianqi/domain/policy/s02_weather_change.dart';
import 'package:tianqi/state/alert_poll_notifier.dart';
import 'package:tianqi/state/providers.dart';

/// 记录注册/取消次数，可指定失败。
class _FakeScheduler extends AlertPollScheduler {
  _FakeScheduler({this.registrationSucceeds = true});

  bool registrationSucceeds;
  int registerCalls = 0;
  int cancelCalls = 0;

  @override
  Future<bool> ensureRegistered() async {
    registerCalls++;
    return registrationSucceeds;
  }

  @override
  Future<bool> cancel() async {
    cancelCalls++;
    return registrationSucceeds;
  }
}

class _Harness {
  _Harness({_FakeScheduler? scheduler})
    : scheduler = scheduler ?? _FakeScheduler() {
    container = ProviderContainer(
      overrides: [
        keyValueStoreProvider.overrideWithValue(store),
        alertPollSchedulerProvider.overrideWithValue(this.scheduler),
        // 不让 Notifier.build() 里的启动同步去读真实设置层
        alertPollProvider.overrideWith(_FakeNotifier.new),
      ],
    );
  }

  final MemoryKeyValueStore store = MemoryKeyValueStore();
  final _FakeScheduler scheduler;
  late final ProviderContainer container;

  _FakeNotifier get notifier =>
      container.read(alertPollProvider.notifier) as _FakeNotifier;
}

/// 只暴露 syncWith 的替身（`build()` 不自动同步，便于逐步驱动）。
class _FakeNotifier extends AlertPollNotifier {
  @override
  AlertPollState build() => const AlertPollState();
}

void main() {
  test('总开关开 → 注册；关 → 取消', () async {
    final _Harness h = _Harness();
    await h.notifier.syncWith(const AppSettings());
    expect(h.scheduler.registerCalls, 1);
    expect(h.scheduler.cancelCalls, 0);
    expect(h.container.read(alertPollProvider).registered, isTrue);
    expect(h.container.read(alertPollProvider).isLoaded, isTrue);

    await h.notifier.syncWith(const AppSettings(changeAlertsEnabled: false));
    expect(h.scheduler.cancelCalls, 1);
    expect(h.container.read(alertPollProvider).registered, isFalse);
  });

  test('关掉「灾害预警」分类 → 取消任务', () async {
    final _Harness h = _Harness();
    await h.notifier.syncWith(
      const AppSettings(
        disabledChangeKinds: <WeatherChangeKind>{
          WeatherChangeKind.officialAlert,
        },
      ),
    );
    expect(h.scheduler.cancelCalls, 1);
    expect(h.container.read(alertPollProvider).registered, isFalse);
  });

  test('只关掉「大风」→ 任务保持注册（分类型互不牵连）', () async {
    final _Harness h = _Harness();
    await h.notifier.syncWith(
      const AppSettings(
        disabledChangeKinds: <WeatherChangeKind>{WeatherChangeKind.strongWind},
      ),
    );
    expect(h.scheduler.registerCalls, 1);
    expect(h.scheduler.cancelCalls, 0);
  });

  test('注册失败 → 状态如实反映，不抛异常', () async {
    final _Harness h = _Harness(
      scheduler: _FakeScheduler(registrationSucceeds: false),
    );
    await h.notifier.syncWith(const AppSettings());
    expect(h.container.read(alertPollProvider).registered, isFalse);
    expect(h.container.read(alertPollProvider).lastActionFailed, isTrue);
  });

  test('取消时清空 seenIds（再打开能重新提醒当前仍生效的预警）', () async {
    final _Harness h = _Harness();
    await h.store.setString(kAlertPollSeenStoreKey, '{"A1":1795536000}');
    await h.notifier.syncWith(const AppSettings(changeAlertsEnabled: false));
    expect(await h.store.getString(kAlertPollSeenStoreKey), isNull);
  });

  test('注册时不碰 seenIds（避免每次启动都清一遍）', () async {
    final _Harness h = _Harness();
    await h.store.setString(kAlertPollSeenStoreKey, '{"A1":1795536000}');
    await h.notifier.syncWith(const AppSettings());
    expect(await h.store.getString(kAlertPollSeenStoreKey), isNotNull);
  });

  test('重复 syncWith 同一设置是幂等的（注册器自身也幂等）', () async {
    final _Harness h = _Harness();
    await h.notifier.syncWith(const AppSettings());
    await h.notifier.syncWith(const AppSettings());
    // 状态层每次都会调，幂等性由 AlertPollScheduler 内部的 _registered 缓存保证；
    // 这里断言状态始终是「已注册」。
    expect(h.container.read(alertPollProvider).registered, isTrue);
  });
}
