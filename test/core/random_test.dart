// 01) core —— RandomProvider / FixedRandom（C-05 抖动可复现）。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/core/random.dart';

void main() {
  group('FixedRandom', () {
    test('按预设序列依次返回', () {
      final r = FixedRandom([0.0, 0.25, 0.5]);
      expect(r.next(), 0.0);
      expect(r.next(), 0.25);
      expect(r.next(), 0.5);
    });

    test('序列耗尽后循环（同一种子可重复回放）', () {
      final r = FixedRandom([0.1, 0.9]);
      expect(r.next(), 0.1);
      expect(r.next(), 0.9);
      expect(r.next(), 0.1);
    });

    test('空序列兜底返回 0.5（不会抛异常）', () {
      expect(FixedRandom(const []).next(), 0.5);
    });
  });

  group('SeededRandomProvider', () {
    test('同种子产生相同序列（重试抖动可复现）', () {
      final a = SeededRandomProvider(42);
      final b = SeededRandomProvider(42);
      for (var i = 0; i < 10; i++) {
        expect(a.next(), b.next());
      }
    });

    test('输出落在 [0,1)', () {
      final r = SeededRandomProvider(7);
      for (var i = 0; i < 100; i++) {
        final v = r.next();
        expect(v, greaterThanOrEqualTo(0.0));
        expect(v, lessThan(1.0));
      }
    });
  });
}
