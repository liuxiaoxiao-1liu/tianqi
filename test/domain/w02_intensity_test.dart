// W-02 强度派生（03 §W-02）。
//
// 断言：51/53/55、61/63/65、71/73/75、80、95/96/99；code % 10 == 0 → moderate。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/models/weather_kind.dart';
import 'package:tianqi/domain/weather/w01_wmo.dart';
import 'package:tianqi/domain/weather/w02_intensity.dart';

Intensity byCode(int code) => intensityOf(code, weatherKindOf(code));

void main() {
  group('W-02 毛毛雨 51/53/55', () {
    test('51 → light', () => expect(byCode(51), Intensity.light));
    test('53 → moderate', () => expect(byCode(53), Intensity.moderate));
    test('55 → heavy', () => expect(byCode(55), Intensity.heavy));
  });

  group('W-02 雨 61/63/65', () {
    test('61 → light', () => expect(byCode(61), Intensity.light));
    test('63 → moderate', () => expect(byCode(63), Intensity.moderate));
    test('65 → heavy', () => expect(byCode(65), Intensity.heavy));
  });

  group('W-02 雪 71/73/75', () {
    test('71 → light', () => expect(byCode(71), Intensity.light));
    test('73 → moderate', () => expect(byCode(73), Intensity.moderate));
    test('75 → heavy', () => expect(byCode(75), Intensity.heavy));
  });

  group('W-02 阵雨 80（个位 0 → 默认中）', () {
    test('80 → moderate', () => expect(byCode(80), Intensity.moderate));
    test('81 → light / 82 → moderate（个位 2 不在 1/3/5/7/9 规则内，回落 default）', () {
      expect(byCode(81), Intensity.light);
      expect(byCode(82), Intensity.moderate);
    });
  });

  group('W-02 雷 95/96/99', () {
    test('95 → moderate', () => expect(byCode(95), Intensity.moderate));
    test('96 → heavy（伴冰雹）', () => expect(byCode(96), Intensity.heavy));
    test('99 → heavy（伴冰雹）', () => expect(byCode(99), Intensity.heavy));
  });

  group('W-02 其它 kind → none', () {
    test('晴/阴/雾/未知 → none', () {
      expect(byCode(0), Intensity.none);
      expect(byCode(3), Intensity.none);
      expect(byCode(45), Intensity.none);
      expect(byCode(100), Intensity.none);
    });

    test('null code → none', () {
      expect(intensityOf(null, WeatherKind.rain), Intensity.none);
    });
  });

  group('W-02 intensityLabel', () {
    test('中雨 / 大雪 / 强阵雨 / 雷暴冰雹', () {
      expect(intensityLabel(WeatherKind.rain, Intensity.moderate), '中雨');
      expect(intensityLabel(WeatherKind.snow, Intensity.heavy), '大雪');
      expect(intensityLabel(WeatherKind.showers, Intensity.heavy), '强阵雨');
      expect(intensityLabel(WeatherKind.thunder, Intensity.heavy), '雷暴冰雹');
      expect(intensityLabel(WeatherKind.thunder, Intensity.moderate), '雷阵雨');
    });

    test('非降水类回落到 kind.label', () {
      expect(intensityLabel(WeatherKind.clear, Intensity.none), '晴');
      expect(intensityLabel(WeatherKind.fog, Intensity.none), '雾');
    });
  });
}
