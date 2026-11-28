import 'dart:async';

import '../data/device/device_state.dart';
import '../domain/policy/c11_schedule.dart';

/// C-11 刷新调度器。
///
/// 职责只有一个：决定「什么时候刷新」，不关心怎么刷新（回调注入）。
/// - 前台恢复：age > TTL 时刷新；
/// - 前台定时：按设置项（15/30/60，默认 15），只刷 current + minutely；
/// - 低电量：间隔 ×2；
/// - 进入后台：停止定时器，不发起新请求；
/// - 网络恢复：只重试 error 状态的 key（由回调内部处理）。
class RefreshScheduler {
  RefreshScheduler({
    required this.refresh,
    required int intervalMinutes,
    this.onChanged,
    this.deviceState,
  }) {
    _intervalMinutes = intervalMinutes;
  }

  /// 设备状态的读取源（1.5.0）。
  ///
  /// **为 null 表示不读设备状态**（纯函数单测、桌面环境）：调度退化成
  /// 原有的「固定间隔 + 前台恢复」行为，不需要 Flutter binding。
  /// 生产由 `app.dart` 注入 `PlatformDeviceStateSource`。
  final DeviceStateSource? deviceState;

  /// 上一次观测到的网络状态：从离线变在线时触发一次重试。
  bool? _wasOnline;

  /// `refresh(force: true)` 由外部实现（通常是 WeatherNotifier.refresh）。
  final Future<void> Function({bool force}) refresh;

  final void Function(int minutes)? onChanged;

  late int _intervalMinutes;
  Timer? _timer;
  bool _foreground = true;
  bool _isPowerSave = false;
  int _consecutiveFailures = 0;

  /// 是否已经 dispose。
  ///
  /// `onForegroundResume` 是 async 的：它可能在 `await _syncDeviceState()` 期间
  /// 被 dispose，回来后 `start()` 会新建一个**永远不会被取消**的定时器
  /// （测试里表现为 "Timer is still pending"）。dispose 后一律不再起定时器。
  bool _disposed = false;

  /// 定时器回调是否正在执行：弱网重试/省电档下 refresh 可能超过一个间隔，
  /// 没有闸门时两轮 refresh 会并发跑。
  bool _ticking = false;

  int get intervalMinutes {
    final base = effectiveIntervalMinutes(
      _intervalMinutes,
      isPowerSave: _isPowerSave,
    );
    return base.clamp(1, 24 * 60);
  }

  bool get isRunning => _timer?.isActive ?? false;

  void setIntervalMinutes(int minutes) {
    _intervalMinutes = minutes;
    onChanged?.call(intervalMinutes);
    if (_foreground) start();
  }

  void setPowerSave(bool value) {
    if (_isPowerSave == value) return;
    _isPowerSave = value;
    if (_foreground) start();
  }

  /// 前台恢复：age > TTL 才刷新（SWR 内部还会再判一次）。
  ///
  /// 1.5.0 起顺带做两件事（此前这两条策略没有数据源、从未生效）：
  /// 1. 读一次省电模式 → 决定要不要把间隔 ×2；
  /// 2. 与上一次观测比对网络状态 → 从离线变在线时补一次强制刷新。
  Future<void> onForegroundResume({
    required int ageSeconds,
    required int ttlSeconds,
  }) async {
    _foreground = true;
    await _syncDeviceState();

    // 网络刚恢复：直接强制刷新一次，不必等下一个定时器
    // （用户在地铁/电梯里出来最常遇到这种场景）。
    // 刷完就返回：继续往下走会再满足一次 `age > ttl` 判定，同一轮发两个请求、预算记两次。
    if (_justRecovered) {
      await onNetworkRecovered();
      start();
      return;
    }

    final decision = decideRefresh(
      trigger: RefreshTrigger.foregroundResume,
      ageSeconds: ageSeconds,
      ttlSeconds: ttlSeconds,
      isForeground: true,
      isPowerSave: _isPowerSave,
    );
    if (decision.shouldFetch) {
      await refresh(force: decision.force);
    }
    start();
  }

  void onBackground() {
    _foreground = false;
    _timer?.cancel();
    _timer = null;
  }

  /// 网络恢复：只重试失败项（force 刷新当前城市）。
  ///
  /// 由 [onForegroundResume] 与定时器在检测到「离线 → 在线」时调用；
  /// 也可以被外部显式调用（保留它原有的公开语义）。
  Future<void> onNetworkRecovered() async {
    if (!_foreground) return;
    _consecutiveFailures = 0;
    await refresh(force: true);
  }

  /// 读一次设备状态，更新省电档位与网络基线。
  ///
  /// 读失败时保持原状（乐观）：一次平台通道失败不该让刷新降频或停掉。
  Future<void> _syncDeviceState() async {
    final source = deviceState;
    if (source == null) return;
    final DeviceState state;
    try {
      state = await source.read();
    } on Object {
      // 平台通道/类型不符都可能抛（`as bool?` 抛的是 TypeError，不是
      // PlatformException）。这里必须全兜：调用点后面还有 `start()`，
      // 异常逃出去会让定时器彻底停摆。
      return;
    }
    final bool wasOnline = _wasOnline ?? true;
    _wasOnline = state.networkConnected;
    setPowerSave(state.powerSave);
    // 只在「明确由离线变在线」时置位，避免每次回前台都强制刷新。
    if (!wasOnline && state.networkConnected) {
      _justRecovered = true;
    } else {
      _justRecovered = false;
    }
  }

  /// 本轮前台恢复是否刚刚从离线恢复（内部标记，供 [onForegroundResume] 判断）。
  bool _justRecovered = false;

  void noteFailure() => _consecutiveFailures++;

  void noteSuccess() => _consecutiveFailures = 0;

  /// 探测节流（C-11）：30s → 60s → 120s → 300s。
  Duration get nextProbeDelay =>
      Duration(seconds: probeDelaySeconds(_consecutiveFailures));

  /// 启动/重启定时器。
  void start() {
    if (_disposed) return;
    _timer?.cancel();
    if (!_foreground) return;
    _timer = Timer.periodic(Duration(minutes: intervalMinutes), (_) async {
      if (_ticking) return;
      _ticking = true;
      try {
        // 每轮顺带看一眼省电/网络（频率很低，一次平台调用可忽略）。
        await _syncDeviceState();
        // 网络刚恢复时 onNetworkRecovered 已经强制刷过一次；不返回的话
        // 下面的 timer 分支恒为 shouldFetch，同一拍会再刷一次。
        if (_justRecovered) {
          await onNetworkRecovered();
          return;
        }
        final decision = decideRefresh(
          trigger: RefreshTrigger.timer,
          ageSeconds: 0,
          ttlSeconds: 0,
          isForeground: _foreground,
          isPowerSave: _isPowerSave,
        );
        if (decision.shouldFetch) {
          await refresh(force: decision.force);
        }
      } finally {
        _ticking = false;
      }
    });
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
  }
}
