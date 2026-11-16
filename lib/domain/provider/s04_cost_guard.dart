/// S-04 成本守门。
///
/// 用途：防止一次 bug（如轮询写错）在一夜之间烧掉一个月预算。
enum CostDecision { allow, throttle, throttleHard, degradeToCache }

class CostGuardState {
  const CostGuardState({
    required this.usedYuan,
    required this.budgetYuan,
    required this.elapsedDays,
    required this.daysInMonth,
    this.requestsIn5MinForKey = 0,
    this.globalRequestsInMinute = 0,
  });

  final double usedYuan;

  /// 0 表示「只用免费额度」→ 直接进 THROTTLE 档，不是拒绝服务。
  final double budgetYuan;

  final int elapsedDays;
  final int daysInMonth;

  final int requestsIn5MinForKey;
  final int globalRequestsInMinute;
}

class CostGuardResult {
  const CostGuardResult({
    required this.decision,
    required this.usageRate,
    required this.predictedUsageYuan,
  });

  final CostDecision decision;

  /// u = used / budget。
  final double usageRate;

  /// u_hat = used / max(elapsedDays, 1) * daysInMonth。
  final double predictedUsageYuan;

  bool get allowsNetwork => decision != CostDecision.degradeToCache;
  bool get isThrottled =>
      decision == CostDecision.throttle ||
      decision == CostDecision.throttleHard;
}

/// ```
/// u_hat <= 0.8*budget → ALLOW
/// <= 1.0*budget      → THROTTLE      (r × 0.5)
/// <= 1.5*budget      → THROTTLE_HARD (r × 0.25，只保留当前城市)
/// else               → DEGRADE_TO_CACHE（仅接受手动刷新）
/// ```
/// 单设备侧独立保护：5 分钟内同 key 请求 > 3 次 → 本地节流；每分钟全局 > 10 次 → 本地节流。
CostGuardResult evaluateCost(CostGuardState s, {bool manualRefresh = false}) {
  final budget = s.budgetYuan;
  if (budget <= 0) {
    return const CostGuardResult(
      decision: CostDecision.throttle,
      usageRate: 0,
      predictedUsageYuan: 0,
    );
  }

  final rate = s.usedYuan / budget;
  final elapsed = s.elapsedDays < 1 ? 1 : s.elapsedDays;
  final predicted = s.usedYuan / elapsed * s.daysInMonth;

  final localThrottled =
      s.requestsIn5MinForKey > 3 || s.globalRequestsInMinute > 10;
  if (localThrottled) {
    return CostGuardResult(
      decision: CostDecision.throttle,
      usageRate: rate,
      predictedUsageYuan: predicted,
    );
  }

  final CostDecision decision;
  if (predicted <= 0.8 * budget) {
    decision = CostDecision.allow;
  } else if (predicted <= 1.0 * budget) {
    decision = CostDecision.throttle;
  } else if (predicted <= 1.5 * budget) {
    decision = CostDecision.throttleHard;
  } else {
    // 手动刷新在 DEGRADE 档仍透传一次（用户显式意图优先）。
    decision = manualRefresh
        ? CostDecision.throttleHard
        : CostDecision.degradeToCache;
  }

  return CostGuardResult(
    decision: decision,
    usageRate: rate,
    predictedUsageYuan: predicted,
  );
}

/// 请求频率倍数（r × factor）。
double intervalFactor(CostDecision decision) => switch (decision) {
  CostDecision.allow => 1.0,
  CostDecision.throttle => 2.0,
  CostDecision.throttleHard => 4.0,
  CostDecision.degradeToCache => 4.0,
};

/// 设置页提示文案（不弹窗）。
String? costNotice(CostDecision decision) => switch (decision) {
  CostDecision.allow => null,
  CostDecision.throttle => '数据更新频率已降低以控制成本',
  CostDecision.throttleHard => '数据更新频率已降低以控制成本（仅保留当前城市）',
  CostDecision.degradeToCache => '已达到本月预算，仅手动刷新会更新数据',
};
