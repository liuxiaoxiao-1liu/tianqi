// S-06 字段映射与单位归一（05 §S-06）。
//
// 断言：ISO8601 解析（含 +08:00）；hourly → daily 聚合；CO 单位转换；缺失字段不猜。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/models/air_quality.dart';
import 'package:tianqi/domain/provider/capability.dart';
import 'package:tianqi/domain/provider/s06_mapping.dart';

void main() {
  group('S-06 ISO8601 解析', () {
    test('带 +08:00 偏移 → 绝对秒（2026-11-15T08:00+08:00 = 1794700800）', () {
      expect(parseIso8601OffsetToEpoch('2026-11-15T08:00+08:00'), 1794700800);
    });

    test('Z 结尾 → 同值', () {
      expect(parseIso8601OffsetToEpoch('2026-11-15T00:00:00Z'), 1794700800);
    });

    test('无秒的分钟级时间也接受', () {
      expect(parseIso8601OffsetToEpoch('2026-11-15T08:00+08:00'),
          parseIso8601OffsetToEpoch('2026-11-15T08:00:00+08:00'));
    });

    test('不同偏移得到正确的绝对时刻（+00:00 与 +08:00 差 8h）', () {
      final a = parseIso8601OffsetToEpoch('2026-11-15T08:00+08:00');
      final b = parseIso8601OffsetToEpoch('2026-11-15T08:00+00:00');
      expect(a - b, -8 * 3600);
    });

    test('空串 / 非法字符串 → FormatException（不静默吞掉）', () {
      expect(() => parseIso8601OffsetToEpoch(''), throwsFormatException);
      expect(() => parseIso8601OffsetToEpoch('  '), throwsFormatException);
      expect(() => parseIso8601OffsetToEpoch('不是时间'), throwsFormatException);
    });

    test('前后空白被 trim', () {
      expect(parseIso8601OffsetToEpoch(' 2026-11-15T00:00:00Z '), 1794700800);
    });
  });

  group('S-06 hourly → daily 聚合', () {
    // 当地日界（+08:00）：不能直接用 UTC 日界，否则 00:00+08 会被算到前一天。
    int dayStartOf(int t) => ((t + 28800) ~/ 86400) * 86400 - 28800;

    test('缺 daily 时用 hourly 聚合出日高低', () {
      // 2026-11-15 00:00 +08 起 24 个整点
      const start = 1794672000;
      final times = List<int>.generate(24, (i) => start + i * 3600);
      final temps = <double?>[
        12, 11, 10, 9, 8, 7, 6, 7, 9, 12, 15, 18,
        20, 21, 22, 21, 20, 18, 16, 14, 13, 12, 11, 10,
      ];
      final out = aggregateDailyFromHourly(
        times: times,
        temps: temps,
        dayStartOf: dayStartOf,
      );
      expect(out, hasLength(1));
      expect(out.single.tMax, 22);
      expect(out.single.tMin, 6);
      expect(out.single.dayStart, dayStartOf(start));
    });

    test('跨两天 → 两组，按 dayStart 升序', () {
      const start = 1794672000;
      final times = List<int>.generate(48, (i) => start + i * 3600);
      final temps = List<double?>.generate(48, (i) => i < 24 ? 10.0 : 20.0);
      final out = aggregateDailyFromHourly(times: times, temps: temps, dayStartOf: dayStartOf);
      expect(out, hasLength(2));
      expect(out.first.tMax, 10);
      expect(out.last.tMax, 20);
      expect(out.first.dayStart, lessThan(out.last.dayStart));
    });

    test('null 温度被跳过（不参与聚合，不当 0）', () {
      const start = 1794672000;
      final times = List<int>.generate(4, (i) => start + i * 3600);
      final temps = <double?>[null, 15, null, 20];
      final out = aggregateDailyFromHourly(times: times, temps: temps, dayStartOf: dayStartOf);
      expect(out.single.tMax, 20);
      expect(out.single.tMin, 15);
    });

    test('全 null / 空输入 → 空列表', () {
      expect(
        aggregateDailyFromHourly(times: const [], temps: const [], dayStartOf: dayStartOf),
        isEmpty,
      );
      expect(
        aggregateDailyFromHourly(
          times: const [1794672000],
          temps: const [null],
          dayStartOf: dayStartOf,
        ),
        isEmpty,
      );
    });

    test('数组长度不一致时按较短者处理', () {
      final out = aggregateDailyFromHourly(
        times: const [1794672000, 1794675600, 1794679200],
        temps: const [10, 20],
        dayStartOf: dayStartOf,
      );
      expect(out.single.tMax, 20);
      expect(out.single.tMin, 10);
    });
  });

  group('S-06 CO 单位转换', () {
    const point = AqHourPoint(
      time: 1794672000,
      pm25: 40,
      pm10: 50,
      o3: 60,
      no2: 70,
      so2: 8,
      co: 0.726,
    );

    test('源给 mg/m³ → 内部 μg/m³（×1000）', () {
      final converted = convertAqHourUnits(point, coInMg: true);
      expect(converted.co, closeTo(726, 1e-9));
      expect(converted.pm25, 40);
      expect(converted.time, point.time);
    });

    test('源已是 μg/m³ → 原样返回同一对象', () {
      expect(identical(convertAqHourUnits(point, coInMg: false), point), isTrue);
    });

    test('co 为 null 时保持 null（T-02 不填 0）', () {
      const p = AqHourPoint(time: 1, co: null);
      expect(convertAqHourUnits(p, coInMg: true).co, isNull);
    });
  });

  group('S-06 缺失字段说明', () {
    test('无 AQI_CN 且有 AQI 数据 → 标注自算口径', () {
      final notice = missingDataNotice(
        capabilities: CapabilitySet.of([Capability.forecast]),
        hasAqi: true,
        minutelyRequested: false,
      );
      expect(notice, contains('自算'));
    });

    test('无 MINUTELY 且请求过 → 标注无分钟级降水', () {
      final notice = missingDataNotice(
        capabilities: CapabilitySet.of([Capability.forecast]),
        hasAqi: false,
        minutelyRequested: true,
      );
      expect(notice, contains('分钟级'));
    });

    test('能力齐全 → null（不显示多余提示）', () {
      expect(
        missingDataNotice(
          capabilities: CapabilitySet.of([Capability.aqiCn, Capability.minutely]),
          hasAqi: true,
          minutelyRequested: true,
        ),
        isNull,
      );
    });
  });
}
