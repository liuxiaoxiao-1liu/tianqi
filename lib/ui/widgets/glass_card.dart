// 区块容器：半透明玻璃卡片（配合 U-02 渐变背景，避免大块纯色）。
import 'dart:ui' as ui;

import '../material.dart';
import '../theme/tokens.dart';

/// 背景上的一层半透明卡片。前景色由 U-03 决策后传入。
class GlassCard extends StatelessWidget {
  const GlassCard({
    required this.foreground,
    required this.child,
    super.key,
    this.padding = const EdgeInsets.all(UiSpacing.lg),
    this.borderRadius = UiRadius.lg,
    this.onTap,
    this.semanticsLabel,
  });

  final UiForeground foreground;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final VoidCallback? onTap;

  /// 传了就整卡一个读屏标签（用于纯展示卡）。
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(borderRadius);
    final content = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: foreground.cardColor,
        borderRadius: radius,
        border: Border.all(color: foreground.borderColor),
      ),
      child: child,
    );

    // 写实照片背景上做真实毛玻璃；渐变背景维持原来的低成本半透明。
    final Widget glass = foreground.artBacked
        ? ClipRRect(
            borderRadius: radius,
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: content,
            ),
          )
        : content;

    if (onTap == null) {
      if (semanticsLabel == null) return glass;
      return Semantics(
        label: semanticsLabel,
        container: true,
        excludeSemantics: true,
        child: glass,
      );
    }
    return Semantics(
      button: true,
      label: semanticsLabel,
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, borderRadius: radius, child: glass),
      ),
    );
  }
}
