import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/background/alert_poll_scheduler.dart';
import '../data/background/alert_poll_seen_store.dart';
import '../domain/models/settings.dart';
import '../domain/notifications/alert_poll.dart';
import 'providers.dart';

/// 后台轮询的注册状态（S-6）。
///
/// 只表达「任务现在该不该在系统里」，不表达「上次跑得怎么样」——
/// 后者后台 isolate 才知道，而它没有 Riverpod，写不回来。
class AlertPollState {
  const AlertPollState({
    this.registered = false,
    this.isLoaded = false,
    this.lastActionFailed = false,
  });

  /// 周期任务当前是否已注册。
  final bool registered;

  /// 是否已经在启动时按设置同步过一次。
  final bool isLoaded;

  /// 最近一次注册/取消的平台调用是否失败（失败只影响「后台不轮询」，不报错给用户）。
  final bool lastActionFailed;

  AlertPollState copyWith({
    bool? registered,
    bool? isLoaded,
    bool? lastActionFailed,
  }) => AlertPollState(
    registered: registered ?? this.registered,
    isLoaded: isLoaded ?? this.isLoaded,
    lastActionFailed: lastActionFailed ?? this.lastActionFailed,
  );

  @override
  bool operator ==(Object other) =>
      other is AlertPollState &&
      other.registered == registered &&
      other.isLoaded == isLoaded &&
      other.lastActionFailed == lastActionFailed;

  @override
  int get hashCode => Object.hash(registered, isLoaded, lastActionFailed);
}

/// 把「设置里的两个开关」翻译成「系统里有没有这个周期任务」。
///
/// 为什么在 state 层而不是 data 层：判断本身是纯函数
/// （`alertPollRegistrationFor`），但**何时**调用它需要读设置 ——
/// 那是 state 的职责。data 层只提供 `ensureRegistered` / `cancel` 两个动作。
class AlertPollNotifier extends Notifier<AlertPollState> {
  /// 已销毁标记：`build()` 里的 microtask 可能在容器销毁后才跑完，
  /// 那时 `ref.read` 会抛「used after dispose」。
  bool _disposed = false;

  @override
  AlertPollState build() {
    ref.onDispose(() => _disposed = true);
    // 启动即按当前设置同步一次：进程被杀/重装/换设备后，
    // 系统里的周期任务不一定还在，而用户设置是持久的。
    Future.microtask(() async {
      if (_disposed) return;
      await syncWith(ref.read(settingsProvider));
    });
    return const AlertPollState();
  }

  AlertPollScheduler get _scheduler =>
      ref.read(alertPollSchedulerProvider);

  /// 按设置同步一次（设置变化时由 app 壳调用）。
  ///
  /// **幂等**：设置没变时不会重复打平台通道（`_registered` 缓存 + 同名
  /// 任务的 `update` 策略双保险）。
  Future<void> syncWith(AppSettings settings) async {
    if (_disposed) return;
    // 1.8.0：桌面上有没有小组件会改变「提醒关了还要不要留任务」的结论。
    // 查不到就当作没有：最坏结果是关掉提醒后任务被取消，小组件退回
    // 「只在打开 App 时更新」——那是 1.7.0 的既有行为，不会更糟。
    final bool hasWidget = await _hasWidget();
    if (_disposed) return;
    final AlertPollRegistration action = alertPollRegistrationFor(
      settings,
      hasWidget: hasWidget,
    );
    if (action == AlertPollRegistration.register) {
      final bool ok = await _scheduler.ensureRegistered();
      _set(
        registered: ok,
        lastActionFailed: !ok,
      );
      return;
    }
    final bool ok = await _scheduler.cancel();
    // 取消失败时「系统里可能还有任务」，如实反映；任务本身会自查开关再退出，
    // 因此最坏结果只是每小时白醒一次，不会打扰用户。
    _set(registered: ok ? false : state.registered, lastActionFailed: !ok);
    if (_disposed) return;
    // 用户关掉提醒时顺手清空 seenIds：再打开后能重新提醒当下仍在生效的预警，
    // 而不是被几天前的记录挡住一句话都不说。
    try {
      await AlertPollSeenStore(ref.read(keyValueStoreProvider)).clear();
    } catch (_) {
      // 清不掉也不影响主流程（最坏是少提醒一次）。
    }
  }

  /// 桌面上是否至少有一个小组件实例（1.8.0）。
  ///
  /// 走 [HomeWidgetService.hasWidgets]，平台查不到时返回 false。
  Future<bool> _hasWidget() async {
    try {
      return await ref.read(homeWidgetServiceProvider).hasWidgets();
    } catch (_) {
      return false;
    }
  }

  void _set({required bool registered, required bool lastActionFailed}) {
    if (_disposed) return;
    state = AlertPollState(
      registered: registered,
      isLoaded: true,
      lastActionFailed: lastActionFailed,
    );
  }
}

/// 后台轮询周期任务的注册器（测试可 override 成不碰平台的替身）。
final alertPollSchedulerProvider = Provider<AlertPollScheduler>(
  (ref) => AlertPollScheduler(),
);

/// 后台轮询的注册状态。
final alertPollProvider = NotifierProvider<AlertPollNotifier, AlertPollState>(
  AlertPollNotifier.new,
);
