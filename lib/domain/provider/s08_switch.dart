/// S-08 切换判定（什么时候换源）。
///
/// 触发条件（满足任一）：
/// A 新增能力需求且当前主源不含该能力；
/// B 备选源月成本 < 当前源 × 0.7 且能力相当；
/// C 双跑校验连续 7 天偏差超阈值；
/// D 合规：当前源授权不再覆盖。
enum SwitchTrigger { capabilityGap, costAdvantage, qualityDrift, compliance }

class SwitchEvaluation {
  const SwitchEvaluation({
    required this.recommended,
    required this.reasons,
    required this.blockers,
  });

  final bool recommended;
  final List<SwitchTrigger> reasons;

  /// 前置条件未满足的原因（抽象层未就绪 / 双跑样本不足 / 灰度未完成 / 回滚开关缺失）。
  final List<String> blockers;
}

/// 前置条件（全部满足才执行切换）。
class SwitchPreconditions {
  const SwitchPreconditions({
    required this.abstractLayerReady,
    required this.dualRunSamples,
    required this.gradualReleaseDone,
    required this.rollbackSwitchAvailable,
    this.dualRunPassed = false,
    this.minSamples = 50,
  });

  final bool abstractLayerReady;
  final int dualRunSamples;
  final bool dualRunPassed;
  final bool gradualReleaseDone;
  final bool rollbackSwitchAvailable;
  final int minSamples;
}

SwitchEvaluation evaluateSwitch({
  required bool capabilityGap,
  required bool costAdvantage,
  required int qualityDriftDays,
  required bool complianceGap,
  required SwitchPreconditions preconditions,
}) {
  final reasons = <SwitchTrigger>[
    if (capabilityGap) SwitchTrigger.capabilityGap,
    if (costAdvantage) SwitchTrigger.costAdvantage,
    if (qualityDriftDays >= 7) SwitchTrigger.qualityDrift,
    if (complianceGap) SwitchTrigger.compliance,
  ];

  final blockers = <String>[
    if (!preconditions.abstractLayerReady) '抽象层未就绪（S-02 能力位 + S-06 映射表）',
    if (preconditions.dualRunSamples < preconditions.minSamples)
      '双跑抽样不足（${preconditions.dualRunSamples}/${preconditions.minSamples}）',
    if (!preconditions.dualRunPassed) '双跑校验未通过（S-05）',
    if (!preconditions.gradualReleaseDone) '灰度未完成（1%→10%→50%→100%）',
    if (!preconditions.rollbackSwitchAvailable) '回滚开关不可用',
  ];

  return SwitchEvaluation(
    recommended: reasons.isNotEmpty && blockers.isEmpty,
    reasons: reasons,
    blockers: blockers,
  );
}
