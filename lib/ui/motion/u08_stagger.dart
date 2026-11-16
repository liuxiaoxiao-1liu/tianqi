// U-08 列表错峰动画
// 规格：delay = min(index*40ms, 200ms)，duration = 220ms，easeOutCubic；
//       只在页面进入时播放；reduceMotion 全关；下拉刷新/数据更新不重播。
import 'dart:async';

import '../material.dart';

/// 每项递增的延迟（ms）。
const int kStaggerStepMs = 40;

/// 延迟上限（ms）。
const int kStaggerMaxDelayMs = 200;

/// 单项动画时长（ms）。
const int kStaggerDurationMs = 220;

/// U-08 纯函数：第 [index] 项的入场延迟。
Duration staggerDelay(int index, {bool reduceMotion = false}) {
  if (reduceMotion || index <= 0) return Duration.zero;
  final ms = index * kStaggerStepMs;
  return Duration(
    milliseconds: ms > kStaggerMaxDelayMs ? kStaggerMaxDelayMs : ms,
  );
}

/// U-08 的 widget：延迟后淡入 + 轻微上移。
///
/// 只在 initState 播放一次：列表用稳定 key 复用 State，刷新数据不会重播。
class StaggeredEntry extends StatefulWidget {
  const StaggeredEntry({
    required this.index,
    required this.child,
    super.key,
    this.reduceMotion = false,
    this.play = true,
  });

  final int index;
  final Widget child;
  final bool reduceMotion;

  /// 页面进入时为 true；为 false 时直接显示（用于非入场场景）。
  final bool play;

  @override
  State<StaggeredEntry> createState() => _StaggeredEntryState();
}

class _StaggeredEntryState extends State<StaggeredEntry>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<Offset> _offset;
  Timer? _delayTimer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: kStaggerDurationMs),
    );
    _opacity = CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);
    _offset = Tween<Offset>(
      begin: const Offset(0, 0.06),
      end: Offset.zero,
    ).animate(_opacity);

    if (!widget.play || widget.reduceMotion) {
      _controller.value = 1;
      return;
    }
    final delay = staggerDelay(widget.index);
    if (delay == Duration.zero) {
      _controller.forward();
      return;
    }
    _delayTimer = Timer(delay, () {
      if (mounted) _controller.forward();
    });
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.play || widget.reduceMotion) return widget.child;
    return FadeTransition(
      opacity: _opacity,
      child: SlideTransition(position: _offset, child: widget.child),
    );
  }
}
