// Q-01 口径决策与降级链（03 §Q-01）。
//
// 断言：四条路径（官方 CN / 自算 / 欧洲 EAQI / 隐藏）+ 自算缺 pm10 + 实况单点自算。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/aqi/aqi_types.dart';
import 'package:tianqi/domain/aqi/q01_decide.dart';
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
  group('Q-01 第 0 步：官方中国国标 AQI 优先', () {
    test('cnAqi 存在 → standard=cnOfficial，直接用源值', () {
      final r = decideAqi(
        aq: AirQuality(time: kNow, cnAqi: 42, pm25: 10, hourly: hourlyOf(pm25: 10, pm10: 10)),
        now: kNow,
      );
      expect(r.standard, AqiStandard.cnOfficial);
      expect(r.value, 42);
      expect(r.isAvailable, isTrue);
    });

    test('官方值优先于自算（即使同时有逐小时浓度）', () {
      final r = decideAqi(
        aq: AirQuality(
          time: kNow,
          cnAqi: 42,
          hourly: hourlyOf(pm25: 150, pm10: 350), // 自算会到 200
        ),
        now: kNow,
      );
      expect(r.standard, AqiStandard.cnOfficial);
      expect(r.value, 42);
    });

    test('官方路径顺带给出污染物明细', () {
      final r = decideAqi(
        aq: AirQuality(time: kNow, cnAqi: 88, hourly: hourlyOf(pm25: 75, pm10: 150)),
        now: kNow,
      );
      expect(r.items, isNotEmpty);
      expect(r.items.map((e) => e.pollutant), containsAll([Pollutant.pm25, Pollutant.pm10]));
    });
  });

  group('Q-01 第 1 步：自算（CN）', () {
    test('有逐小时 pm2_5 & pm10 → cnComputed', () {
      final r = decideAqi(
        aq: AirQuality(time: kNow, hourly: hourlyOf(pm25: 75, pm10: 150)),
        now: kNow,
      );
      expect(r.standard, AqiStandard.cnComputed);
      expect(r.value, 100);
      expect(r.windowShort, isFalse);
    });

    test('自算缺 pm10 → 只用 pm2_5 也要出结果', () {
      final r = decideAqi(
        aq: AirQuality(time: kNow, hourly: hourlyOf(pm25: 75)),
        now: kNow,
      );
      expect(r.standard, AqiStandard.cnComputed);
      expect(r.value, 100);
      expect(r.items.map((e) => e.pollutant), [Pollutant.pm25]);
    });

    test('窗口不足 24 点（新城市）→ windowShort=true', () {
      final r = decideAqi(
        aq: AirQuality(time: kNow, hourly: hourlyOf(count: 6, pm25: 35, pm10: 50)),
        now: kNow,
      );
      expect(r.standard, AqiStandard.cnComputed);
      expect(r.windowShort, isTrue);
    });

    test('只有实况浓度、没有逐小时 → 实况单点自算 + windowShort', () {
      final r = decideAqi(
        aq: AirQuality(time: kNow, pm25: 75, pm10: 150),
        now: kNow,
      );
      expect(r.standard, AqiStandard.cnComputed);
      expect(r.value, 100);
      expect(r.windowShort, isTrue);
    });

    test('实况单点路径里 CO 也做 μg → mg 换算', () {
      final r = decideAqi(aq: AirQuality(time: kNow, co: 4000), now: kNow);
      expect(r.standard, AqiStandard.cnComputed);
      expect(r.value, 100);
    });
  });

  group('Q-01 第 2 步：欧洲 AQI 兜底', () {
    test('只有 european_aqi → standard=eu，直接用源值', () {
      final r = decideAqi(aq: AirQuality(time: kNow, eaqi: 73), now: kNow);
      expect(r.standard, AqiStandard.eu);
      expect(r.value, 73);
      expect(r.isAvailable, isTrue);
    });

    test('不用 US AQI 兜底（口径不符）', () {
      final r = decideAqi(aq: AirQuality(time: kNow, usAqi: 181), now: kNow);
      expect(r.standard, AqiStandard.none);
      expect(r.value, isNull);
    });
  });

  group('Q-01 第 3 步：隐藏', () {
    test('什么都没有 → standard=none，不显示占位数字', () {
      final r = decideAqi(aq: AirQuality(time: kNow), now: kNow);
      expect(r.standard, AqiStandard.none);
      expect(r.value, isNull);
      expect(r.isAvailable, isFalse);
    });

    test('aq 为 null → none', () {
      final r = decideAqi(aq: null, now: kNow);
      expect(r.standard, AqiStandard.none);
      expect(r.isAvailable, isFalse);
    });

    test('逐小时全是 null 浓度 → 回落到 EAQI（若存在）', () {
      final r = decideAqi(
        aq: AirQuality(time: kNow, eaqi: 30, hourly: hourlyOf()),
        now: kNow,
      );
      expect(r.standard, AqiStandard.eu);
      expect(r.value, 30);
    });
  });

  group('Q-01 第 0 步 + 污染物明细', () {
    test('官方 cnAqi：数值用官方，明细用实况浓度自算（不改官方值）', () {
      final r = decideAqi(
        aq: AirQuality(
          time: kNow,
          cnAqi: 42,
          pm25: 75,
          pm10: 40,
          o3: 60,
          no2: 20,
          so2: 5,
          co: 500,
        ),
        now: kNow,
      );
      expect(r.standard, AqiStandard.cnOfficial);
      expect(r.value, 42, reason: '官方值优先，不能被自算覆盖');
      expect(r.items, isNotEmpty, reason: '有实况浓度时应能展示分项 IAQI');
      expect(r.primary, isNotNull);
    });

    test('官方 cnAqi 但无浓度 → 明细为空，仅显示官方值', () {
      final r = decideAqi(aq: AirQuality(time: kNow, cnAqi: 42), now: kNow);
      expect(r.standard, AqiStandard.cnOfficial);
      expect(r.value, 42);
      expect(r.items, isEmpty);
    });
  });

  group('Q-01 bandOf 入口', () {
    test('CN 口径走中国分档，EU 口径走欧洲分档', () {
      final cn = decideAqi(aq: AirQuality(time: kNow, cnAqi: 120), now: kNow);
      expect(bandOf(cn).label, '轻度污染');
      final eu = decideAqi(aq: AirQuality(time: kNow, eaqi: 120), now: kNow);
      expect(bandOf(eu).label, '严重污染'); // 欧洲 >100 极差
    });
  });
}
