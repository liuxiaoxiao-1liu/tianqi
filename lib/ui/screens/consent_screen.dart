// 首启隐私同意页（P0-4）。
//
// 关键约束：这一页**不能**依赖 weatherStateProvider —— 一旦依赖就会在主屏之前
// 触发定位与网络请求，等于「先收集、后同意」。所以这里只用裸 Scaffold。
import 'package:flutter/services.dart' show SystemNavigator;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../material.dart';
import '../strings.dart';
import '../theme/tokens.dart';
import '../../domain/models/legal_consent.dart';
import '../../state/providers.dart';
import 'privacy_screen.dart';

/// 首启同意页。
class ConsentScreen extends ConsumerWidget {
  const ConsentScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[
              theme.scaffoldBackgroundColor,
              scheme.primary.withValues(alpha: 0.06),
            ],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: <Widget>[
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(
                    UiSpacing.xl,
                    UiSpacing.xl,
                    UiSpacing.xl,
                    UiSpacing.lg,
                  ),
                  children: <Widget>[
                    Center(
                      child: Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          color: scheme.primary.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(UiRadius.lg),
                        ),
                        child: Icon(
                          Icons.cloud_outlined,
                          size: 36,
                          color: scheme.primary,
                        ),
                      ),
                    ),
                    const SizedBox(height: UiSpacing.lg),
                    Text(
                      UiStrings.consentTitle,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: UiSpacing.sm),
                    Text(
                      UiStrings.consentIntro,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                        height: 1.6,
                      ),
                    ),
                    const SizedBox(height: UiSpacing.xl),
                    Text(
                      UiStrings.consentPointsTitle,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: UiSpacing.sm),
                    ..._points(theme),
                    const SizedBox(height: UiSpacing.md),
                    Center(
                      child: TextButton.icon(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const PrivacyScreen(),
                          ),
                        ),
                        icon: const Icon(Icons.privacy_tip_outlined, size: 18),
                        label: const Text(UiStrings.consentMore),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  UiSpacing.xl,
                  0,
                  UiSpacing.xl,
                  UiSpacing.lg,
                ),
                child: Column(
                  children: <Widget>[
                    SizedBox(
                      width: double.infinity,
                      height: kMinTouchTarget + 4,
                      child: FilledButton(
                        onPressed: () => ref
                            .read(consentProvider.notifier)
                            .decide(ConsentStatus.full),
                        child: const Text(UiStrings.consentAgree),
                      ),
                    ),
                    const SizedBox(height: UiSpacing.sm),
                    SizedBox(
                      width: double.infinity,
                      height: kMinTouchTarget,
                      child: OutlinedButton(
                        onPressed: () => ref
                            .read(consentProvider.notifier)
                            .decide(ConsentStatus.browseOnly),
                        child: const Text(UiStrings.consentBrowseOnly),
                      ),
                    ),
                    const SizedBox(height: UiSpacing.sm),
                    TextButton(
                      onPressed: () => SystemNavigator.pop(),
                      child: const Text(UiStrings.consentDecline),
                    ),
                    const SizedBox(height: UiSpacing.xs),
                    Text(
                      UiStrings.consentLegalNote,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _points(ThemeData theme) {
    final items = <String>[
      UiStrings.consentPointLocation,
      UiStrings.consentPointData,
      UiStrings.consentPointCamera,
    ];
    return <Widget>[
      for (final text in items)
        Padding(
          padding: const EdgeInsets.only(bottom: UiSpacing.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Icon(
                  Icons.check_circle_outline,
                  size: 18,
                  color: theme.colorScheme.primary,
                ),
              ),
              const SizedBox(width: UiSpacing.sm),
              Expanded(
                child: Text(
                  text,
                  style: theme.textTheme.bodySmall?.copyWith(height: 1.6),
                ),
              ),
            ],
          ),
        ),
    ];
  }
}
