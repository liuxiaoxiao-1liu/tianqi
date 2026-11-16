import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/provider/s04_cost_guard.dart';
import 'providers.dart';

/// 每次请求的估算成本（元）。按和风标准套餐量级估算（约 ¥0.0004/次），
/// 只用于「降频 / 降级」保护，不做账单核对；换套餐时改这里即可。
const double kCnyPerRequest = 0.0004;

/// 当前成本守门结论（P1-2 / P4-7：把 S-04 真正接上，而不是只有一个滑块）。
class CostState {
  const CostState({this.decision = CostDecision.allow});

  final CostDecision decision;

  /// 给用户看的一句提示（设置页/主屏小字），无提示时为空。
  String? get notice => costNotice(decision);

  /// 刷新间隔倍数（r × factor）：1 / 2 / 4 / 4。
  double get intervalMultiplier => intervalFactor(decision);

  /// 是否只允许手动刷新。
  bool get blocksAutomatic => decision == CostDecision.degradeToCache;

  bool get isThrottled => decision != CostDecision.allow;
}

class CostNotifier extends Notifier<CostState> {
  @override
  CostState build() => const CostState();

  /// 用「本月已用请求数 × 单价」和设置里的月度预算评估一次，并写入状态。
  CostState evaluate({bool manual = false}) {
    final settings = ref.read(settingsProvider);
    final budget = ref.read(repositoryProvider).budget;
    final now = ref.read(clockProvider).now();
    final utc = DateTime.fromMillisecondsSinceEpoch(now * 1000, isUtc: true);
    final daysInMonth = DateTime.utc(utc.year, utc.month + 1, 0).day;

    final result = evaluateCost(
      CostGuardState(
        usedYuan: budget.monthCount * kCnyPerRequest,
        budgetYuan: settings.monthlyBudgetYuan,
        elapsedDays: utc.day,
        daysInMonth: daysInMonth,
        requestsIn5MinForKey: 0,
        globalRequestsInMinute: budget.requestsInCurrentMinute,
      ),
      manualRefresh: manual,
    );

    final next = CostState(decision: result.decision);
    if (next.decision != state.decision) state = next;
    return next;
  }
}
