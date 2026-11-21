// 透明显影的三个基础件：细线、透明行、半透明阅读区块。
//
// 主屏用 8–10% 淡底托住数据，二级页用渐变雾面；只有浮层保留完整玻璃。
import 'dart:ui' as ui;

import '../material.dart';
import '../theme/tokens.dart';

/// 1px 细线：替代卡片边框，让背景透出来。
class Hairline extends StatelessWidget {
  const Hairline({super.key, this.color, this.indent = 0, this.endIndent = 0});

  final Color? color;
  final double indent;
  final double endIndent;

  @override
  Widget build(BuildContext context) => Container(
    height: 1,
    margin: EdgeInsetsDirectional.only(start: indent, end: endIndent),
    color: color ?? pageCardBorderOf(context),
  );
}

/// 透明列表行：城市、搜索候选、关于入口共用。
///
/// 默认不铺底色，只留一条底部分隔线；选中时用 8% 主色淡底 + 左侧强调线。
class HairlineRow extends StatelessWidget {
  const HairlineRow({
    required this.child,
    super.key,
    this.onTap,
    this.onLongPress,
    this.selected = false,
    this.padding = const EdgeInsets.symmetric(
      horizontal: UiSpacing.md,
      vertical: UiSpacing.sm,
    ),
    this.showDivider = true,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool selected;
  final EdgeInsetsGeometry padding;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final content = Container(
      constraints: const BoxConstraints(minHeight: kMinTouchTarget),
      padding: padding,
      decoration: BoxDecoration(
        color: selected
            ? scheme.primary.withValues(alpha: 0.08)
            : Colors.transparent,
        border: Border(
          left: selected
              ? BorderSide(color: scheme.primary, width: 2)
              : BorderSide.none,
          bottom: showDivider
              ? BorderSide(
                  color: pageCardBorderOf(context).withValues(alpha: 0.7),
                )
              : BorderSide.none,
        ),
      ),
      child: child,
    );

    if (onTap == null && onLongPress == null) return content;
    return Material(
      color: Colors.transparent,
      child: InkWell(onTap: onTap, onLongPress: onLongPress, child: content),
    );
  }
}

/// 半透明阅读区块：长文、法务、预警正文用。
///
/// [opacity] 只叠加在页面已有雾面之上，保持背景仍能透出一点；
/// [blur] 仅用于单页一处，避免滚动时多层 BackdropFilter。
class FrostedSection extends StatelessWidget {
  const FrostedSection({
    required this.child,
    super.key,
    this.padding = const EdgeInsets.all(UiSpacing.lg),
    this.opacity = 0.35,
    this.blur = false,
    this.radius = UiRadius.lg,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double opacity;
  final bool blur;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final borderRadius = BorderRadius.circular(radius);
    final theme = Theme.of(context);
    final content = Material(
      color: theme.colorScheme.surface.withValues(alpha: opacity),
      shape: RoundedRectangleBorder(
        borderRadius: borderRadius,
        side: BorderSide(
          color: pageCardBorderOf(context).withValues(alpha: 0.6),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: padding, child: child),
    );

    if (!blur) return content;
    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: content,
      ),
    );
  }
}
