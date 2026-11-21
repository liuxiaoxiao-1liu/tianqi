// 更新日志页（P2-10）。
import '../material.dart';
import '../strings.dart';
import '../theme/tokens.dart';
import '../changelog.dart';
import '../widgets/scene_page_scaffold.dart';
import '../widgets/surface.dart';

class ChangelogScreen extends StatelessWidget {
  const ChangelogScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ScenePageScaffold(
      title: UiStrings.changelogTitle,
      surface: ScenePageSurface.paper,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          UiSpacing.lg,
          UiSpacing.lg,
          UiSpacing.lg,
          UiSpacing.xxl,
        ),
        children: <Widget>[
          for (final entry in kChangelog) ...<Widget>[
            Padding(
              padding: const EdgeInsets.only(bottom: UiSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Text(
                        entry.version,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                      const SizedBox(width: UiSpacing.sm),
                      Text(
                        entry.date,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: UiSpacing.sm),
                  for (final item in entry.items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: UiSpacing.xs),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: SizedBox(
                              width: 4,
                              height: 4,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.onSurfaceVariant
                                      .withValues(alpha: 0.6),
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: UiSpacing.sm),
                          Expanded(
                            child: Text(
                              item,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                height: 1.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: UiSpacing.md),
                  const Hairline(),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
