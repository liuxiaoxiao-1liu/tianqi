// 降级角标（C-08 / §5.2）：可见但克制，不弹窗。
import '../material.dart';
import '../strings.dart';
import '../theme/tokens.dart';
import 'section_title.dart';

/// 顶部的降级提示：把 ViewData.degradedNotes 与后台错误聚合成一个小胶囊。
class DegradedBadge extends StatelessWidget {
  const DegradedBadge({
    required this.foreground,
    super.key,
    this.notes = const <String>[],
    this.errorText,
    this.onRetry,
  });

  final UiForeground foreground;
  final List<String> notes;

  /// C-08 `classifyError(...).badgeText` 的短文案。
  final String? errorText;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final labels = <String>[
      ...notes,
      if (errorText != null && errorText!.isNotEmpty) errorText!,
    ];
    if (labels.isEmpty) return const SizedBox.shrink();

    final first = labels.first;
    final extra = labels.length - 1;
    final text = extra > 0 ? '$first · $extra' : first;
    final pill = HintPill(
      text: text,
      foreground: foreground,
      icon: Icons.warning,
      background: foreground.frostColor,
    );

    return Semantics(
      label: labels.join('，'),
      button: onRetry != null,
      // 子节点已有可见文字：不排除会被 TalkBack 连读两遍（E-05）。
      excludeSemantics: true,
      child: Tooltip(
        message: labels.join('\n'),
        child: onRetry == null
            ? pill
            : InkWell(
                onTap: onRetry,
                borderRadius: BorderRadius.circular(UiRadius.pill),
                child: pill,
              ),
      ),
    );
  }
}

/// 有旧数据但刷新失败时的顶部重试入口（PageState.showRetry）。
class RetryBanner extends StatelessWidget {
  const RetryBanner({
    required this.foreground,
    required this.onRetry,
    super.key,
    this.text = UiStrings.retryBanner,
  });

  final UiForeground foreground;
  final VoidCallback onRetry;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onRetry,
        borderRadius: BorderRadius.circular(UiRadius.md),
        child: Container(
          constraints: const BoxConstraints(minHeight: kMinTouchTarget),
          padding: const EdgeInsets.symmetric(
            horizontal: UiSpacing.md,
            vertical: UiSpacing.sm,
          ),
          decoration: BoxDecoration(
            color: foreground.frostColor,
            borderRadius: BorderRadius.circular(UiRadius.md),
            border: Border.all(color: foreground.dividerColor),
          ),
          child: Row(
            children: <Widget>[
              Icon(Icons.refresh, size: 16, color: foreground.primary),
              const SizedBox(width: UiSpacing.sm),
              Expanded(
                child: Text(
                  text,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: foreground.primary,
                    shadows: foreground.textShadow,
                  ),
                ),
              ),
              Text(
                UiStrings.retry,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: foreground.primary,
                  fontWeight: FontWeight.w600,
                  shadows: foreground.textShadow,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
