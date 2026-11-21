// 主屏骨架屏：首帧（无缓存）≤1500ms 内必须可见，不出现转圈白屏。
import '../material.dart';
import '../strings.dart';
import '../theme/tokens.dart';
import 'glass_card.dart';

/// 骨架块：纯静态，不播放无限动画（U-05 内存/耗电预算）。
class SkeletonBlock extends StatelessWidget {
  const SkeletonBlock({
    required this.height,
    super.key,
    this.width,
    this.radius = UiRadius.sm,
    this.foreground,
  });

  final double height;
  final double? width;
  final double radius;
  final UiForeground? foreground;

  @override
  Widget build(BuildContext context) {
    final fg = foreground ?? UiForeground.fromGradient(kNeutralGradient);
    return Container(
      height: height,
      width: width,
      decoration: BoxDecoration(
        color: fg.frostColor,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

/// 主屏加载态：按真实区块的比例占位（大温度 / 小时条 / 7 天 / 指标）。
class HomeSkeleton extends StatelessWidget {
  const HomeSkeleton({required this.foreground, super.key});

  final UiForeground foreground;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          UiStrings.fetchingWeather,
          style: theme.textTheme.bodySmall?.copyWith(
            color: foreground.secondary,
          ),
        ),
        const SizedBox(height: UiSpacing.lg),
        SizedBox(
          width: 160,
          child: SkeletonBlock(
            height: 84,
            foreground: foreground,
            radius: UiRadius.md,
          ),
        ),
        const SizedBox(height: UiSpacing.md),
        SizedBox(
          width: 220,
          child: SkeletonBlock(height: 20, foreground: foreground),
        ),
        const SizedBox(height: UiSpacing.xl),
        GlassCard(
          variant: GlassVariant.frosted,
          foreground: foreground,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SkeletonBlock(height: 16, width: 72, foreground: foreground),
              const SizedBox(height: UiSpacing.md),
              SkeletonBlock(
                height: 96,
                foreground: foreground,
                radius: UiRadius.md,
              ),
            ],
          ),
        ),
        const SizedBox(height: UiSpacing.md),
        GlassCard(
          variant: GlassVariant.frosted,
          foreground: foreground,
          child: Column(
            children: <Widget>[
              for (var i = 0; i < 4; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: UiSpacing.sm),
                  child: SkeletonBlock(height: 16, foreground: foreground),
                ),
            ],
          ),
        ),
        const SizedBox(height: UiSpacing.md),
        GlassCard(
          variant: GlassVariant.frosted,
          foreground: foreground,
          child: Wrap(
            spacing: UiSpacing.sm,
            runSpacing: UiSpacing.sm,
            children: <Widget>[
              for (var i = 0; i < 4; i++)
                SizedBox(
                  width: 132,
                  child: SkeletonBlock(height: 56, foreground: foreground),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
