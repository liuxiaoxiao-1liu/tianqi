// Q-04 污染物排序与首要污染物（03 §Q-04）。
//
// 断言：同 iaqi 顺序稳定、primary 置顶、primary 不在列表不标记、空列表。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/aqi/aqi_types.dart';
import 'package:tianqi/domain/aqi/q04_sort.dart';

AqiItem item(Pollutant p, int iaqi) =>
    AqiItem(pollutant: p, iaqi: iaqi, concentration: iaqi.toDouble());

void main() {
  group('Q-04 排序', () {
    test('按 iaqi 降序', () {
      final out = sortPollutants(items: [item(Pollutant.pm25, 30), item(Pollutant.pm10, 90)]);
      expect(out.map((e) => e.pollutant), [Pollutant.pm10, Pollutant.pm25]);
    });

    test('同 iaqi 按固定顺序 [PM2.5, PM10, O3, NO2, SO2, CO]（稳定）', () {
      final input = [
        item(Pollutant.co, 50),
        item(Pollutant.so2, 50),
        item(Pollutant.no2, 50),
        item(Pollutant.o3, 50),
        item(Pollutant.pm10, 50),
        item(Pollutant.pm25, 50),
      ];
      final out = sortPollutants(items: input);
      expect(out.map((e) => e.pollutant), [
        Pollutant.pm25,
        Pollutant.pm10,
        Pollutant.o3,
        Pollutant.no2,
      ]);
    });

    test('同值顺序与输入顺序无关（确定性）', () {
      final a = sortPollutants(items: [item(Pollutant.pm10, 50), item(Pollutant.pm25, 50)]);
      final b = sortPollutants(items: [item(Pollutant.pm25, 50), item(Pollutant.pm10, 50)]);
      expect(a.map((e) => e.pollutant), b.map((e) => e.pollutant));
    });

    test('最多 4 项（take(4)）', () {
      final out = sortPollutants(items: [
        item(Pollutant.pm25, 90),
        item(Pollutant.pm10, 80),
        item(Pollutant.o3, 70),
        item(Pollutant.no2, 60),
        item(Pollutant.so2, 50),
        item(Pollutant.co, 40),
      ]);
      expect(out, hasLength(4));
      expect(out.map((e) => e.pollutant), [
        Pollutant.pm25,
        Pollutant.pm10,
        Pollutant.o3,
        Pollutant.no2,
      ]);
    });

    test('可自定义 limit', () {
      final out = sortPollutants(
        items: [item(Pollutant.pm25, 90), item(Pollutant.pm10, 80)],
        limit: 1,
      );
      expect(out, hasLength(1));
    });
  });

  group('Q-04 首要污染物', () {
    test('primary 在列表中 → 标记并排到首位', () {
      final out = sortPollutants(
        items: [item(Pollutant.pm25, 90), item(Pollutant.pm10, 80)],
        primary: Pollutant.pm10,
      );
      expect(out.first.pollutant, Pollutant.pm10);
      expect(out.first.isPrimary, isTrue);
      expect(out[1].isPrimary, isFalse);
    });

    test('primary 本来就是第一时也保持首位', () {
      final out = sortPollutants(
        items: [item(Pollutant.pm25, 90), item(Pollutant.pm10, 80)],
        primary: Pollutant.pm25,
      );
      expect(out.first.pollutant, Pollutant.pm25);
      expect(out.first.isPrimary, isTrue);
    });

    test('primary 不在列表中（数据不同步）→ 不标记', () {
      final out = sortPollutants(
        items: [item(Pollutant.pm25, 90), item(Pollutant.pm10, 80)],
        primary: Pollutant.co,
      );
      expect(out.any((e) => e.isPrimary), isFalse);
      expect(out, hasLength(2));
    });

    test('primary 为 null → 不标记', () {
      final out = sortPollutants(items: [item(Pollutant.pm25, 90)]);
      expect(out.single.isPrimary, isFalse);
    });
  });

  group('Q-04 空列表', () {
    test('空输入 → 空输出（卡片只剩 AQI 数字）', () {
      expect(sortPollutants(items: const []), isEmpty);
      expect(sortPollutants(items: const [], primary: Pollutant.pm25), isEmpty);
    });
  });

  group('Q-04 标签', () {
    test('六种污染物显示名', () {
      expect(AqiItem.label(Pollutant.pm25), 'PM2.5');
      expect(AqiItem.label(Pollutant.pm10), 'PM10');
      expect(AqiItem.label(Pollutant.o3), 'O₃');
      expect(AqiItem.label(Pollutant.no2), 'NO₂');
      expect(AqiItem.label(Pollutant.so2), 'SO₂');
      expect(AqiItem.label(Pollutant.co), 'CO');
    });
  });
}
