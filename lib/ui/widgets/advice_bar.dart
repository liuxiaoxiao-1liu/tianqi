// 主屏区块：建议条（W-16）。空列表显示「天气平稳」。
import '../material.dart';
import '../strings.dart';
import '../theme/tokens.dart';
import 'glass_card.dart';
import 'section_title.dart';

/// 今日建议。每条一行，最多显示全部（条数由 W-16 控制）。
class AdviceBar extends StatelessWidget {
  const AdviceBar({required this.advice, required this.foreground, super.key});

  final List<String> advice;
  final UiForeground foreground;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = advice.isEmpty
        ? const <String>[UiStrings.stableWeather]
        : advice;
    return GlassCard(
      variant: GlassVariant.plain,
      foreground: foreground,
      semanticsLabel: '${UiStrings.semanticsAdvice}，${items.join('，')}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SectionTitle(title: UiStrings.adviceTitle, foreground: foreground),
          const SizedBox(height: UiSpacing.sm),
          for (var i = 0; i < items.length; i++)
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : UiSpacing.xs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(Icons.light_mode, size: 14, color: foreground.primary),
                  const SizedBox(width: UiSpacing.sm),
                  Expanded(
                    child: Text(
                      items[i],
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: foreground.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
