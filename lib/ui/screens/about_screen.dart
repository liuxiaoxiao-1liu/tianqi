// 关于页（F13 / P2-10）：版本、数据来源署名、隐私说明、开源许可、更新日志、反馈渠道。
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import '../material.dart';
import '../strings.dart';
import '../theme/tokens.dart';
import '../widgets/legal_sections.dart';
import '../widgets/page_card.dart';
import '../widgets/scene_page_scaffold.dart';
import 'changelog_screen.dart';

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
              SizedBox(height: UiSpacing.xs),
              PrivacyEntryTile(),
            ],
          ),
          const SizedBox(height: UiSpacing.md),
          _AboutCard(
            children: <Widget>[
              ListTile(
                contentPadding: EdgeInsets.zero,
                minTileHeight: kMinTouchTarget,
                leading: const Icon(Icons.article_outlined),
                title: const Text(UiStrings.changelogTitle),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const ChangelogScreen(),
                  ),
                ),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                minTileHeight: kMinTouchTarget,
                leading: const Icon(Icons.description_outlined),
                title: const Text(UiStrings.licensesTitle),
                subtitle: const Text(UiStrings.licensesSubtitle),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => showLicensePage(
                  context: context,
                  applicationName: UiStrings.appTitle,
                  applicationVersion: UiStrings.appVersion,
                  applicationLegalese: '数据来源：和风天气 QWeather',
                ),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                minTileHeight: kMinTouchTarget,
                leading: const Icon(Icons.mail_outline),
                title: const Text(UiStrings.feedbackTitle),
                subtitle: const Text(UiStrings.feedbackSubtitle),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _feedback(context),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 反馈：有内置邮箱就复制，没有就明确告知走商店留言（不假装有渠道）。
void _feedback(BuildContext context) {
  final email = UiStrings.feedbackEmail;
  final messenger = ScaffoldMessenger.of(context);
  if (email.isEmpty) {
    messenger.showSnackBar(
      const SnackBar(content: Text(UiStrings.feedbackNoEmail)),
    );
    return;
  }
  Clipboard.setData(ClipboardData(text: email));
  messenger.showSnackBar(
    SnackBar(content: Text('${UiStrings.feedbackCopied}：$email')),
  );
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
