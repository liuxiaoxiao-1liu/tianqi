/// 刷新触发原因（C-11）。
enum RefreshTrigger {
  foregroundResume,
  pullToRefresh,
  timer,
  networkRecovered,
  citySwitch,
  firstLaunch,
}

/// C-11 的决策输出。
class RefreshDecision {
  const RefreshDecision({
    required this.shouldFetch,
    required this.force,
    this.onlyCurrentAndMinutely = false,
  });

  final bool shouldFetch;

  /// 跳过 TTL。
  final bool force;

  /// 定时刷新只刷 current + minutely（小请求，E-04）。
  final bool onlyCurrentAndMinutely;
}

/// C-11 刷新调度与网络恢复。
///
/// | 触发 | 条件 | 行为 |
/// |---|---|---|
/// | 前台恢复 | age > TTL | SWR 刷新当前城市 |
/// | 下拉 | 总是 | force = true，跳过 TTL |
/// | 定时（前台） | 设置项 15/30/60，默认 15 | 只刷 current + minutely |
/// | 低电量 | isPowerSaveMode | 间隔 ×2，关闭 P2 预取 |
/// | 网络恢复 | offline → online | 只重试 error 状态的 key |
/// | 进入后台 | — | 停止定时器，不发起新请求 |
RefreshDecision decideRefresh({
  required RefreshTrigger trigger,
  required int ageSeconds,
  required int ttlSeconds,
  bool isForeground = true,
  bool isPowerSave = false,
}) {
  switch (trigger) {
    case RefreshTrigger.pullToRefresh:
      return const RefreshDecision(shouldFetch: true, force: true);
    case RefreshTrigger.citySwitch:
      return const RefreshDecision(shouldFetch: true, force: false);
    case RefreshTrigger.firstLaunch:
      return const RefreshDecision(shouldFetch: true, force: true);
    case RefreshTrigger.timer:
      if (!isForeground) {
        return const RefreshDecision(shouldFetch: false, force: false);
      }
      // 低电量：间隔 ×2 由 effectiveInterval 保证；到这里已经在节拍上。
      return const RefreshDecision(
        shouldFetch: true,
        force: true,
        onlyCurrentAndMinutely: true,
      );
    case RefreshTrigger.foregroundResume:
      return RefreshDecision(
        shouldFetch: ageSeconds > ttlSeconds,
        force: false,
      );
    case RefreshTrigger.networkRecovered:
      return const RefreshDecision(shouldFetch: true, force: true);
  }
}

/// 定时器间隔（分钟）：设置项 × 低电量倍数。
int effectiveIntervalMinutes(int baseMinutes, {bool isPowerSave = false}) =>
    isPowerSave ? baseMinutes * 2 : baseMinutes;

/// 网络恢复探测节流：30s → 60s → 120s → 300s（上限 5 分钟）。
int probeDelaySeconds(int consecutiveFailures) {
  if (consecutiveFailures <= 0) return 30;
  // 只在 30→60→120→240→300 之间变化；k >= 5 直接封顶，避免大位移溢出成 0。
  if (consecutiveFailures >= 5) return 300;
  final raw = 30 * (1 << (consecutiveFailures - 1));
  return raw > 300 ? 300 : raw;
}
