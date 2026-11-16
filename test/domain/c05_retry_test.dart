// C-05 重试与退避（04 §C-05）。
//
// 断言：equal-jitter 抖动区间；3 次后停止；429 读 Retry-After；Retry-After > 120 放弃；
// 400/401/403/404 不重试。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/core/random.dart';
import 'package:tianqi/core/result.dart';
import 'package:tianqi/domain/policy/c05_retry.dart';

const AppError kTimeout = AppError(kind: ErrorKind.timeout);
const AppError kOffline = AppError(kind: ErrorKind.offline);
const AppError kServer = AppError(kind: ErrorKind.serverError, statusCode: 503);
const AppError kBad = AppError(kind: ErrorKind.badRequest, statusCode: 400);
const AppError kAuth = AppError(kind: ErrorKind.badRequest, statusCode: 401);
const AppError kDenied = AppError(kind: ErrorKind.permissionDenied);

void main() {
  group('C-05 可重试判定', () {
    test('timeout / offline / 429 / 5xx / 解码失败 可重试', () {
      for (final e in [
        kTimeout,
        kOffline,
        const AppError(kind: ErrorKind.rateLimited, statusCode: 429),
        kServer,
        const AppError(kind: ErrorKind.decodeError),
      ]) {
        expect(RetryPolicy.isRetryable(e), isTrue, reason: e.kind.name);
      }
    });

    test('400 / 401 / 权限拒绝 / 未知 不可重试', () {
      for (final e in [
        kBad,
        kAuth,
        const AppError(kind: ErrorKind.badRequest, statusCode: 403),
        const AppError(kind: ErrorKind.badRequest, statusCode: 404),
        kDenied,
        const AppError(kind: ErrorKind.unknown),
      ]) {
        expect(RetryPolicy.isRetryable(e), isFalse, reason: '${e.kind.name}/${e.statusCode}');
      }
    });

    test('400 不重试：decide 直接返回不重试', () {
      final p = RetryPolicy(random: FixedRandom([0.0]));
      final d = p.decide(kBad, attempt: 1);
      expect(d.shouldRetry, isFalse);
      expect(d.giveUpReason, contains('not_retryable'));
    });
  });

  group('C-05 equal-jitter 区间', () {
    test('attempt=1：d=500ms，随机 0 → 250ms；随机≈1 → 499ms', () {
      final low = RetryPolicy(random: FixedRandom([0.0])).decide(kTimeout, attempt: 1);
      final high = RetryPolicy(random: FixedRandom([0.9999])).decide(kTimeout, attempt: 1);
      expect(low.delayMs, 250);
      expect(high.delayMs, 499);
    });

    test('attempt=2：d=1000ms，区间 [500, 1000)', () {
      final low = RetryPolicy(random: FixedRandom([0.0])).decide(kTimeout, attempt: 2);
      final high = RetryPolicy(random: FixedRandom([0.9999])).decide(kTimeout, attempt: 2);
      expect(low.delayMs, 500);
      expect(high.delayMs, 999);
    });

    test('抖动永远落在 [d/2, d) 区间内（多组随机值）', () {
      for (final r in [0.0, 0.25, 0.5, 0.75, 0.99]) {
        final d = RetryPolicy(random: FixedRandom([r])).decide(kServer, attempt: 1);
        expect(d.delayMs, inInclusiveRange(250, 499));
      }
    });

    test('退避上限 8000ms：第 7 次（n=6）被压到 8000 → [4000,8000)', () {
      final p = RetryPolicy(random: FixedRandom([0.0]), maxAttempts: 10);
      final low = p.decide(kTimeout, attempt: 7);
      final high = RetryPolicy(random: FixedRandom([0.9999]), maxAttempts: 10)
          .decide(kTimeout, attempt: 7);
      expect(low.delayMs, 4000);
      expect(high.delayMs, 7999);
    });
  });

  group('C-05 次数上限', () {
    test('最多 3 次：attempt 1/2 重试，attempt 3 放弃', () {
      final p = RetryPolicy(random: FixedRandom([0.0]));
      expect(p.decide(kTimeout, attempt: 1).shouldRetry, isTrue);
      expect(p.decide(kTimeout, attempt: 2).shouldRetry, isTrue);
      final third = p.decide(kTimeout, attempt: 3);
      expect(third.shouldRetry, isFalse);
      expect(third.giveUpReason, 'max_attempts');
      expect(p.decide(kTimeout, attempt: 4).shouldRetry, isFalse);
    });

    test('maxAttempts 可配置（1 → 第一次失败就放弃）', () {
      final p = RetryPolicy(random: FixedRandom([0.0]), maxAttempts: 1);
      expect(p.decide(kTimeout, attempt: 1).shouldRetry, isFalse);
    });
  });

  group('C-05 429 与 Retry-After', () {
    test('Retry-After=5s → 延迟 5000ms（大于退避 d）', () {
      const e = AppError(kind: ErrorKind.rateLimited, statusCode: 429, retryAfterSeconds: 5);
      final d = RetryPolicy(random: FixedRandom([0.0])).decide(e, attempt: 1);
      expect(d.shouldRetry, isTrue);
      expect(d.delayMs, 5000);
    });

    test('Retry-After=1s（1000ms）大于 d_n=500 → 取 1000（max(Retry-After, d_n)）', () {
      const e = AppError(kind: ErrorKind.rateLimited, statusCode: 429, retryAfterSeconds: 1);
      final d = RetryPolicy(random: FixedRandom([0.0])).decide(e, attempt: 1);
      expect(d.delayMs, 1000);
    });

    test('Retry-After 小于 d_n 时取 d_n（第 2 次 d_n=1000）', () {
      const e = AppError(kind: ErrorKind.rateLimited, statusCode: 429, retryAfterSeconds: 1);
      final d = RetryPolicy(random: FixedRandom([0.0])).decide(e, attempt: 2);
      expect(d.delayMs, 1000); // max(1000, 1000)
    });

    test('Retry-After 缺失 → 回落 d_n', () {
      const e = AppError(kind: ErrorKind.rateLimited, statusCode: 429);
      final d = RetryPolicy(random: FixedRandom([0.0])).decide(e, attempt: 1);
      expect(d.delayMs, 250);
    });

    test('Retry-After > 120s → 放弃并降级', () {
      const e = AppError(kind: ErrorKind.rateLimited, statusCode: 429, retryAfterSeconds: 121);
      final d = RetryPolicy(random: FixedRandom([0.0])).decide(e, attempt: 1);
      expect(d.shouldRetry, isFalse);
      expect(d.giveUpReason, 'retry_after_too_long');
    });

    test('Retry-After = 120s 仍可重试（右闭）', () {
      const e = AppError(kind: ErrorKind.rateLimited, statusCode: 429, retryAfterSeconds: 120);
      final d = RetryPolicy(random: FixedRandom([0.0])).decide(e, attempt: 1);
      expect(d.shouldRetry, isTrue);
      expect(d.delayMs, 120000);
    });
  });
}
