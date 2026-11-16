import 'dart:async';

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
  }) {
    _intervalMinutes = intervalMinutes;
  }

  /// `refresh(force: true)` 由外部实现（通常是 WeatherNotifier.refresh）。
  final Future<void> Function({bool force}) refresh;

  final void Function(int minutes)? onChanged;

  late int _intervalMinutes;

  /// S-04 成本倍数（1 / 2 / 4）：预算吃紧时把自动刷新继续拉长。
  double _costFactor = 1.0;
  Timer? _timer;
  bool _foreground = true;
  bool _isPowerSave = false;
  int _consecutiveFailures = 0;

  int get intervalMinutes {
    final base = effectiveIntervalMinutes(
      _intervalMinutes,
      isPowerSave: _isPowerSave,
    );
    final scaled = (base * _costFactor).round();
    return scaled.clamp(1, 24 * 60);
  }

  bool get isRunning => _timer?.isActive ?? false;

  /// 按成本守门结论调整自动刷新频率（P1-2 / P4-7）。
  void setCostFactor(double factor) {
    final next = factor.isFinite && factor > 0 ? factor.clamp(1.0, 4.0) : 1.0;
    if ((_costFactor - next).abs() < 0.01) return;
    _costFactor = next;
    if (_foreground) start();
  }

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
  Future<void> onForegroundResume({
    required int ageSeconds,
    required int ttlSeconds,
  }) async {
    _foreground = true;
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
  Future<void> onNetworkRecovered() async {
    if (!_foreground) return;
    _consecutiveFailures = 0;
    await refresh(force: true);
  }

  void noteFailure() => _consecutiveFailures++;

  void noteSuccess() => _consecutiveFailures = 0;

  /// 探测节流（C-11）：30s → 60s → 120s → 300s。
  Duration get nextProbeDelay =>
      Duration(seconds: probeDelaySeconds(_consecutiveFailures));

  /// 启动/重启定时器。
  void start() {
    _timer?.cancel();
    if (!_foreground) return;
    _timer = Timer.periodic(Duration(minutes: intervalMinutes), (_) {
      final decision = decideRefresh(
        trigger: RefreshTrigger.timer,
        ageSeconds: 0,
        ttlSeconds: 0,
        isForeground: _foreground,
        isPowerSave: _isPowerSave,
      );
      if (decision.shouldFetch) {
        unawaited(refresh(force: decision.force));
      }
    });
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
  }
}
