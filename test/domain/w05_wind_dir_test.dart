// W-05 风向 → 方位名与箭头旋转（03 §W-05）。
//
// 断言：0/90/180/270、11.24（归北）、11.25（归北东北）、359.9、null；负角度归一。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/weather/w05_wind_dir.dart';

void main() {
  group('W-05 十六方位', () {
    test('0° → 北', () => expect(windDirectionOf(0).label, '北'));
    test('90° → 东', () => expect(windDirectionOf(90).label, '东'));
    test('180° → 南', () => expect(windDirectionOf(180).label, '南'));
    test('270° → 西', () => expect(windDirectionOf(270).label, '西'));

    test('11.24° → 北（未到半档）', () {
      expect(windDirectionOf(11.24).label, '北');
    });

    test('11.25° → 北东北（正好半档，四舍五入向上）', () {
      expect(windDirectionOf(11.25).label, '北东北');
    });

    test('359.9° → 北（跨零归一）', () {
      expect(windDirectionOf(359.9).label, '北');
    });

    test('45° → 东北、135° → 东南、225° → 西南、315° → 西北', () {
      expect(windDirectionOf(45).label, '东北');
      expect(windDirectionOf(135).label, '东南');
      expect(windDirectionOf(225).label, '西南');
      expect(windDirectionOf(315).label, '西北');
    });

    test('16 个方位全覆盖（每档 22.5°）', () {
      const expected = [
        '北', '北东北', '东北', '东东北', '东', '东东南', '东南', '南东南',
        '南', '南西南', '西南', '西西南', '西', '西西北', '西北', '北西北',
      ];
      expect(kAzimuth16Zh, expected);
      for (var i = 0; i < 16; i++) {
        expect(windDirectionOf(i * 22.5).label, expected[i], reason: 'idx=$i');
      }
    });
  });

  group('W-05 箭头（来向 → 去向）', () {
    test('0° 来向 → 箭头 180°', () {
      expect(windDirectionOf(0).arrowRotationDeg, 180);
    });

    test('90° → 270°，270° → 90°', () {
      expect(windDirectionOf(90).arrowRotationDeg, 270);
      expect(windDirectionOf(270).arrowRotationDeg, 90);
    });

    test('北风箭头落在 [0,360)', () {
      for (var d = 0; d < 360; d += 7) {
        final r = windDirectionOf(d.toDouble()).arrowRotationDeg!;
        expect(r, greaterThanOrEqualTo(0));
        expect(r, lessThan(360));
      }
    });
  });

  group('W-05 边界', () {
    test('null / NaN / Infinity → 「—」且不绘制箭头', () {
      for (final v in [null, double.nan, double.infinity]) {
        final d = windDirectionOf(v);
        expect(d.label, '—');
        expect(d.arrowRotationDeg, isNull);
      }
    });

    test('负角度归一：-90° 等价 270°（西）', () {
      expect(windDirectionOf(-90).label, '西');
      expect(windDirectionOf(-90).arrowRotationDeg, windDirectionOf(270).arrowRotationDeg);
    });

    test('> 360° 归一：450° 等价 90°（东）', () {
      expect(windDirectionOf(450).label, '东');
    });

    test('windLabel 拼「风」文案', () {
      expect(windLabel(90), '东风');
      expect(windLabel(null), '—风');
    });
  });
}
