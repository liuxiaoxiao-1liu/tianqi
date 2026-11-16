// 01) core —— Result 的 fold / map / mapError（仓库层不抛异常的唯一载体）。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/core/result.dart';

void main() {
  const error = AppError(kind: ErrorKind.timeout, message: 'slow', statusCode: 408);

  group('Result 基本判定', () {
    test('Ok.isOk/isErr/valueOrNull/errorOrNull', () {
      const ok = Ok<int>(7);
      expect(ok.isOk, isTrue);
      expect(ok.isErr, isFalse);
      expect(ok.valueOrNull, 7);
      expect(ok.errorOrNull, isNull);
    });

    test('Err.isOk/isErr/valueOrNull/errorOrNull', () {
      const err = Err<int>(error);
      expect(err.isOk, isFalse);
      expect(err.isErr, isTrue);
      expect(err.valueOrNull, isNull);
      expect(err.errorOrNull?.kind, ErrorKind.timeout);
    });
  });

  group('Result.fold', () {
    test('Ok 走 onOk 分支并拿到值', () {
      const ok = Ok<String>('杭');
      final out = ok.fold((v) => 'ok:$v', (e) => 'err:${e.kind.name}');
      expect(out, 'ok:杭');
    });

    test('Err 走 onErr 分支并拿到 AppError', () {
      const err = Err<String>(error);
      final out = err.fold((v) => 'ok:$v', (e) => 'err:${e.kind.name}/${e.statusCode}');
      expect(out, 'err:timeout/408');
    });
  });

  group('Result.map', () {
    test('Ok.map 变换值并保持 Ok', () {
      const ok = Ok<int>(2);
      final mapped = ok.map((v) => v * 3);
      expect(mapped, isA<Ok<int>>());
      expect(mapped.valueOrNull, 6);
    });

    test('Err.map 原样传递错误（不调用映射函数）', () {
      const err = Err<int>(error);
      var called = false;
      final mapped = err.map((v) {
        called = true;
        return v;
      });
      expect(called, isFalse);
      expect(mapped.isErr, isTrue);
      expect(mapped.errorOrNull?.kind, ErrorKind.timeout);
    });

    test('map 可改变类型参数', () {
      const ok = Ok<int>(5);
      final Result<String> mapped = ok.map((v) => 'v=$v');
      expect(mapped.valueOrNull, 'v=5');
    });
  });

  group('Result.mapError', () {
    test('Err.mapError 替换错误种类，其余字段保留', () {
      const err = Err<int>(error);
      final mapped = err.mapError((e) => e.copyWith(kind: ErrorKind.offline, message: 'gone'));
      expect(mapped.errorOrNull?.kind, ErrorKind.offline);
      expect(mapped.errorOrNull?.message, 'gone');
      expect(mapped.errorOrNull?.statusCode, 408);
    });

    test('Ok.mapError 不做任何事', () {
      const ok = Ok<int>(1);
      final mapped = ok.mapError((e) => e.copyWith(kind: ErrorKind.offline));
      expect(mapped.valueOrNull, 1);
    });
  });

  group('AppError', () {
    test('copyWith 只改 kind/message，statusCode 与 retryAfter 保留', () {
      const e = AppError(
        kind: ErrorKind.rateLimited,
        message: '429',
        statusCode: 429,
        retryAfterSeconds: 30,
      );
      final next = e.copyWith(kind: ErrorKind.serverError);
      expect(next.kind, ErrorKind.serverError);
      expect(next.message, '429');
      expect(next.statusCode, 429);
      expect(next.retryAfterSeconds, 30);
    });

    test('toString 含种类与状态码', () {
      expect(error.toString(), contains('timeout'));
      expect(error.toString(), contains('408'));
    });
  });
}
