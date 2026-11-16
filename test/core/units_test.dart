// 01) core —— 单位类型（T-05 的输入输出都必须带单位，禁止裸 double 跨层）。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/core/units.dart';

void main() {
  group('单位符号', () {
    test('TempUnit 符号为 °C / °F', () {
      expect(TempUnit.celsius.symbol, '°C');
      expect(TempUnit.fahrenheit.symbol, '°F');
    });

    test('WindUnit 四个符号', () {
      expect(WindUnit.kmh.symbol, 'km/h');
      expect(WindUnit.ms.symbol, 'm/s');
      expect(WindUnit.mph.symbol, 'mph');
      expect(WindUnit.knots.symbol, 'kn');
    });

    test('PressureUnit / PrecipUnit 符号', () {
      expect(PressureUnit.hpa.symbol, 'hPa');
      expect(PressureUnit.inhg.symbol, 'inHg');
      expect(PressureUnit.mmhg.symbol, 'mmHg');
      expect(PrecipUnit.mm.symbol, 'mm');
      expect(PrecipUnit.inch.symbol, 'in');
    });
  });

  group('UnitSet', () {
    test('metric / imperial 预设', () {
      expect(UnitSet.metric.temp, TempUnit.celsius);
      expect(UnitSet.metric.wind, WindUnit.kmh);
      expect(UnitSet.imperial.temp, TempUnit.fahrenheit);
      expect(UnitSet.imperial.wind, WindUnit.mph);
      expect(UnitSet.imperial.pressure, PressureUnit.inhg);
      expect(UnitSet.imperial.precip, PrecipUnit.inch);
    });

    test('copyWith 只替换指定字段', () {
      final next = UnitSet.metric.copyWith(temp: TempUnit.fahrenheit);
      expect(next.temp, TempUnit.fahrenheit);
      expect(next.wind, WindUnit.kmh);
      expect(next, isNot(UnitSet.metric));
    });

    test('值相等即相等（C-01：单位不进缓存键，但设置比较要靠 ==）', () {
      expect(UnitSet.metric, const UnitSet());
      expect(UnitSet.metric.hashCode, const UnitSet().hashCode);
      expect(UnitSet.metric, isNot(UnitSet.imperial));
    });
  });

  group('Quantity', () {
    test('值 + 单位相等性', () {
      const a = Quantity<TempUnit>(20, TempUnit.celsius);
      const b = Quantity<TempUnit>(20, TempUnit.celsius);
      expect(a, b);
      expect(a, isNot(const Quantity<TempUnit>(20, TempUnit.fahrenheit)));
      expect(a.toString(), contains('20'));
    });
  });
}
