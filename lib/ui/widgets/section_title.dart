// 区块标题：统一字号与间距（副标题可选）。
import '../material.dart';
import '../strings.dart';
import '../theme/tokens.dart';

/// 主屏各区块的小标题。
class SectionTitle extends StatelessWidget {
  const SectionTitle({
    required this.title,
    required this.foreground,
    super.key,
    this.trailing,
    this.padding = EdgeInsets.zero,
  });

  final String title;
  final UiForeground foreground;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: padding,
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              title,
              style: theme.textTheme.titleSmall?.copyWith(
                color: foreground.primary,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.2,
                shadows: foreground.textShadow,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// 顶部「更新时间 / 日期 / 降级角标」的小字行。
class MetaRow extends StatelessWidget {
  const MetaRow({
    required this.items,
    required this.foreground,
    super.key,
    this.trailing,
  });

  final List<String> items;
  final UiForeground foreground;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.labelSmall?.copyWith(
      color: foreground.secondary,
      shadows: foreground.textShadow,
    );
    return Row(
      children: <Widget>[
        Expanded(
          child: Wrap(
            spacing: UiSpacing.sm,
            runSpacing: UiSpacing.xs,
            children: <Widget>[
              for (final item in items)
                Text(
                  item,
                  style: style,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ),
        ),
        if (trailing != null)
          Flexible(
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: trailing,
            ),
          ),
      ],
    );
  }
}

/// 小提示胶囊（降级/缺段/角标）。
class HintPill extends StatelessWidget {
  const HintPill({
    required this.text,
    required this.foreground,
    super.key,
    this.icon = Icons.info_outline,
    this.background,
    this.foregroundColor,
  });

  final String text;
  final UiForeground foreground;
  final IconData icon;
  final Color? background;
  final Color? foregroundColor;

  @override
  Widget build(BuildContext context) {
    final color = foregroundColor ?? foreground.primary;
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: UiSpacing.sm,
        vertical: UiSpacing.xxs,
      ),
      decoration: BoxDecoration(
        color: background ?? foreground.frostColor,
        borderRadius: BorderRadius.circular(UiRadius.pill),
        border: Border.all(color: foreground.dividerColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 12, color: color),
          const SizedBox(width: UiSpacing.xs),
          // Flexible 是必须的：字号放大到 1.7x 以上时，Text 的自然宽度会超过胶囊可用宽度，
          // Row 会直接溢出（U-06 分档策略不管这个，属于布局约束问题）。
          Flexible(
            child: Text(
              text,
              style: theme.textTheme.labelSmall?.copyWith(
                color: color,
                shadows: foreground.textShadow,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

/// 「预报缺段」等空态文案。
class InlineEmpty extends StatelessWidget {
  const InlineEmpty({
    this.text = UiStrings.forecastMissing,
    required this.foreground,
    super.key,
  });

  final String text;
  final UiForeground foreground;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: UiSpacing.lg),
      child: Center(
        child: Text(
          text,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: foreground.secondary,
          ),
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}
