// W-04 昼夜判定与太阳高度角（03 §W-04）。
//
// 断言：春分北纬 40° 正午 E≈50°（±3°）；夜间 E < -0.833；极圈 6 月/12 月；
// 接口 is_day 与太阳高度角冲突时，|E| > 2° 以几何为准。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/weather/w04_sun.dart';

// 2026-03-20 12:00 +08（春分）
const int kEquinoxNoon = 1773979200;
// 2026-03-20 00:00 +08
const int kEquinoxMidnight = 1773936000;
// 2026-06-21 00:00 UTC（北极圈 6 月）
const int kJunePolar = 1781956800;
// 2026-12-21 12:00 UTC（北极圈 12 月）
const int kDecPolar = 1797847200;

void main() {
  const sun = SolarCalculator();

  group('W-04 春分北纬 40°', () {
    test('正午 E ≈ 50°（±3°）', () {
      final e = sun.elevationDeg(kEquinoxNoon, 40, 116.4);
      expect(e, closeTo(50.0, 3.0));
    });

    test('午夜 E < -0.833°（夜间）', () {
      final e = sun.elevationDeg(kEquinoxMidnight, 40, 116.4);
      expect(e, lessThan(-0.833));
    });

    test('position()：正午判为白天，午夜判为黑夜', () {
      expect(sun.position(kEquinoxNoon, 40, 116.4).isDay, isTrue);
      expect(sun.position(kEquinoxMidnight, 40, 116.4).isDay, isFalse);
    });

    test('纬度符号对称：南纬 40° 春分正午也 ≈ 50°', () {
      final e = sun.elevationDeg(kEquinoxNoon, -40, 116.4);
      expect(e, closeTo(50.0, 3.0));
    });
  });

  group('W-04 极昼/极夜', () {
    test('北极圈内 6 月的「当地午夜」太阳仍在地平线以上（极昼）', () {
      // 78.2°N，2026-06-21 00:00 UTC（经度 25 时约当地 01:40）
      final e = sun.elevationDeg(kJunePolar, 78.2, 25);
      expect(e, greaterThan(-0.833));
      expect(sun.position(kJunePolar, 78.2, 25).isDay, isTrue);
    });

    test('北极圈内 12 月正午太阳仍在地平线以下（极夜）', () {
      final e = sun.elevationDeg(kDecPolar, 78.2, 15.6);
      expect(e, lessThan(-0.833));
      expect(sun.position(kDecPolar, 78.2, 15.6).isDay, isFalse);
    });

    test('lat = ±90 不产生 NaN', () {
      for (final lat in [90.0, -90.0]) {
        final e = sun.elevationDeg(kEquinoxNoon, lat, 0);
        expect(e.isNaN, isFalse);
        expect(e, inInclusiveRange(-90, 90));
      }
    });
  });

  group('W-04 与接口 is_day 交叉校验', () {
    test('|E| > 2° 且接口结论相反 → 以太阳高度角为准', () {
      final computed = sun.position(kEquinoxMidnight, 40, 116.4, apiIsDay: true);
      expect(computed.isDay, isFalse);
      expect(computed.elevationDeg, lessThan(-2));
    });

    test('|E| <= 2°（晨昏）时保留接口结论', () {
      // 春分 40°N，E ≈ -0.99°（|E| < 2）：接口说白天就按白天
      final t = kEquinoxNoon + 23100;
      final e = sun.elevationDeg(t, 40, 116.4);
      expect(e.abs(), lessThan(2));
      expect(sun.position(t, 40, 116.4, apiIsDay: true).isDay, isTrue);
      expect(sun.position(t, 40, 116.4, apiIsDay: false).isDay, isFalse);
    });

    test('接口 is_day 缺失（null）→ 用几何结论', () {
      expect(sun.position(kEquinoxNoon, 40, 116.4).isDay, isTrue);
      expect(sun.position(kEquinoxMidnight, 40, 116.4).isDay, isFalse);
    });

    test('接口与几何一致时原样返回', () {
      final p = sun.position(kEquinoxNoon, 40, 116.4, apiIsDay: true);
      expect(p.isDay, isTrue);
      expect(p.elevationDeg, closeTo(50, 3));
    });
  });
}
