// T-06 数值格式化与舍入（03 §T-06）。
//
// 断言：±0.5/±1.5/±2.5 的 half-away-from-zero；-0.49 → "0"；-0.5 → "-1"；
// 99.5 → "100"；999.99；null → "—"；各 style 的小数位；relativeTime 五个分支。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/core/units.dart';
import 'package:tianqi/domain/format/t06_format.dart';
import 'package:tianqi/domain/time/t01_time_base.dart';
import 'package:timezone/data/latest.dart' as tzdata;

const String kSh = 'Asia/Shanghai';

// 2026-11-15 10:00 +08
const int kNow = 1794708000;

void main() {
  setUpAll(tzdata.initializeTimeZones);

  const fmt = ValueFormatter();
  final tb = TimeBase();

  group('T-06 roundHalfAwayFromZero', () {
    test('±0.5：远离零，而不是银行家舍入', () {
      expect(ValueFormatter.roundHalfAwayFromZero(0.5), 1);
      expect(ValueFormatter.roundHalfAwayFromZero(-0.5), -1);
    });

    test('±1.5 / ±2.5 都远离零（银行家舍入会给出 2 / 2）', () {
      expect(ValueFormatter.roundHalfAwayFromZero(1.5), 2);
      expect(ValueFormatter.roundHalfAwayFromZero(-1.5), -2);
      expect(ValueFormatter.roundHalfAwayFromZero(2.5), 3);
      expect(ValueFormatter.roundHalfAwayFromZero(-2.5), -3);
    });

    test('非半点值四舍五入', () {
      expect(ValueFormatter.roundHalfAwayFromZero(1.49), 1);
      expect(ValueFormatter.roundHalfAwayFromZero(1.51), 2);
      expect(ValueFormatter.roundHalfAwayFromZero(-1.49), -1);
      expect(ValueFormatter.roundHalfAwayFromZero(-1.51), -2);
    });

    test('NaN / Infinity 原样返回（不抛）', () {
      expect(ValueFormatter.roundHalfAwayFromZero(double.nan).isNaN, isTrue);
      expect(ValueFormatter.roundHalfAwayFromZero(double.infinity), double.infinity);
    });
  });

  group('T-06 fixed：负零消除与定点小数', () {
    test('-0.49 → "0"', () {
      expect(ValueFormatter.fixed(-0.49, 0), '0');
    });

    test('-0.5 → "-1"（half away from zero）', () {
      expect(ValueFormatter.fixed(-0.5, 0), '-1');
    });

    test('0.4 → "0"，0.5 → "1"', () {
      expect(ValueFormatter.fixed(0.4, 0), '0');
      expect(ValueFormatter.fixed(0.5, 0), '1');
    });

    test('99.5 → "100"', () {
      expect(ValueFormatter.fixed(99.5, 0), '100');
    });

    test('999.99 → "1000"', () {
      expect(ValueFormatter.fixed(999.99, 0), '1000');
    });

    test('小数位：1 位 / 2 位', () {
      expect(ValueFormatter.fixed(9.256, 1), '9.3');
      expect(ValueFormatter.fixed(9.24, 1), '9.2');
      expect(ValueFormatter.fixed(0.004, 2), '0.00');
      expect(ValueFormatter.fixed(-0.04, 1), '0.0');
    });

    test('不会输出 "-0" / "-0.0"', () {
      expect(ValueFormatter.fixed(-0.0, 0), '0');
      expect(ValueFormatter.fixed(-0.4, 0), '0');
      expect(ValueFormatter.fixed(-0.04, 1), '0.0');
    });
  });

  group('T-06 format：null 与各 style', () {
    test('null → "—"（与 T-02 一致）', () {
      for (final style in ValueStyle.values) {
        expect(fmt.format(null, style), '—');
      }
    });

    test('NaN / Infinity → "—"（T-03 已拦，此处防御）', () {
      expect(fmt.format(double.nan, ValueStyle.temperature), '—');
      expect(fmt.format(double.infinity, ValueStyle.aqi), '—');
    });

    test('temperature：0 位小数 + 无空格单位', () {
      expect(fmt.format(20.4, ValueStyle.temperature), '20°C');
      expect(fmt.format(20.6, ValueStyle.temperature), '21°C');
      expect(fmt.format(-0.4, ValueStyle.temperature), '0°C');
      expect(fmt.format(-0.5, ValueStyle.temperature), '-1°C');
    });

    test('temperature 英制：0°C → 32°F', () {
      expect(
        fmt.format(0, ValueStyle.temperature, units: UnitSet.imperial),
        '32°F',
      );
    });

    test('wind：km/h 0 位，m/s 1 位', () {
      expect(fmt.format(12.4, ValueStyle.wind), '12km/h');
      expect(fmt.format(12.6, ValueStyle.wind), '13km/h');
      expect(
        fmt.format(10.08, ValueStyle.wind, units: const UnitSet(wind: WindUnit.ms)),
        '2.8m/s',
      );
      expect(
        fmt.format(10, ValueStyle.wind, units: const UnitSet(wind: WindUnit.mph)),
        '6mph',
      );
      expect(
        fmt.format(10, ValueStyle.wind, units: const UnitSet(wind: WindUnit.knots)),
        '5kn',
      );
    });

    test('pressure：0 位 + 单位符号', () {
      expect(fmt.format(1013.2, ValueStyle.pressure), '1013hPa');
      expect(
        fmt.format(1013.25, ValueStyle.pressure, units: UnitSet.imperial),
        '30inHg', // 29.921 → 0 位 → 30
      );
      expect(
        fmt.format(1013.25, ValueStyle.pressure, units: const UnitSet(pressure: PressureUnit.mmhg)),
        '760mmHg',
      );
    });

    test('percent / aqi：0 位；uv：1 位', () {
      expect(fmt.format(96, ValueStyle.percent), '96%');
      expect(fmt.format(95.6, ValueStyle.percent), '96%');
      expect(fmt.format(73, ValueStyle.aqi), '73');
      expect(fmt.format(2.95, ValueStyle.uv), '3.0');
      expect(fmt.format(10.94, ValueStyle.uv), '10.9');
    });

    test('distance：<10km 1 位，>=10km 0 位', () {
      expect(fmt.format(9.94, ValueStyle.distance), '9.9km');
      expect(fmt.format(9.99, ValueStyle.distance), '10.0km');
      expect(fmt.format(10, ValueStyle.distance), '10km');
      expect(fmt.format(24.9, ValueStyle.distance), '25km');
    });

    test('precip：mm 1 位（<10 也不丢精度），inch 2 位', () {
      expect(fmt.format(1.24, ValueStyle.precip), '1.2mm');
      expect(fmt.format(0.04, ValueStyle.precip), '0.0mm');
      expect(
        fmt.format(1.0, ValueStyle.precip, units: UnitSet.imperial),
        '0.04in',
      );
    });

    test('单位符号与数值之间不加空格（"20°" / "12km/h"）', () {
      final s = fmt.format(20, ValueStyle.temperature);
      expect(s.contains(' '), isFalse);
      expect(fmt.format(12, ValueStyle.wind).contains(' '), isFalse);
    });
  });

  group('T-06 relativeTime', () {
    test('Δ < 60s → "刚刚"', () {
      expect(fmt.relativeTime(kNow, kNow - 30, kSh, tb), '刚刚');
      expect(fmt.relativeTime(kNow, kNow, kSh, tb), '刚刚');
    });

    test('Δ < 3600s → "{Δ/60} 分钟前"', () {
      expect(fmt.relativeTime(kNow, kNow - 60, kSh, tb), '1 分钟前');
      expect(fmt.relativeTime(kNow, kNow - 125, kSh, tb), '2 分钟前');
      expect(fmt.relativeTime(kNow, kNow - 3599, kSh, tb), '59 分钟前');
    });

    test('同本地日 → "{HH:mm} 更新"（用日界判定，不是 24h 差）', () {
      // kNow = 10:00；一小时前是同日 09:00
      expect(fmt.relativeTime(kNow, kNow - 3600, kSh, tb), '09:00 更新');
    });

    test('昨天 → "昨天 {HH:mm}"', () {
      // 2026-11-14 22:05 +08
      expect(fmt.relativeTime(kNow, 1794665100, kSh, tb), '昨天 22:05');
    });

    test('更早 → "{MM-DD HH:mm}"', () {
      expect(fmt.relativeTime(kNow, 1794270600, kSh, tb), '11-10 08:30');
    });

    test('时钟回拨（t > now）→ 不显示负时间，按「刚刚」', () {
      expect(fmt.relativeTime(kNow, kNow + 3600, kSh, tb), '刚刚');
    });

    test('跨日但只差 2 小时（23:00 → 次日 01:00）→ 昨天分支', () {
      // 2026-11-15 01:00 +08 的「昨天」是 2026-11-14 23:00 +08
      const early = 1794675600; // 2026-11-15 01:00 +08
      const prevLate = 1794668400; // 2026-11-14 23:00 +08
      expect(fmt.relativeTime(early, prevLate, kSh, tb), '昨天 23:00');
    });
  });

  group('T-06 weekday / dateHeader', () {
    test('weekdayZh 1..7', () {
      expect(ValueFormatter.weekdayZh(1), '周一');
      expect(ValueFormatter.weekdayZh(6), '周六');
      expect(ValueFormatter.weekdayZh(7), '周日');
    });

    test('dateHeader = "MM-DD 周X"', () {
      expect(fmt.dateHeader(kNow, kSh, tb), '11-15 周日');
    });
  });
}
