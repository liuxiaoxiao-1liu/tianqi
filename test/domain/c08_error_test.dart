// C-08 错误分类矩阵（04 §C-08）。
//
// 断言：每行的判定与动作；复合错误以最后一次为准。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/core/result.dart';
import 'package:tianqi/domain/policy/c08_error.dart';

void main() {
  group('C-08 七类判定与动作', () {
    test('offline → 网络不可用 / 恢复后自动刷 / 不可重试', () {
      final c = classifyError(const AppError(kind: ErrorKind.offline));
      expect(c.kind, ErrorKind.offline);
      expect(c.userMessage, '网络不可用');
      expect(c.action, ErrorAction.autoRefresh);
      expect(c.retryable, isFalse);
      expect(c.badgeText, '网络不可用');
    });

    test('timeout → 网络较慢 / 重试按钮 / 可重试', () {
      final c = classifyError(const AppError(kind: ErrorKind.timeout));
      expect(c.userMessage, '网络较慢');
      expect(c.action, ErrorAction.showRetry);
      expect(c.retryable, isTrue);
    });

    test('429 → 自动退避 / 可重试', () {
      final c = classifyError(const AppError(kind: ErrorKind.rateLimited, statusCode: 429));
      expect(c.userMessage, '请求过于频繁，稍后自动重试');
      expect(c.action, ErrorAction.backoff);
      expect(c.retryable, isTrue);
      expect(c.badgeText, '更新频率已降低');
    });

    test('5xx → 服务暂时不可用 / 重试按钮 / 可重试', () {
      final c = classifyError(const AppError(kind: ErrorKind.serverError, statusCode: 503));
      expect(c.userMessage, '服务暂时不可用');
      expect(c.action, ErrorAction.showRetry);
      expect(c.retryable, isTrue);
    });

    test('400/403/404 → 静默上报 / 不可重试', () {
      for (final code in [400, 403, 404]) {
        final c = classifyError(AppError(kind: ErrorKind.badRequest, statusCode: code));
        expect(c.userMessage, '请求有误');
        expect(c.action, ErrorAction.silent);
        expect(c.retryable, isFalse);
      }
    });

    test('解码失败 / T-03 Invalid → 清缓存后重试 1 次', () {
      final c = classifyError(const AppError(kind: ErrorKind.decodeError));
      expect(c.userMessage, '数据异常');
      expect(c.action, ErrorAction.clearCacheAndRetry);
      expect(c.retryable, isTrue);
    });

    test('定位权限拒绝 → 引导手动选城市', () {
      final c = classifyError(const AppError(kind: ErrorKind.permissionDenied));
      expect(c.userMessage, '未获得定位权限');
      expect(c.action, ErrorAction.pickCityManually);
      expect(c.retryable, isFalse);
    });

    test('unknown → 兜底提示 + 重试', () {
      final c = classifyError(const AppError(kind: ErrorKind.unknown));
      expect(c.userMessage, '出错了');
      expect(c.action, ErrorAction.showRetry);
      expect(c.retryable, isTrue);
    });

    test('每类都有非空角标文案', () {
      for (final kind in ErrorKind.values) {
        expect(classifyError(AppError(kind: kind)).badgeText, isNotEmpty, reason: kind.name);
      }
    });
  });

  group('C-08 复合错误', () {
    test('超时后重试又 429 → 以最后一次（429）为准', () {
      final last = lastErrorOf(const [
        AppError(kind: ErrorKind.timeout),
        AppError(kind: ErrorKind.rateLimited, statusCode: 429),
      ]);
      expect(last.kind, ErrorKind.rateLimited);
      expect(classifyError(last).action, ErrorAction.backoff);
    });

    test('空列表 → unknown 兜底', () {
      expect(lastErrorOf(const []).kind, ErrorKind.unknown);
    });

    test('单个错误原样返回', () {
      const e = AppError(kind: ErrorKind.serverError, statusCode: 500);
      expect(lastErrorOf(const [e]).statusCode, 500);
    });
  });
}
