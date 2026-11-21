// 区块容器：透明显影（默认磨砂条）+ 浮层玻璃（弹窗/展开面板）。
import 'dart:ui' as ui;

import '../material.dart';
import '../theme/tokens.dart';

/// 卡片的三档「重量」。
enum GlassVariant {
  /// 浮层：保留完整玻璃（弹窗、展开面板、分享面板）。
  floating,

  /// 磨砂条：10% 淡底，不加模糊；密集数据用它托底，背景仍可见。
  frosted,

  /// 纯排版：完全透明，只保留内边距与文字阴影。
  plain,
}

/// 背景上的一层半透明容器。前景色由 U-03 决策后传入。
class GlassCard extends StatelessWidget {
  const GlassCard({
    required this.foreground,
    required this.child,
    super.key,
    this.padding = const EdgeInsets.all(UiSpacing.lg),
    this.borderRadius = UiRadius.lg,
    this.onTap,
    this.semanticsLabel,
    this.variant = GlassVariant.floating,
  });

  final UiForeground foreground;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final VoidCallback? onTap;

  /// 传了就整卡一个读屏标签（用于纯展示卡）。
  final String? semanticsLabel;

  /// 默认是浮层玻璃；主屏静态区块传 [GlassVariant.frosted] 或 [GlassVariant.plain]。
  final GlassVariant variant;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(borderRadius);
    final bool plain = variant == GlassVariant.plain;
    final bool frosted = variant == GlassVariant.frosted;
    final Color? surface = plain
        ? null
        : (frosted ? foreground.frostColor : foreground.cardColor);
    final BoxBorder? border = plain || frosted
        ? null
        : Border.all(color: foreground.borderColor);

    Widget content = Container(
      padding: padding,
      decoration: plain
          ? null
          : BoxDecoration(color: surface, borderRadius: radius, border: border),
      child: child,
    );

    // 只有浮层才做真实毛玻璃；主屏静态区块不加模糊，避免多层 BackdropFilter。
    if (foreground.artBacked && variant == GlassVariant.floating) {
      content = ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: content,
        ),
      );
    }

    // 写实背景上的文字统一带柔和阴影，避免文字直接压在照片上看不清。
    if (foreground.artBacked) {
      content = DefaultTextStyle.merge(
        style: TextStyle(shadows: foreground.textShadow),
        child: content,
      );
    }

    if (onTap == null) {
      if (semanticsLabel == null) return content;
      return Semantics(
        label: semanticsLabel,
        container: true,
        excludeSemantics: true,
        child: content,
      );
    }
    return Semantics(
      button: true,
      label: semanticsLabel,
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, borderRadius: radius, child: content),
      ),
    );
  }
}
