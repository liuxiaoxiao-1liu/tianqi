// 主屏错误页（C-09 FATAL）：无缓存且预报失败时的错误页 + 重试按钮。
import '../material.dart';
import '../strings.dart';
import '../theme/tokens.dart';
import '../../core/result.dart';
import '../../domain/policy/c08_error.dart';

/// FATAL 错误页。错误文案统一走 C-08 `classifyError`，不在 UI 里另造词。
class FatalErrorView extends StatelessWidget {
  const FatalErrorView({
    required this.foreground,
    required this.onRetry,
    super.key,
    this.error,
    this.isRetrying = false,
  });

  final UiForeground foreground;
  final VoidCallback onRetry;
  final AppError? error;
  final bool isRetrying;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final classification = error == null ? null : classifyError(error!);
    final detail = classification?.userMessage ?? UiStrings.fatalBody;

    return Semantics(
      container: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: UiSpacing.lg,
          vertical: UiSpacing.xxl,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(Icons.error_outline, size: 40, color: foreground.secondary),
            const SizedBox(height: UiSpacing.lg),
            Text(
              UiStrings.fatalTitle,
              style: theme.textTheme.titleLarge?.copyWith(
                color: foreground.primary,
                fontWeight: FontWeight.w600,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: UiSpacing.sm),
            Text(
              detail,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: foreground.secondary,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: UiSpacing.xl),
            SizedBox(
              height: kMinTouchTarget,
              child: FilledButton.icon(
                onPressed: isRetrying ? null : onRetry,
                icon: isRetrying
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh, size: 18),
                label: Text(
                  isRetrying ? UiStrings.fetchingWeather : UiStrings.retry,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
