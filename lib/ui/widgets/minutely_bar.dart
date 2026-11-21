// 主屏区块：未来 1 小时降水条（W-14）。label 为 null 时整条隐藏（不占位）。
import '../material.dart';
import '../strings.dart';
import '../theme/tokens.dart';
import 'glass_card.dart';

/// 分钟级降水提示。
class MinutelyBar extends StatelessWidget {
  const MinutelyBar({required this.label, required this.foreground, super.key});

  final String label;
  final UiForeground foreground;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GlassCard(
      variant: GlassVariant.frosted,
      foreground: foreground,
      padding: const EdgeInsets.symmetric(
        horizontal: UiSpacing.md,
        vertical: UiSpacing.sm,
      ),
      semanticsLabel: '${UiStrings.minutelyTitle}，$label',
      child: Row(
        children: <Widget>[
          Icon(Icons.umbrella, size: 18, color: foreground.primary),
          const SizedBox(width: UiSpacing.sm),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: <TextSpan>[
                  TextSpan(
                    text: '${UiStrings.minutelyTitle} · ',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: foreground.secondary,
                    ),
                  ),
                  TextSpan(
                    text: label,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: foreground.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
