// W-03 主题令牌选择（03 §W-03）。
//
// 断言：全部 kind × {true,false} 都有令牌；渐变三色互不相同；
// 昼夜共用类型（fog/thunder/snow）的 day/night 渐变相同；未知 kind fallback 到 UNKNOWN。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/models/weather_kind.dart';
import 'package:tianqi/domain/weather/w03_theme_tokens.dart';

void main() {
  group('W-03 全量覆盖', () {
    for (final kind in WeatherKind.values) {
      for (final isDay in [true, false]) {
        test('W-03 ${kind.name} isDay=$isDay 有令牌且渐变三色互不相同', () {
          final token = themeTokenOf(kind, isDay: isDay);
          expect(token, isNotNull);
          expect(token.iconKey, isNotEmpty);
          expect(token.labelKey, isNotEmpty);

          final g = gradientFor(kind, isDay: isDay);
          final channels = g.channels;
          expect(channels, hasLength(3));
          expect(channels.toSet(), hasLength(3), reason: '渐变三色必须互不相同');
          for (final c in channels) {
            expect(c, inInclusiveRange(0, 0xFFFFFFFF));
          }
        });
      }
    }

    test('W-03 每种天气的图标 key 唯一（数据表无重复）', () {
      final icons = WeatherKind.values.map((k) => kThemeTokens[k]?.iconKey).toSet();
      expect(icons, hasLength(WeatherKind.values.length));
    });
  });

  group('W-03 昼夜共用', () {
    test('fog / thunder / snow / snowShowers 的 day 与 night 渐变相同', () {
      for (final kind in [
        WeatherKind.fog,
        WeatherKind.thunder,
        WeatherKind.snow,
        WeatherKind.snowShowers,
      ]) {
        expect(
          gradientFor(kind, isDay: true).channels,
          gradientFor(kind, isDay: false).channels,
          reason: kind.name,
        );
      }
    });

    test('晴 / 多云 的 day 与 night 渐变必须不同', () {
      for (final kind in [WeatherKind.clear, WeatherKind.partly, WeatherKind.overcast]) {
        expect(
          gradientFor(kind, isDay: true).channels,
          isNot(gradientFor(kind, isDay: false).channels),
          reason: kind.name,
        );
      }
    });

    test('四组天气（晴/雨/雪/雷）的日间渐变互不相同', () {
      final groups = [
        WeatherKind.clear,
        WeatherKind.rain,
        WeatherKind.snow,
        WeatherKind.thunder,
      ].map((k) => gradientFor(k, isDay: true).channels.join(',')).toSet();
      expect(groups, hasLength(4));
    });
  });

  group('W-03 fallback', () {
    test('unknown 令牌存在且非空（禁止返回 null）', () {
      final token = themeTokenOf(WeatherKind.unknown, isDay: true);
      expect(token.iconKey, 'unknown');
      expect(token.labelKey, 'weather.unknown');
      expect(gradientFor(WeatherKind.unknown, isDay: false), isNotNull);
    });

    test('令牌表覆盖全部枚举值（新增枚举必须补数据）', () {
      for (final kind in WeatherKind.values) {
        expect(kThemeTokens[kind], isNotNull, reason: '${kind.name} 缺令牌');
      }
    });
  });
}
