// W-12 日照时长与 UV 分档（docs/03-算法.md）。
//
// 断言：夏季与冬季日照差；uv=2.99/3/10.99/11/null；极昼 86400 / 极夜 0。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/weather/w12_daylight_uv.dart';

void main() {
  group('W-12 UV 分档', () {
    test('2.99 → low', () => expect(uvBandOf(2.99), UvBand.low));
    test('3 → moderate（右闭到上一档）', () => expect(uvBandOf(3), UvBand.moderate));
    test('5.99 → moderate / 6 → high', () {
      expect(uvBandOf(5.99), UvBand.moderate);
      expect(uvBandOf(6), UvBand.high);
    });
    test('7.99 → high / 8 → veryHigh', () {
      expect(uvBandOf(7.99), UvBand.high);
      expect(uvBandOf(8), UvBand.veryHigh);
    });
    test('10.99 → veryHigh', () => expect(uvBandOf(10.99), UvBand.veryHigh));
    test('11 → extreme', () => expect(uvBandOf(11), UvBand.extreme));
    test('null → unknown', () => expect(uvBandOf(null), UvBand.unknown));
    test('NaN → unknown', () => expect(uvBandOf(double.nan), UvBand.unknown));

    test('uvBandLabel 文案', () {
      expect(uvBandLabel(UvBand.low), '弱');
      expect(uvBandLabel(UvBand.moderate), '中等');
      expect(uvBandLabel(UvBand.high), '强');
      expect(uvBandLabel(UvBand.veryHigh), '很强');
      expect(uvBandLabel(UvBand.extreme), '极强');
      expect(uvBandLabel(UvBand.unknown), '—');
    });
  });

  group('W-12 日照时长', () {
    test('daylightSec = sunset - sunrise（绝对秒差，DST 安全）', () {
      final info = daylightInfo(sunrise: 1000, sunset: 1000 + 44100, uvMax: 3.0);
      expect(info.daylightSeconds, 44100);
      expect(info.polar, PolarState.none);
      expect(info.isPolar, isFalse);
      expect(info.uvBand, UvBand.moderate);
    });

    test('夏季与冬季日照差明显', () {
      final summer = daylightInfo(sunrise: 0, sunset: 14 * 3600, uvMax: 9);
      final winter = daylightInfo(sunrise: 0, sunset: 10 * 3600, uvMax: 1);
      expect(summer.daylightSeconds, greaterThan(winter.daylightSeconds));
      expect(summer.uvBand, UvBand.veryHigh);
      expect(winter.uvBand, UvBand.low);
    });

    test('daylightLabel 输出「X小时YY分」', () {
      final info = daylightInfo(sunrise: 0, sunset: 10 * 3600 + 5 * 60, uvMax: null);
      expect(info.daylightLabel, '10小时05分');
    });

    // 以下两条是 2026-11 实测夹具（Open-Meteo）：
    //   极夜（特罗姆瑟 2025-12-21 / 朗伊尔城）：sunrise == sunset == 当地 00:00, daylight_duration = 0
    //   极昼（麦克默多 2026-11-15）：sunrise = 当日 00:00, sunset = 次日 00:00, daylight_duration = 86400
    test('极夜（实测夹具）：sunrise == sunset 且 daylight=0 → 0 秒 + polarNight', () {
      const dayStart = 1766271600;
      final info = daylightInfo(
        sunrise: dayStart,
        sunset: dayStart,
        uvMax: null,
        daylightSec: 0,
      );
      expect(info.daylightSeconds, 0);
      expect(info.polar, PolarState.polarNight);
      expect(info.isPolar, isTrue);
      expect(info.daylightLabel, '0小时00分');
    });

    test('极昼（实测夹具）：sunset=次日00:00 且 daylight=86400 → 86400 秒 + polarDay', () {
      final info = daylightInfo(
        sunrise: 1794672000,
        sunset: 1794672000 + 86400,
        uvMax: 3,
        daylightSec: 86400,
      );
      expect(info.daylightSeconds, 86400);
      expect(info.polar, PolarState.polarDay);
      expect(info.daylightLabel, '24小时00分');
    });

    test('只有日出日落（无 daylight_duration）：相等按极夜处理（实测语义）', () {
      final info = daylightInfo(sunrise: 1794672000, sunset: 1794672000, uvMax: 2);
      expect(info.daylightSeconds, 0);
      expect(info.polar, PolarState.polarNight);
    });

    test('两者都缺失 → unknown，UI 显示「—」而不是猜', () {
      final info = daylightInfo(sunrise: null, sunset: null, uvMax: 5);
      expect(info.polar, PolarState.unknown);
      expect(info.daylightLabel, '—');
      expect(info.uvBand, UvBand.moderate);
    });

    test('sunset < sunrise（乱序值）→ 0 秒并标记 polarNight', () {
      final info = daylightInfo(sunrise: 1794672000, sunset: 1794672000 - 3600, uvMax: null);
      expect(info.daylightSeconds, 0);
      expect(info.polar, PolarState.polarNight);
    });
  });
}
