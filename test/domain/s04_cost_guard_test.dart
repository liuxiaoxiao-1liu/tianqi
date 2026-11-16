// S-04 成本守门（05 §S-04）。
//
// 断言：u_hat 各档边界 0.79/0.8/1.0/1.5/1.5001；budget=0；5 分钟同 key >3；
// 每分钟 >10；DEGRADE 档手动刷新透传一次。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/provider/s04_cost_guard.dart';

const double kBudget = 200;
const int kDays = 30;

CostGuardState state({
  required double used,
  double budget = kBudget,
  int elapsedDays = kDays,
  int daysInMonth = kDays,
  int keyRequests = 0,
  int minuteRequests = 0,
}) =>
    CostGuardState(
      usedYuan: used,
      budgetYuan: budget,
      elapsedDays: elapsedDays,
      daysInMonth: daysInMonth,
      requestsIn5MinForKey: keyRequests,
      globalRequestsInMinute: minuteRequests,
    );

CostDecision decisionFor(double used, {bool manualRefresh = false}) =>
    evaluateCost(state(used: used), manualRefresh: manualRefresh).decision;

void main() {
  group('S-04 u_hat 分档边界（月末整月折算）', () {
    test('u_hat = 0.79 → ALLOW', () {
      expect(decisionFor(0.79 * kBudget), CostDecision.allow);
    });

    test('u_hat = 0.8（右闭）→ ALLOW', () {
      expect(decisionFor(0.8 * kBudget), CostDecision.allow);
    });

    test('u_hat = 0.8001 → THROTTLE', () {
      expect(decisionFor(0.8 * kBudget + 0.01), CostDecision.throttle);
    });

    test('u_hat = 1.0（右闭）→ THROTTLE', () {
      expect(decisionFor(1.0 * kBudget), CostDecision.throttle);
    });

    test('u_hat = 1.0001 → THROTTLE_HARD', () {
      expect(decisionFor(1.0 * kBudget + 0.01), CostDecision.throttleHard);
    });

    test('u_hat = 1.5（右闭）→ THROTTLE_HARD', () {
      expect(decisionFor(1.5 * kBudget), CostDecision.throttleHard);
    });

    test('u_hat = 1.5001 → DEGRADE_TO_CACHE', () {
      expect(decisionFor(1.5 * kBudget + 0.01), CostDecision.degradeToCache);
    });

    test('预测用量 = used / max(elapsedDays,1) * daysInMonth', () {
      final r = evaluateCost(state(used: 10, elapsedDays: 10, daysInMonth: 30));
      expect(r.predictedUsageYuan, closeTo(30, 1e-9));
      expect(r.usageRate, closeTo(0.05, 1e-9));
    });

    test('elapsedDays = 0（月初时钟异常）按 1 天算，不除零', () {
      final r = evaluateCost(state(used: 10, elapsedDays: 0, daysInMonth: 30));
      expect(r.predictedUsageYuan, closeTo(300, 1e-9));
      expect(r.decision, CostDecision.throttleHard);
    });
  });

  group('S-04 预算为 0', () {
    test('budget=0 → THROTTLE（只保证当前城市，不是拒绝服务）', () {
      final r = evaluateCost(state(used: 0, budget: 0));
      expect(r.decision, CostDecision.throttle);
      expect(r.allowsNetwork, isTrue);
      expect(r.isThrottled, isTrue);
    });

    test('budget 负数同样按 THROTTLE', () {
      expect(evaluateCost(state(used: 0, budget: -1)).decision, CostDecision.throttle);
    });
  });

  group('S-04 单设备独立保护', () {
    test('5 分钟内同 key > 3 次 → 本地节流', () {
      expect(
        evaluateCost(state(used: 0, keyRequests: 4)).decision,
        CostDecision.throttle,
      );
    });

    test('5 分钟内同 key = 3 次不节流', () {
      expect(evaluateCost(state(used: 0, keyRequests: 3)).decision, CostDecision.allow);
    });

    test('每分钟全局 > 10 次 → 本地节流', () {
      expect(
        evaluateCost(state(used: 0, minuteRequests: 11)).decision,
        CostDecision.throttle,
      );
      expect(evaluateCost(state(used: 0, minuteRequests: 10)).decision, CostDecision.allow);
    });

    test('节流不影响已展示数据（只返回决策，不触碰缓存）', () {
      final r = evaluateCost(state(used: 0, minuteRequests: 11));
      expect(r.allowsNetwork, isTrue);
      expect(r.isThrottled, isTrue);
    });
  });

  group('S-04 DEGRADE 档手动刷新', () {
    test('超预算后普通请求 → 打回缓存', () {
      final r = evaluateCost(state(used: 400));
      expect(r.decision, CostDecision.degradeToCache);
      expect(r.allowsNetwork, isFalse);
    });

    test('手动刷新在 DEGRADE 档透传一次（降为 THROTTLE_HARD）', () {
      final r = evaluateCost(state(used: 400), manualRefresh: true);
      expect(r.decision, CostDecision.throttleHard);
      expect(r.allowsNetwork, isTrue);
    });
  });

  group('S-04 倍数与提示文案', () {
    test('intervalFactor：ALLOW 1 / THROTTLE 2 / THROTTLE_HARD 4 / DEGRADE 4', () {
      expect(intervalFactor(CostDecision.allow), 1.0);
      expect(intervalFactor(CostDecision.throttle), 2.0);
      expect(intervalFactor(CostDecision.throttleHard), 4.0);
      expect(intervalFactor(CostDecision.degradeToCache), 4.0);
    });

    test('costNotice：ALLOW 无提示，其余有文案（不弹窗）', () {
      expect(costNotice(CostDecision.allow), isNull);
      for (final d in [
        CostDecision.throttle,
        CostDecision.throttleHard,
        CostDecision.degradeToCache,
      ]) {
        expect(costNotice(d), isNotNull, reason: d.name);
        expect(costNotice(d)!.contains('数据更新频率') || costNotice(d)!.contains('预算'), isTrue);
      }
    });
  });
}
