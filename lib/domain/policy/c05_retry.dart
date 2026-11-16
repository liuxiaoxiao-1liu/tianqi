import '../../core/random.dart';
import '../../core/result.dart';

/// 一次重试决策。
class RetryDecision {
  const RetryDecision({
    required this.shouldRetry,
    this.delayMs = 0,
    this.giveUpReason,
  });

  final bool shouldRetry;
  final int delayMs;
  final String? giveUpReason;

  static const RetryDecision giveUp = RetryDecision(
    shouldRetry: false,
    giveUpReason: 'max_attempts',
  );
}

/// C-05 重试与退避（equal-jitter）。
///
/// ```
/// d_n     = min(8000ms, 500ms * 2^n)
/// sleep_n = d_n/2 + U(0, d_n/2)
/// 最多 3 次（n = 0,1,2）
/// 429：sleep = max(Retry-After, d_n)
/// ```
/// 为什么用 equal-jitter：多设备同时失败时，固定退避会让请求在同一时刻齐涌，二次打垮服务。
class RetryPolicy {
  RetryPolicy({
    RandomProvider? random,
    this.maxAttempts = 3,
    this.baseMs = 500,
    this.maxDelayMs = 8000,
  }) : _random = random ?? SeededRandomProvider();

  final RandomProvider _random;
  final int maxAttempts;
  final int baseMs;
  final int maxDelayMs;

  /// 可重试：timeout / offline(SocketException) / 429 / 5xx / 解码失败。
  /// 不可重试：400/401/403/404（除 429）、权限拒绝。
  static bool isRetryable(AppError error) {
    switch (error.kind) {
      case ErrorKind.timeout:
      case ErrorKind.offline:
      case ErrorKind.rateLimited:
      case ErrorKind.serverError:
      case ErrorKind.decodeError:
        return true;
      case ErrorKind.badRequest:
      case ErrorKind.permissionDenied:
      case ErrorKind.configMissing:
      case ErrorKind.unknown:
        return false;
    }
  }

  /// [attempt] 是**已经尝试过的次数**（1 表示刚刚第一发失败）。
  RetryDecision decide(AppError error, {required int attempt}) {
    if (!isRetryable(error)) {
      return RetryDecision(
        shouldRetry: false,
        giveUpReason: 'not_retryable:${error.kind.name}',
      );
    }
    if (attempt >= maxAttempts) {
      return RetryDecision.giveUp;
    }

    final n = attempt - 1; // 第一次失败 → n=0
    final d = _backoffMs(n);

    var delay = d ~/ 2 + (_random.next() * (d ~/ 2)).floor();

    if (error.kind == ErrorKind.rateLimited) {
      final retryAfter = error.retryAfterSeconds;
      if (retryAfter != null && retryAfter > 0) {
        // 极端 Retry-After（>120s）→ 放弃并降级，不把用户卡在无限等待里。
        if (retryAfter > 120) {
          return const RetryDecision(
            shouldRetry: false,
            giveUpReason: 'retry_after_too_long',
          );
        }
        delay = retryAfter * 1000 > d ? retryAfter * 1000 : d;
      }
    }
    return RetryDecision(shouldRetry: true, delayMs: delay);
  }

  int _backoffMs(int n) {
    final raw = baseMs * (1 << n);
    return raw > maxDelayMs ? maxDelayMs : raw;
  }
}
