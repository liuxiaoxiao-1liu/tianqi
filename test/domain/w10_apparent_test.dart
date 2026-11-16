// W-10 体感温度兜底（Steadman，03 §W-10）。
//
// 断言：T=20/RH=50/v=2m/s 的手算值；v=0 时 AT > T（湿度主导）；接口值优先。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/weather/w10_apparent.dart';

void main() {
  group('W-10 Steadman 手算值', () {
    test('T=20 / RH=50 / v=2m/s（7.2km/h）→ 18.448', () {
      final at = apparentTemperatureSteadman(tempC: 20, rhPct: 50, windKmh: 7.2);
      expect(at, closeTo(18.448, 0.01));
    });

    test('v=0 且湿度高（RH=80）→ AT > T（湿度主导）', () {
      final at = apparentTemperatureSteadman(tempC: 20, rhPct: 80, windKmh: 0);
      expect(at, greaterThan(20));
      expect(at, closeTo(22.157, 0.01));
    });

    test('v=0 且湿度低（RH=50）→ AT < T（干空气修正项主导）', () {
      final at = apparentTemperatureSteadman(tempC: 20, rhPct: 50, windKmh: 0);
      expect(at, lessThan(20));
    });

    test('风越大体感越低（同温同湿）', () {
      final calm = apparentTemperatureSteadman(tempC: 10, rhPct: 60, windKmh: 0);
      final windy = apparentTemperatureSteadman(tempC: 10, rhPct: 60, windKmh: 36);
      expect(windy, lessThan(calm));
      // 36km/h = 10m/s → 0.7*10 = 7°C 的额外下降
      expect(calm - windy, closeTo(7.0, 1e-9));
    });

    test('T=0 指数项正常（不除零）', () {
      final at = apparentTemperatureSteadman(tempC: 0, rhPct: 60, windKmh: 0);
      expect(at.isFinite, isTrue);
      expect(at, inInclusiveRange(-30, 10));
    });

    test('负温仍单调：越冷体感越低', () {
      final a = apparentTemperatureSteadman(tempC: -5, rhPct: 60, windKmh: 0);
      final b = apparentTemperatureSteadman(tempC: -15, rhPct: 60, windKmh: 0);
      expect(b, lessThan(a));
    });

    test('RH=0 不产生异常', () {
      final at = apparentTemperatureSteadman(tempC: 20, rhPct: 0, windKmh: 0);
      expect(at.isFinite, isTrue);
      expect(at, closeTo(16.0, 1e-9)); // 20 + 0 - 0 - 4
    });
  });

  group('W-10 resolveApparent', () {
    test('接口值优先（两套值不混用、不平均）', () {
      final at = resolveApparent(tempC: 20, rhPct: 50, windKmh: 7.2, apiApparentC: 16.8);
      expect(at, 16.8);
    });

    test('接口值缺失（null）才兜底', () {
      final at = resolveApparent(tempC: 20, rhPct: 50, windKmh: 7.2, apiApparentC: null);
      expect(at, closeTo(18.448, 0.01));
    });

    test('接口值 NaN 视为缺失', () {
      final at = resolveApparent(tempC: 20, rhPct: 50, windKmh: 7.2, apiApparentC: double.nan);
      expect(at, closeTo(18.448, 0.01));
    });
  });
}
