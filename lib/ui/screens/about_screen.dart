// 关于页（F13）：版本、数据来源署名（和风天气《注明来源》条款，带链接）、隐私说明、算法版本。
import '../material.dart';
import '../strings.dart';
import '../theme/tokens.dart';
import '../widgets/legal_sections.dart';
import '../widgets/page_card.dart';
import '../widgets/scene_page_scaffold.dart';

/// 关于页。
class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ScenePageScaffold(
      title: UiStrings.aboutTitle,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          UiSpacing.lg,
          UiSpacing.xl,
          UiSpacing.lg,
          UiSpacing.xxl,
        ),
        children: <Widget>[
          Center(
            child: Column(
              children: <Widget>[
                Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(UiRadius.lg),
                  ),
                  child: Icon(
                    Icons.cloud,
                    size: 40,
                    color: theme.colorScheme.primary,
                  ),
                ),
                const SizedBox(height: UiSpacing.md),
                Text(
                  UiStrings.appTitle,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: UiSpacing.xs),
                Text(
                  '${UiStrings.version} ${UiStrings.appVersion}',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                Text(
                  UiStrings.algorithmVersion,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: UiSpacing.xl),
          _AboutCard(
            children: const <Widget>[
              DataSourceSection(),
              SizedBox(height: UiSpacing.md),
              Divider(height: 1),
              SizedBox(height: UiSpacing.md),
              PrivacySection(),
            ],
          ),
        ],
      ),
    );
  }
}

class _AboutCard extends StatelessWidget {
  const _AboutCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return PageCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }
}
