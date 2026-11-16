// U-09 的列表落地：滑动只「发起删除」，必须二次确认（Dismissible + showDialog）。
//
// 阈值用 U-09 的 0.30W（Dismissible 的 dismissThresholds 比例），
// 未达阈值时由 Dismissible 自动回弹（对应 0.20W 回弹区间）。
import 'package:flutter/semantics.dart' show CustomSemanticsAction;

import '../material.dart';
import '../gestures/u09_thresholds.dart';
import '../strings.dart';
import '../theme/tokens.dart';

/// 可滑动删除的列表项。
///
/// P1-6：`onDismissed` 做幂等保护——同一个 tile 只消费一次。
/// Dismissible 在列表重建/并发手势下可能重复回调，重复执行删除会让「5 城变 2 城」
/// 这类数据丢失看起来像随机发生。
class SwipeDeleteTile extends StatefulWidget {
  const SwipeDeleteTile({
    required this.itemKey,
    required this.child,
    required this.onConfirmDelete,
    required this.onDismissed,
    super.key,
    this.enabled = true,
  });

  /// Dismissible 自己的 key（必须唯一）。
  final Key itemKey;
  final Widget child;

  /// 二次确认：返回 true 才真正删除。
  final Future<bool> Function() onConfirmDelete;

  /// 删除动画结束后执行（真正从列表移除）。
  final VoidCallback onDismissed;

  final bool enabled;

  @override
  State<SwipeDeleteTile> createState() => _SwipeDeleteTileState();
}

class _SwipeDeleteTileState extends State<SwipeDeleteTile> {
  bool _consumed = false;

  void _dismissOnce() {
    if (_consumed) return;
    _consumed = true;
    widget.onDismissed();
  }

  /// 读屏用户的等价入口：滑动是手势，TalkBack 下用自定义语义动作。
  void _accessibleDelete() {
    widget.onConfirmDelete().then((bool confirmed) {
      if (confirmed) _dismissOnce();
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dismissible = Dismissible(
      key: widget.itemKey,
      direction: widget.enabled
          ? DismissDirection.endToStart
          : DismissDirection.none,
      dismissThresholds: const <DismissDirection, double>{
        DismissDirection.endToStart: kSwipeDeleteTriggerRatio,
      },
      confirmDismiss: (DismissDirection direction) => widget.onConfirmDelete(),
      onDismissed: (DismissDirection direction) => _dismissOnce(),
      background: Container(
        alignment: AlignmentDirectional.centerEnd,
        padding: const EdgeInsetsDirectional.only(end: UiSpacing.xl),
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          borderRadius: BorderRadius.circular(UiRadius.md),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.delete_outline, color: scheme.onErrorContainer),
            const SizedBox(width: UiSpacing.sm),
            Text(
              UiStrings.delete,
              style: TextStyle(color: scheme.onErrorContainer),
            ),
          ],
        ),
      ),
      child: widget.child,
    );
    if (!widget.enabled) return dismissible;
    return Semantics(
      customSemanticsActions: <CustomSemanticsAction, VoidCallback>{
        const CustomSemanticsAction(label: UiStrings.delete): _accessibleDelete,
      },
      child: dismissible,
    );
  }
}
