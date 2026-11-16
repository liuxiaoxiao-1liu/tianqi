// Q-02 中国 AQI 合成（HJ 633-2012，03 §Q-02）。
//
// 断言：PM2.5=75→100、35→50、PM10=150→100、CO=4mg→100、AQI 上限钳制、
// 断点两侧 ±0.01、CO μg→mg 显式换算、windowShort、O3 8 小时滑动均值。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/aqi/aqi_types.dart';
import 'package:tianqi/domain/aqi/q02_china_aqi.dart';
import 'package:tianqi/domain/models/air_quality.dart';

const int kNow = 1794671100;

List<AqHourPoint> hourlyOf({
  int count = 24,
  double? pm25,
  double? pm10,
  double? o3,
  double? no2,
  double? so2,
  double? co,
  int endTime = kNow,
}) =>
    List<AqHourPoint>.generate(
      count,
      (i) => AqHourPoint(
        time: endTime - (count - 1 - i) * 3600,
        pm25: pm25,
        pm10: pm10,
        o3: o3,
        no2: no2,
        so2: so2,
        co: co,
      ),
    );

void main() {
  group('Q-02 单项 IAQI 断点', () {
    test('PM2.5=75 → 100', () => expect(iaqiOf(Pollutant.pm25, 75), 100));
    test('PM2.5=35 → 50', () => expect(iaqiOf(Pollutant.pm25, 35), 50));
    test('PM2.5=0 → 0', () => expect(iaqiOf(Pollutant.pm25, 0), 0));
    test('PM10=50 → 50', () => expect(iaqiOf(Pollutant.pm10, 50), 50));
    test('PM10=150 → 100', () => expect(iaqiOf(Pollutant.pm10, 150), 100));
    test('CO=2 mg/m³ → 50', () => expect(iaqiOf(Pollutant.co, 2), 50));
    test('CO=4 mg/m³ → 100', () => expect(iaqiOf(Pollutant.co, 4), 100));
    test('NO2=40 → 50', () => expect(iaqiOf(Pollutant.no2, 40), 50));
    test('SO2=150 → 100', () => expect(iaqiOf(Pollutant.so2, 150), 100));
    test('O3=160 → 100', () => expect(iaqiOf(Pollutant.o3, 160), 100));

    test('分段线性 + 向上取整（PM2.5=55 → ceil(78.57) = 79）', () {
      // 35–75 段：50→100，(50/40)*(55-35)+50 = 75 → 边界值恰为 75
      expect(iaqiOf(Pollutant.pm25, 55), 75);
      // 75–115 段：100→150，(50/40)*(76-75)+100 = 101.25 → 102
      expect(iaqiOf(Pollutant.pm25, 76), 102);
    });
  });

  group('Q-02 断点两侧 ±0.01', () {
    test('PM2.5 34.99 → 50；35.01 → 51', () {
      expect(iaqiOf(Pollutant.pm25, 34.99), 50);
      expect(iaqiOf(Pollutant.pm25, 35.01), 51);
    });

    test('PM2.5 74.99 → 100；75.01 → 101', () {
      // 74.99 落在 35–75 段：(50/40)*(74.99-35)+50 = 99.9875 → ceil 100
      expect(iaqiOf(Pollutant.pm25, 74.99), 100);
      expect(iaqiOf(Pollutant.pm25, 75.01), 101);
    });

    test('PM10 149.99 → 100；150.01 → 101', () {
      expect(iaqiOf(Pollutant.pm10, 149.99), 100);
      expect(iaqiOf(Pollutant.pm10, 150.01), 101);
    });
  });

  group('Q-02 上限与钳制', () {
    test('PM2.5=600 超过断点上限 → 钳制 500', () {
      expect(iaqiOf(Pollutant.pm25, 600), 500);
      expect(iaqiOf(Pollutant.pm25, 9999), 500);
    });

    test('PM10=600（断点末档）→ 500', () {
      expect(iaqiOf(Pollutant.pm10, 600), 500);
    });

    test('O3 断点表只到 300（800μg/m³ 之后一律 300）', () {
      expect(iaqiOf(Pollutant.o3, 800), 300);
      expect(iaqiOf(Pollutant.o3, 5000), 300);
    });

    test('负值/非有限值 → 0', () {
      expect(iaqiOf(Pollutant.pm25, -1), 0);
      expect(iaqiOf(Pollutant.pm25, double.nan), 0);
      expect(iaqiOf(Pollutant.pm25, double.infinity), 0);
    });
  });

  group('Q-02 computeChinaAqi 合成', () {
    test('AQI = max(单项)；PM2.5=75 与 PM10=150 同时 100', () {
      final r = computeChinaAqi(hourly: hourlyOf(pm25: 75, pm10: 150), now: kNow)!;
      expect(r.aqi, 100);
      expect(r.items, hasLength(2));
    });

    test('primary = argmax；AQI > 50 才输出', () {
      final r = computeChinaAqi(hourly: hourlyOf(pm25: 10, pm10: 150), now: kNow)!;
      expect(r.aqi, 100);
      expect(r.primary, Pollutant.pm10);
    });

    test('AQI <= 50 时 primary 为 null（规范不标首要污染物）', () {
      final r = computeChinaAqi(hourly: hourlyOf(pm25: 20, pm10: 20), now: kNow)!;
      expect(r.aqi, lessThanOrEqualTo(50));
      expect(r.primary, isNull);
    });

    test('CO 4000 μg/m³ → 4 mg/m³ → IAQI 100（显式 ÷1000）', () {
      final r = computeChinaAqi(hourly: hourlyOf(co: 4000), now: kNow)!;
      final co = r.items.single;
      expect(co.pollutant, Pollutant.co);
      expect(co.concentration, closeTo(4.0, 1e-12));
      expect(co.iaqi, 100);
      expect(r.aqi, 100);
    });

    test('CO 换算不得丢精度：726 μg/m³ → 0.726 mg/m³', () {
      final r = computeChinaAqi(hourly: hourlyOf(co: 726), now: kNow)!;
      expect(r.items.single.concentration, closeTo(0.726, 1e-12));
    });

    test('均值分母是有效点个数（含 null 的序列）', () {
      final points = hourlyOf(pm25: 70, count: 24).toList();
      points[0] = AqHourPoint(time: points[0].time, pm25: null);
      final r = computeChinaAqi(hourly: points, now: kNow)!;
      // 23 个 70 → 均值仍是 70（不是 70*23/24）
      expect(r.items.single.concentration, closeTo(70, 1e-9));
    });

    test('只统计 now 及之前的整点（未来点不参与）', () {
      final points = <AqHourPoint>[
        ...hourlyOf(pm25: 10, count: 24),
        AqHourPoint(time: kNow + 3600, pm25: 500), // 未来
      ];
      final r = computeChinaAqi(hourly: points, now: kNow)!;
      expect(r.aqi, lessThan(500));
      expect(r.windowShort, isFalse); // 窗口本身是 24 点
    });

    test('超过 24 点只取最近 24 个整点', () {
      final points = <AqHourPoint>[
        for (var i = 0; i < 30; i++)
          AqHourPoint(time: kNow - (29 - i) * 3600, pm25: i < 6 ? 500.0 : 10.0),
      ];
      final r = computeChinaAqi(hourly: points, now: kNow)!;
      // 最近 24 点里只有 i=6..29 → 全 10
      expect(r.items.single.concentration, closeTo(10, 1e-9));
    });
  });

  group('Q-02 windowShort', () {
    test('24 点整 → false', () {
      expect(computeChinaAqi(hourly: hourlyOf(pm25: 10), now: kNow)!.windowShort, isFalse);
    });

    test('6 点 → true', () {
      expect(computeChinaAqi(hourly: hourlyOf(count: 6, pm25: 10), now: kNow)!.windowShort, isTrue);
    });

    test('空数组 → null（Q-01 走降级）', () {
      expect(computeChinaAqi(hourly: const [], now: kNow), isNull);
    });

    test('全部污染物缺失 → null', () {
      expect(computeChinaAqi(hourly: hourlyOf(), now: kNow), isNull);
    });
  });

  group('Q-02 O3 取 8 小时滑动均值最大值', () {
    test('构造一段 200 μg/m³ 的 8 小时平台 → 均值 200', () {
      final points = List<AqHourPoint>.generate(24, (i) {
        final v = (i >= 8 && i <= 15) ? 200.0 : 50.0;
        return AqHourPoint(time: kNow - (23 - i) * 3600, o3: v);
      });
      final r = computeChinaAqi(hourly: points, now: kNow)!;
      final o3 = r.items.singleWhere((e) => e.pollutant == Pollutant.o3);
      expect(o3.concentration, closeTo(200, 1e-9));
      expect(o3.iaqi, 137); // (150-100)/(215-160)*(200-160)+100 = 136.36 → ceil 137
    });

    test('不足 8 点 → 用现有有效点均值', () {
      final points = hourlyOf(count: 6, o3: 100);
      final r = computeChinaAqi(hourly: points, now: kNow)!;
      expect(r.items.single.concentration, closeTo(100, 1e-9));
    });

    test('O3 全缺失 → 不出 O3 项', () {
      final r = computeChinaAqi(hourly: hourlyOf(pm25: 10), now: kNow)!;
      expect(r.items.map((e) => e.pollutant), isNot(contains(Pollutant.o3)));
    });
  });

  group('Q-02 aqWindow24h', () {
    test('排序 + 只取 now 之前 + 最近 24 点', () {
      final points = <AqHourPoint>[
        for (var i = 0; i < 30; i++)
          AqHourPoint(time: kNow - (29 - i) * 3600, pm25: i.toDouble()),
      ]..shuffle();
      final w = aqWindow24h(points, kNow);
      expect(w.points, hasLength(24));
      expect(w.isShort, isFalse);
      for (var i = 1; i < w.points.length; i++) {
        expect(w.points[i].time, greaterThan(w.points[i - 1].time));
      }
      expect(w.points.last.time, kNow);
    });

    test('窗口不足 → isShort', () {
      final w = aqWindow24h(hourlyOf(count: 3, pm25: 1), kNow);
      expect(w.points, hasLength(3));
      expect(w.isShort, isTrue);
    });
  });
}
