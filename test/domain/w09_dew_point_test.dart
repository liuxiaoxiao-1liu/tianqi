// W-09 露点（Magnus，03 §W-09）。
//
// 断言：T=20/RH=50 → ≈9.26（±0.1）；RH=100 → ≈T（±0.1）；RH=1 / -40 / 60；
// 湿度钳到 [1,100]（ln(0) 会 -inf）；输出钳到 [-80,60]。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/weather/w09_dew_point.dart';

void main() {
  group('W-09 手册给的点', () {
    test('T=20 / RH=50 → 9.255（≈9.26，±0.1）', () {
      expect(dewPointMagnus(20, 50), closeTo(9.26, 0.1));
    });

    test('RH=100 → Td ≈ T（±0.1）', () {
      for (final t in [-10.0, 0.0, 20.0, 35.0]) {
        expect(dewPointMagnus(t, 100), closeTo(t, 0.1), reason: 'T=$t');
      }
    });
  });

  group('W-09 湿度边界', () {
    test('RH=1 不产生 -inf/NaN', () {
      final td = dewPointMagnus(20, 1);
      expect(td.isFinite, isTrue);
      expect(td, closeTo(-38.016, 0.01));
    });

    test('RH=0 被钳到 1（ln(0) 保护）', () {
      expect(dewPointMagnus(20, 0), dewPointMagnus(20, 1));
      expect(dewPointMagnus(20, 0).isFinite, isTrue);
    });

    test('RH>100 被钳到 100', () {
      expect(dewPointMagnus(20, 130), dewPointMagnus(20, 100));
    });

    test('RH 越高露点越接近气温（单调性）', () {
      final a = dewPointMagnus(20, 30);
      final b = dewPointMagnus(20, 60);
      final c = dewPointMagnus(20, 95);
      expect(a, lessThan(b));
      expect(b, lessThan(c));
      expect(c, lessThan(20));
    });
  });

  group('W-09 温度边界与钳制', () {
    test('T=-40 输出有限值且落在 [-80,60]', () {
      final td = dewPointMagnus(-40, 50);
      expect(td.isFinite, isTrue);
      expect(td, inInclusiveRange(-80, 60));
      expect(td, closeTo(-46.463, 0.01));
    });

    test('T=60 输出有限值', () {
      final td = dewPointMagnus(60, 50);
      expect(td, inInclusiveRange(-80, 60));
      expect(td, closeTo(45.828, 0.01));
    });

    test('极端低温触发下限钳制 -80', () {
      expect(dewPointMagnus(-80, 1), -80);
    });

    test('极端高温触发上限钳制 60', () {
      expect(dewPointMagnus(100, 100), 60);
    });
  });
}
