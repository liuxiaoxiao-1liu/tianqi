// C-04 请求去重（single-flight，04 §C-04）。
//
// 断言：并发 3 次 → 底层 1 次；失败后 map 空；成功后 map 空；同步抛异常也清理。
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/data/repository/single_flight.dart';

void main() {
  group('C-04 并发去重', () {
    test('并发 3 次 → 底层 fetch 只调 1 次，三个调用拿到同一个结果', () async {
      final flight = SingleFlight();
      var calls = 0;
      final completer = Completer<int>();

      Future<int> fetch() {
        calls++;
        return completer.future;
      }

      final f1 = flight.run('k', fetch);
      final f2 = flight.run('k', fetch);
      final f3 = flight.run('k', fetch);

      expect(calls, 1);
      expect(flight.inflightCount, 1);
      expect(flight.isInflight('k'), isTrue);

      completer.complete(42);
      expect(await Future.wait([f1, f2, f3]), [42, 42, 42]);
      expect(calls, 1);
    });

    test('不同 key 不共享（各自发一次）', () async {
      final flight = SingleFlight();
      var calls = 0;
      await Future.wait([
        flight.run('a', () async {
          calls++;
          return 1;
        }),
        flight.run('b', () async {
          calls++;
          return 2;
        }),
      ]);
      expect(calls, 2);
    });

    test('成功后 map 清空（同一 key 可再次发起）', () async {
      final flight = SingleFlight();
      await flight.run('k', () async => 1);
      expect(flight.inflightCount, 0);
      expect(flight.isInflight('k'), isFalse);

      var calls = 0;
      await flight.run('k', () async {
        calls++;
        return 2;
      });
      expect(calls, 1);
    });
  });

  group('C-04 失败清理', () {
    test('底层 Future 失败 → 错误传出，map 清空', () async {
      final flight = SingleFlight();
      await expectLater(
        flight.run<int>('k', () async => throw StateError('boom')),
        throwsStateError,
      );
      expect(flight.inflightCount, 0);
      expect(flight.isInflight('k'), isFalse);
    });

    test('fetch 同步抛异常 → 返回 Future.error，且不占用 key', () async {
      final flight = SingleFlight();
      await expectLater(
        flight.run<int>('sync', () => throw StateError('sync-boom')),
        throwsStateError,
      );
      expect(flight.inflightCount, 0);
    });

    test('失败后同一 key 可以重新发起', () async {
      final flight = SingleFlight();
      await expectLater(flight.run<int>('k', () async => throw StateError('x')), throwsStateError);
      final v = await flight.run('k', () async => 7);
      expect(v, 7);
    });

    test('clear() 清空在途表', () async {
      final flight = SingleFlight();
      final completer = Completer<int>();
      unawaited(flight.run('k', () => completer.future));
      expect(flight.inflightCount, 1);
      flight.clear();
      expect(flight.inflightCount, 0);
      completer.complete(1);
    });

    test('并发中的 Future 完成顺序不影响复用（返回同一 Future 的 then）', () async {
      final flight = SingleFlight();
      final completer = Completer<String>();
      final a = flight.run('k', () => completer.future);
      final b = flight.run('k', () => completer.future);
      completer.complete('v');
      expect(await a, 'v');
      expect(await b, 'v');
    });
  });
}
