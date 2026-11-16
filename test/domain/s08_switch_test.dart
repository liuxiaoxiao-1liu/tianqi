// S-08 切换判定（05 §S-08）。
//
// 断言：四触发 + 前置条件阻塞。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/provider/s08_switch.dart';

const SwitchPreconditions kReady = SwitchPreconditions(
  abstractLayerReady: true,
  dualRunSamples: 50,
  dualRunPassed: true,
  gradualReleaseDone: true,
  rollbackSwitchAvailable: true,
);

SwitchEvaluation evaluate({
  bool capabilityGap = false,
  bool costAdvantage = false,
  int qualityDriftDays = 0,
  bool complianceGap = false,
  SwitchPreconditions preconditions = kReady,
}) =>
    evaluateSwitch(
      capabilityGap: capabilityGap,
      costAdvantage: costAdvantage,
      qualityDriftDays: qualityDriftDays,
      complianceGap: complianceGap,
      preconditions: preconditions,
    );

void main() {
  group('S-08 四个触发条件', () {
    test('A 新增能力需求 → capabilityGap', () {
      final r = evaluate(capabilityGap: true);
      expect(r.reasons, [SwitchTrigger.capabilityGap]);
      expect(r.recommended, isTrue);
      expect(r.blockers, isEmpty);
    });

    test('B 成本优势 → costAdvantage', () {
      expect(evaluate(costAdvantage: true).reasons, [SwitchTrigger.costAdvantage]);
    });

    test('C 质量漂移连续 7 天 → qualityDrift（6 天不触发）', () {
      expect(evaluate(qualityDriftDays: 6).reasons, isEmpty);
      expect(evaluate(qualityDriftDays: 7).reasons, [SwitchTrigger.qualityDrift]);
    });

    test('D 合规缺口 → compliance', () {
      expect(evaluate(complianceGap: true).reasons, [SwitchTrigger.compliance]);
    });

    test('四条件同时满足 → 四个 reason 且可切换', () {
      final r = evaluate(
        capabilityGap: true,
        costAdvantage: true,
        qualityDriftDays: 8,
        complianceGap: true,
      );
      expect(r.reasons, hasLength(4));
      expect(r.recommended, isTrue);
    });

    test('没有触发 → 不推荐切换', () {
      final r = evaluate();
      expect(r.reasons, isEmpty);
      expect(r.recommended, isFalse);
      expect(r.blockers, isEmpty);
    });
  });

  group('S-08 前置条件阻塞', () {
    test('抽象层未就绪 → 阻塞', () {
      final r = evaluate(
        capabilityGap: true,
        preconditions: const SwitchPreconditions(
          abstractLayerReady: false,
          dualRunSamples: 50,
          dualRunPassed: true,
          gradualReleaseDone: true,
          rollbackSwitchAvailable: true,
        ),
      );
      expect(r.recommended, isFalse);
      expect(r.blockers.any((b) => b.contains('抽象层')), isTrue);
    });

    test('双跑样本不足 → 阻塞并报出 30/50', () {
      final r = evaluate(
        capabilityGap: true,
        preconditions: const SwitchPreconditions(
          abstractLayerReady: true,
          dualRunSamples: 30,
          dualRunPassed: true,
          gradualReleaseDone: true,
          rollbackSwitchAvailable: true,
        ),
      );
      expect(r.recommended, isFalse);
      expect(r.blockers.any((b) => b.contains('30/50')), isTrue);
    });

    test('双跑未通过 → 阻塞', () {
      final r = evaluate(
        costAdvantage: true,
        preconditions: const SwitchPreconditions(
          abstractLayerReady: true,
          dualRunSamples: 60,
          dualRunPassed: false,
          gradualReleaseDone: true,
          rollbackSwitchAvailable: true,
        ),
      );
      expect(r.blockers.any((b) => b.contains('双跑校验未通过')), isTrue);
    });

    test('灰度未完成 → 阻塞', () {
      final r = evaluate(
        costAdvantage: true,
        preconditions: const SwitchPreconditions(
          abstractLayerReady: true,
          dualRunSamples: 60,
          dualRunPassed: true,
          gradualReleaseDone: false,
          rollbackSwitchAvailable: true,
        ),
      );
      expect(r.blockers.any((b) => b.contains('灰度')), isTrue);
    });

    test('回滚开关不可用 → 阻塞', () {
      final r = evaluate(
        costAdvantage: true,
        preconditions: const SwitchPreconditions(
          abstractLayerReady: true,
          dualRunSamples: 60,
          dualRunPassed: true,
          gradualReleaseDone: true,
          rollbackSwitchAvailable: false,
        ),
      );
      expect(r.blockers.any((b) => b.contains('回滚')), isTrue);
    });

    test('全部前置条件缺失 → 5 条阻塞', () {
      final r = evaluate(
        capabilityGap: true,
        preconditions: const SwitchPreconditions(
          abstractLayerReady: false,
          dualRunSamples: 0,
          dualRunPassed: false,
          gradualReleaseDone: false,
          rollbackSwitchAvailable: false,
        ),
      );
      expect(r.blockers, hasLength(5));
      expect(r.recommended, isFalse);
    });
  });
}
