// T-05 单位换算（03 §T-05）。
//
// 断言：0°C→32°F；-40 交点；1 m/s ↔ 3.6 km/h 往返 < 1e-9；mph / kn / inHg / mmHg / in。
// 约束：内部单位恒定，只做「内部 → 显示」方向；显示层不反算回内部。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/core/units.dart';
import 'package:tianqi/domain/units/t05_convert.dart';

void main() {
  const c = UnitConverter();

  group('T-05 温度 °C → °F', () {
    test('0°C → 32°F', () {
      expect(c.convertTemperature(0, TempUnit.fahrenheit), 32);
    });

    test('-40°C → -40°F（唯一交叉点）', () {
      expect(c.convertTemperature(-40, TempUnit.fahrenheit), -40);
    });

    test('100°C → 212°F；-273.15°C → -459.67°F（绝对零度）', () {
      expect(c.convertTemperature(100, TempUnit.fahrenheit), 212);
      expect(c.convertTemperature(-273.15, TempUnit.fahrenheit), closeTo(-459.67, 1e-9));
    });

    test('转 °C 原样返回（不做反向路径）', () {
      expect(c.convertTemperature(20.5, TempUnit.celsius), 20.5);
    });

    test('反向 toCelsius 与正向互逆', () {
      for (final v in [-40.0, 0.0, 20.5, 37.0]) {
        expect(c.toCelsius(c.convertTemperature(v, TempUnit.fahrenheit), TempUnit.fahrenheit),
            closeTo(v, 1e-12));
      }
    });

    test('-0.0 输入不会产生 -0.0 语义差异', () {
      final v = c.convertTemperature(-0.0, TempUnit.fahrenheit);
      expect(v, 32);
      expect(v.isNegative, isFalse);
    });
  });

  group('T-05 风速', () {
    test('1 m/s ↔ 3.6 km/h 往返误差 < 1e-9', () {
      final ms = c.convertWind(3.6, WindUnit.ms);
      expect(ms, closeTo(1.0, 1e-12));
      expect(c.toKmh(ms, WindUnit.ms), closeTo(3.6, 1e-9));
    });

    test('km/h → mph：1 / 1.609344', () {
      expect(c.convertWind(1, WindUnit.mph), closeTo(0.621371192237334, 1e-15));
      expect(c.convertWind(16.09344, WindUnit.mph), closeTo(10.0, 1e-9));
    });

    test('km/h → kn：1 / 1.852', () {
      expect(c.convertWind(1, WindUnit.knots), closeTo(0.5399568034557235, 1e-15));
      expect(c.convertWind(18.52, WindUnit.knots), closeTo(10.0, 1e-9));
    });

    test('km/h → km/h 原样', () {
      expect(c.convertWind(9.8, WindUnit.kmh), 9.8);
    });

    test('0 风保持 0', () {
      for (final u in WindUnit.values) {
        expect(c.convertWind(0, u), 0);
      }
    });

    test('mph / kn 反向换算', () {
      expect(c.toKmh(10, WindUnit.mph), closeTo(16.09344, 1e-9));
      expect(c.toKmh(10, WindUnit.knots), closeTo(18.52, 1e-9));
      expect(c.toKmh(7.2, WindUnit.kmh), 7.2);
    });
  });

  group('T-05 气压', () {
    test('hPa → inHg：v / 33.8639', () {
      expect(c.convertPressure(1013.25, PressureUnit.inhg), closeTo(29.92124356615747, 1e-12));
    });

    test('hPa → mmHg：v / 1.33322（标准大气压 ≈ 760）', () {
      expect(c.convertPressure(1013.25, PressureUnit.mmhg), closeTo(760.0021001785151, 1e-9));
    });

    test('hPa → hPa 原样', () {
      expect(c.convertPressure(1017.2, PressureUnit.hpa), 1017.2);
    });
  });

  group('T-05 降水', () {
    test('mm → in：25.4mm = 1in', () {
      expect(c.convertPrecip(25.4, PrecipUnit.inch), closeTo(1.0, 1e-12));
      expect(c.convertPrecip(12.7, PrecipUnit.inch), closeTo(0.5, 1e-12));
    });

    test('mm → mm 原样', () {
      expect(c.convertPrecip(3.5, PrecipUnit.mm), 3.5);
    });

    test('0mm 保持 0', () {
      expect(c.convertPrecip(0, PrecipUnit.inch), 0);
    });
  });

  group('T-05 纯函数性', () {
    test('同输入同输出（可缓存）', () {
      expect(c.convertWind(9.8, WindUnit.ms), c.convertWind(9.8, WindUnit.ms));
      expect(c.convertTemperature(16.3, TempUnit.fahrenheit),
          c.convertTemperature(16.3, TempUnit.fahrenheit));
    });

    test('极大值不做范围限制（越界由 T-03 拦截）', () {
      expect(c.convertWind(999, WindUnit.ms), closeTo(277.5, 1e-9));
    });
  });
}
