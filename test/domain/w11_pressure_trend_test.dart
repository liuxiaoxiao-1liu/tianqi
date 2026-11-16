// W-11 气压 3 小时变压趋势（03 §W-11）。
//
// 断言：delta ±1.49 / ±1.5 的边界；缺值 → unknown；数据不足 3 小时 → unknown。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/models/hour_point.dart';
import 'package:tianqi/domain/weather/w11_pressure_trend.dart';

const int kT0 = 1794672000; // 某个整点
const int kNow = kT0 + 3 * 3600;

/// 构造 now 之前 3 小时（含）到 now 的逐小时点。
List<HourPoint> series({required List<double?> pressures, int startOffsetHours = 0}) =>
    List<HourPoint>.generate(
      pressures.length,
      (i) => HourPoint(
        time: kT0 + (startOffsetHours + i) * 3600,
        pressureHpa: pressures[i],
      ),
    );

PressureTrend trendFor(List<double?> pressures) => pressureTrend(
      hourly: series(pressures: pressures),
      now: kNow,
    ).trend;

void main() {
  group('W-11 delta 阈值', () {
    test('delta = 1.49 → steady', () {
      expect(trendFor([1012.01, 1012.5, 1012.9, 1013.5]), PressureTrend.steady);
    });

    test('delta = 1.5 → rising（右闭）', () {
      expect(trendFor([1012.0, 1012.5, 1013.0, 1013.5]), PressureTrend.rising);
    });

    test('delta = -1.5 → falling（右闭）', () {
      expect(trendFor([1013.5, 1013.0, 1012.5, 1012.0]), PressureTrend.falling);
    });

    test('delta = -1.49 → steady', () {
      expect(trendFor([1013.5, 1013.0, 1012.5, 1012.01]), PressureTrend.steady);
    });

    test('deltaHpa 数值正确（p_now - p_3h）', () {
      final r = pressureTrend(hourly: series(pressures: [1010, 1011, 1012, 1013]), now: kNow);
      expect(r.deltaHpa, closeTo(3.0, 1e-9));
      expect(r.trend, PressureTrend.rising);
      expect(r.isUnknown, isFalse);
    });

    test('跨日不影响：只按绝对时刻取 3 小时前的值', () {
      final points = series(pressures: [1000, 1005, 1008, 1002]);
      final r = pressureTrend(hourly: points, now: kNow);
      expect(r.deltaHpa, closeTo(2.0, 1e-9));
    });
  });

  group('W-11 缺值与数据不足', () {
    test('now 对应的值缺失 → unknown', () {
      final r = pressureTrend(hourly: series(pressures: [1010, 1011, 1012, null]), now: kNow);
      expect(r.trend, PressureTrend.unknown);
      expect(r.deltaHpa, isNull);
    });

    test('3 小时前的值缺失 → unknown', () {
      final r = pressureTrend(hourly: series(pressures: [null, 1011, 1012, 1013]), now: kNow);
      expect(r.trend, PressureTrend.unknown);
      expect(r.deltaHpa, isNull);
    });

    test('pressure_msl 全缺 → unknown', () {
      final r = pressureTrend(hourly: series(pressures: [null, null, null, null]), now: kNow);
      expect(r.trend, PressureTrend.unknown);
    });

    test('数据不足 3 小时（最早点晚于 now-3h）→ unknown', () {
      // 只有 now-1h 与 now 两个点
      final points = [
        HourPoint(time: kT0 + 2 * 3600, pressureHpa: 1010),
        HourPoint(time: kT0 + 3 * 3600, pressureHpa: 1015),
      ];
      final r = pressureTrend(hourly: points, now: kNow);
      expect(r.trend, PressureTrend.unknown);
      expect(r.deltaHpa, isNull);
    });

    test('空数组 → unknown', () {
      final r = pressureTrend(hourly: const [], now: kNow);
      expect(r.trend, PressureTrend.unknown);
    });

    test('now 早于全部数据 → unknown（没有 <= now 的点）', () {
      final points = series(pressures: [1010, 1011, 1012, 1013], startOffsetHours: 10);
      final r = pressureTrend(hourly: points, now: kNow);
      expect(r.trend, PressureTrend.unknown);
    });
  });
}
