// U-09 手势阈值
// 规格：下拉刷新阈值 80dp、位移阻尼 0.55、velocity ≥ 1200dp/s；
//       滑动删除触发 0.30W / 回弹 0.20W / 速度 ≥ 800dp/s 且位移 ≥ 0.10W；
//       滑动只「发起删除」，必须二次确认（L-08）。
import 'dart:math' as math;

/// 下拉刷新触发阈值（dp）。
const double kPullRefreshThresholdDp = 80;

/// 下拉阻尼：显示位移 = drag * 0.55。
const double kPullRefreshDamping = 0.55;

/// 下拉刷新速度阈值（dp/s）。
const double kPullRefreshVelocityDpPerSec = 1200;

/// 滑动删除：触发阈值占总宽比例。
const double kSwipeDeleteTriggerRatio = 0.30;

/// 滑动删除：回弹判定比例。
const double kSwipeDeleteReboundRatio = 0.20;

/// 滑动删除：速度触发阈值（dp/s）。
const double kSwipeDeleteVelocityDpPerSec = 800;

/// 滑动删除：速度分支要求的最小位移比例。
const double kSwipeDeleteMinDragRatio = 0.10;

/// U-09：阻尼后的下拉位移。
double dampedPullDistance(double dragDistance) =>
    dragDistance <= 0 ? 0 : dragDistance * kPullRefreshDamping;

/// 下拉刷新的决策结果。
class PullRefreshDecision {
  const PullRefreshDecision({
    required this.trigger,
    required this.pulledExtent,
    required this.progress,
    required this.threshold,
  });

  final bool trigger;
  final double pulledExtent;

  /// 0..1，供指示器绘制。
  final double progress;
  final double threshold;
}

/// U-09 纯函数：松手时是否触发下拉刷新。
PullRefreshDecision decidePullRefresh({
  required double dragDistance,
  required double velocity,
  double threshold = kPullRefreshThresholdDp,
}) {
  final pulled = dampedPullDistance(dragDistance);
  final trigger =
      pulled >= threshold || velocity >= kPullRefreshVelocityDpPerSec;
  final progress = threshold <= 0
      ? 1.0
      : (pulled / threshold).clamp(0.0, 1.0).toDouble();
  return PullRefreshDecision(
    trigger: trigger,
    pulledExtent: pulled,
    progress: progress,
    threshold: threshold,
  );
}

/// 滑动删除的松手结果。
enum SwipeDeleteOutcome {
  /// 位移太小，什么都没发生。
  none,

  /// 未达触发阈值，回弹归位。
  rebound,

  /// 达到阈值：只发起删除，等待二次确认。
  confirm,
}

/// 滑动删除的决策结果。
class SwipeDeleteDecision {
  const SwipeDeleteDecision({
    required this.outcome,
    required this.distance,
    required this.cardWidth,
  });

  final SwipeDeleteOutcome outcome;
  final double distance;
  final double cardWidth;

  bool get shouldAskConfirmation => outcome == SwipeDeleteOutcome.confirm;
}

/// U-09 纯函数：松手时滑动删除的归属。
///
/// [dragDistance] 带符号（左滑为负），内部取绝对值。
SwipeDeleteDecision decideSwipeDelete({
  required double dragDistance,
  required double cardWidth,
  required double velocity,
}) {
  final dx = dragDistance.abs();
  final v = velocity.abs();
  if (cardWidth <= 0) {
    return const SwipeDeleteDecision(
      outcome: SwipeDeleteOutcome.none,
      distance: 0,
      cardWidth: 0,
    );
  }

  final triggerByDistance = dx >= cardWidth * kSwipeDeleteTriggerRatio;
  final triggerByVelocity =
      v >= kSwipeDeleteVelocityDpPerSec &&
      dx >= cardWidth * kSwipeDeleteMinDragRatio;
  final outcome = triggerByDistance || triggerByVelocity
      ? SwipeDeleteOutcome.confirm
      : (dx >= cardWidth * kSwipeDeleteReboundRatio
            ? SwipeDeleteOutcome.rebound
            : SwipeDeleteOutcome.none);
  return SwipeDeleteDecision(
    outcome: outcome,
    distance: math.min(dx, cardWidth),
    cardWidth: cardWidth,
  );
}
