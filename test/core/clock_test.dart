// 01) core —— Clock / FixedClock（R-5：一切「现在」由注入的时钟提供）。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/core/clock.dart';

void main() {
  group('FixedClock', () {
    test('返回构造时钉死的 epoch 秒', () {
      final clock = FixedClock(1794671100);
      expect(clock.now(), 1794671100);
    });

    test('set 覆盖当前时刻', () {
      final clock = FixedClock(0)..set(3600);
      expect(clock.now(), 3600);
    });

    test('advance 累加（可为负，模拟时钟回拨）', () {
      final clock = FixedClock(1000);
      clock.advance(60);
      expect(clock.now(), 1060);
      clock.advance(-120);
      expect(clock.now(), 940);
    });

    test('连续调用 now 不自行流逝（domain 不依赖真实时间）', () {
      final clock = FixedClock(42);
      expect(clock.now(), 42);
      expect(clock.now(), 42);
    });
  });

  group('SystemClock', () {
    test('返回当前 UTC epoch 秒（与系统时间相差 < 5s）', () {
      final expected = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final actual = const SystemClock().now();
      expect((actual - expected).abs(), lessThanOrEqualTo(5));
    });
  });
}
