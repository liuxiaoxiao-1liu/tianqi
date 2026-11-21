// 隐私政策独立页（P0-3）：与设置页摘要、首启同意页共用 privacy_policy.dart 的内容。
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../material.dart';
import '../strings.dart';
import '../theme/tokens.dart';
import '../privacy_policy.dart';
import '../widgets/scene_page_scaffold.dart';
import '../widgets/surface.dart';
import '../../domain/models/legal_consent.dart';
import '../../state/providers.dart';

/// 隐私政策全文页。
class PrivacyScreen extends ConsumerWidget {
  const PrivacyScreen({super.key, this.showAppBar = true});

  /// 同意页里嵌入时不需要再套一层页面壳。
  final bool showAppBar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final consent = ref.watch(consentProvider);
    final body = ListView(
      padding: const EdgeInsets.fromLTRB(
        UiSpacing.lg,
        UiSpacing.lg,
        UiSpacing.lg,
        UiSpacing.xxl,
      ),
      children: <Widget>[
        Text(
          '${UiStrings.privacyPolicyUpdated}　${UiStrings.privacyPolicyVersion} $kPrivacyPolicyVersion',
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: UiSpacing.xs),
        Text(
          UiStrings.privacyPolicyEffective,
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: UiSpacing.md),
        for (final clause in kPrivacyPolicy) ...<Widget>[
          Padding(
            padding: const EdgeInsets.only(bottom: UiSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  clause.title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: UiSpacing.sm),
                SelectableText(
                  clause.body,
                  style: theme.textTheme.bodyMedium?.copyWith(height: 1.6),
                ),
                const SizedBox(height: UiSpacing.md),
                const Hairline(),
              ],
            ),
          ),
        ],
        const SizedBox(height: UiSpacing.md),
        Text(
          UiStrings.permissionNote,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        if (consent.isDecided) ...<Widget>[
          const SizedBox(height: UiSpacing.lg),
          Center(
            child: OutlinedButton(
              onPressed: () => _confirmRevoke(context, ref),
              child: const Text(UiStrings.consentRevoke),
            ),
          ),
          const SizedBox(height: UiSpacing.xs),
          Text(
            UiStrings.consentRevokeHint,
            textAlign: TextAlign.center,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );

    if (!showAppBar) return body;
    // useScene: false —— 首启同意前打开本页时，不能读天气状态（否则会先发请求）。
    return ScenePageScaffold(
      title: UiStrings.privacyPolicyTitle,
      surface: ScenePageSurface.paper,
      body: body,
      useScene: false,
    );
  }

  Future<void> _confirmRevoke(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text(UiStrings.consentRevokeTitle),
        content: const Text(UiStrings.consentRevokeBody),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text(UiStrings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text(UiStrings.confirm),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(consentProvider.notifier).revoke();
    if (!context.mounted) return;
    Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
  }
}
