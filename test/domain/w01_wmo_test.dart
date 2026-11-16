// W-01 WMO 代码归一（03 §W-01）。
//
// 断言：表中每个区间的下界与上界都落到对应枚举；100 / -1 / null → unknown。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/models/weather_kind.dart';
import 'package:tianqi/domain/weather/w01_wmo.dart';

void main() {
  group('W-01 区间上下界', () {
    const table = <(int lo, int hi, WeatherKind kind)>[
      (95, 99, WeatherKind.thunder),
      (85, 86, WeatherKind.snowShowers),
      (80, 82, WeatherKind.showers),
      (71, 77, WeatherKind.snow),
      (66, 67, WeatherKind.freezingRain),
      (61, 65, WeatherKind.rain),
      (56, 57, WeatherKind.freezingDrizzle),
      (51, 55, WeatherKind.drizzle),
      (45, 48, WeatherKind.fog),
      (3, 3, WeatherKind.overcast),
      (2, 2, WeatherKind.partly),
      (1, 1, WeatherKind.mostlyClear),
      (0, 0, WeatherKind.clear),
    ];

    for (final row in table) {
      test('W-01 code=${row.$1}（下界）→ ${row.$3.name}', () {
        expect(weatherKindOf(row.$1), row.$3);
      });
      if (row.$1 != row.$2) {
        test('W-01 code=${row.$2}（上界）→ ${row.$3.name}', () {
          expect(weatherKindOf(row.$2), row.$3);
        });
      }
    }

    test('W-01 区间内每一点都属于该枚举', () {
      for (final row in table) {
        for (var code = row.$1; code <= row.$2; code++) {
          expect(weatherKindOf(code), row.$3, reason: 'code=$code');
        }
      }
    });
  });

  group('W-01 边界与未知', () {
    test('100 → unknown（代码超出 WMO 表）', () {
      expect(weatherKindOf(100), WeatherKind.unknown);
    });

    test('-1 → unknown（负码不猜）', () {
      expect(weatherKindOf(-1), WeatherKind.unknown);
    });

    test('null → unknown', () {
      expect(weatherKindOf(null), WeatherKind.unknown);
    });

    test('表中未覆盖的空档 → unknown（如 20、40、50）', () {
      expect(weatherKindOf(20), WeatherKind.unknown);
      expect(weatherKindOf(40), WeatherKind.unknown);
      expect(weatherKindOf(50), WeatherKind.unknown);
      expect(weatherKindOf(90), WeatherKind.unknown);
    });

    test('0–99 全量遍历不抛异常', () {
      for (var code = 0; code <= 99; code++) {
        expect(weatherKindOf(code), isA<WeatherKind>());
      }
    });
  });

  group('W-01 isPrecipitating', () {
    test('降水类为 true', () {
      for (final k in [
        WeatherKind.drizzle,
        WeatherKind.freezingDrizzle,
        WeatherKind.rain,
        WeatherKind.freezingRain,
        WeatherKind.snow,
        WeatherKind.showers,
        WeatherKind.snowShowers,
        WeatherKind.thunder,
      ]) {
        expect(isPrecipitating(k), isTrue, reason: k.name);
      }
    });

    test('非降水类为 false', () {
      for (final k in [
        WeatherKind.clear,
        WeatherKind.mostlyClear,
        WeatherKind.partly,
        WeatherKind.overcast,
        WeatherKind.fog,
        WeatherKind.unknown,
      ]) {
        expect(isPrecipitating(k), isFalse, reason: k.name);
      }
    });
  });
}
