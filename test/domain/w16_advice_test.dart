// W-16 建议规则引擎（03 §W-16）。
//
// 断言：每条规则单独触发；P0+P2 组合；全部 null → 默认；
// 冲突矩阵每一行（防暑+防晒合并、雷+带伞只留雷、橙红预警让位、预警不可用→中性文案）。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/advice/w16_advice.dart';
import 'package:tianqi/domain/models/weather_alert.dart';
import 'package:tianqi/domain/models/weather_kind.dart';
import 'package:tianqi/domain/weather/w14_precip_nowcast.dart';

List<AdviceKey> keysOf(List<Advice> a) => a.map((e) => e.key).toList();

WeatherAlert alert(String title, AlertSeverity severity) => WeatherAlert(
      id: title,
      title: title,
      severity: severity,
      startAt: 1794672000,
      endAt: 1794672000 + 6 * 3600,
    );

void main() {
  group('W-16 每条规则单独触发', () {
    test('P0 precipState=starting → 带伞', () {
      final a = buildAdvice(const AdviceInput(precipState: PrecipState.starting));
      expect(keysOf(a), [AdviceKey.umbrella]);
      expect(a.first.text, '建议带伞');
    });

    test('P0 precipState=ongoing → 带伞', () {
      expect(keysOf(buildAdvice(const AdviceInput(precipState: PrecipState.ongoing))),
          [AdviceKey.umbrella]);
    });

    test('P0 precipProbMax=60 → 大概率有雨（59 不触发）', () {
      expect(keysOf(buildAdvice(const AdviceInput(precipProbMax: 60))), [AdviceKey.rainLikely]);
      expect(keysOf(buildAdvice(const AdviceInput(precipProbMax: 59))), [AdviceKey.steady]);
    });

    test('P0 kind=thunder → 有雷电', () {
      expect(keysOf(buildAdvice(const AdviceInput(kind: WeatherKind.thunder))), [AdviceKey.thunder]);
    });

    test('P1 T=5 → 加厚衣物（5.1 不触发）', () {
      expect(keysOf(buildAdvice(const AdviceInput(apparentC: 5))), [AdviceKey.cold]);
      expect(keysOf(buildAdvice(const AdviceInput(apparentC: 5.1))), [AdviceKey.steady]);
    });

    test('P1 T=32 → 防暑（31.9 不触发）', () {
      expect(keysOf(buildAdvice(const AdviceInput(apparentC: 32))), [AdviceKey.heat]);
      expect(keysOf(buildAdvice(const AdviceInput(apparentC: 31.9))), [AdviceKey.steady]);
    });

    test('P1 wind=39 → 大风（38.9 不触发）', () {
      expect(keysOf(buildAdvice(const AdviceInput(windKmh: 39))), [AdviceKey.wind]);
      expect(keysOf(buildAdvice(const AdviceInput(windKmh: 38.9))), [AdviceKey.steady]);
    });

    test('P1 gust=50 → 大风（49.9 不触发）', () {
      expect(keysOf(buildAdvice(const AdviceInput(gustKmh: 50))), [AdviceKey.wind]);
      expect(keysOf(buildAdvice(const AdviceInput(gustKmh: 49.9))), [AdviceKey.steady]);
    });

    test('P2 uvMax=6 → 防晒（5.9 不触发）', () {
      expect(keysOf(buildAdvice(const AdviceInput(uvMax: 6))), [AdviceKey.uv]);
      expect(keysOf(buildAdvice(const AdviceInput(uvMax: 5.9))), [AdviceKey.steady]);
    });

    test('P2 kind=fog → 能见度低', () {
      expect(keysOf(buildAdvice(const AdviceInput(kind: WeatherKind.fog))), [AdviceKey.fog]);
    });

    test('P3 全部 null → 「天气平稳」默认', () {
      final a = buildAdvice(const AdviceInput());
      expect(keysOf(a), [AdviceKey.steady]);
      expect(a.first.text, '天气平稳');
    });

    test('预警不可用 + 无命中 → 中性文案（不给错误安心感）', () {
      final a = buildAdvice(const AdviceInput(alertsUnavailable: true));
      expect(keysOf(a), [AdviceKey.neutral]);
      expect(a.first.text, '暂未获取到预警信息');
    });
  });

  group('W-16 P0 + P2 组合', () {
    test('大概率有雨 + 防晒 → 两条，P0 在前', () {
      final a = buildAdvice(const AdviceInput(precipProbMax: 70, uvMax: 8));
      expect(keysOf(a), [AdviceKey.rainLikely, AdviceKey.uv]);
      expect(a.first.priority, 0);
      expect(a.last.priority, 2);
    });

    test('带伞 + 防晒 → 都保留（互不矛盾）', () {
      final a = buildAdvice(const AdviceInput(precipState: PrecipState.starting, uvMax: 8));
      expect(keysOf(a), [AdviceKey.umbrella, AdviceKey.uv]);
    });

    test('结果按 priority 升序且不超过 3 条', () {
      final a = buildAdvice(const AdviceInput(
        precipState: PrecipState.starting,
        kind: WeatherKind.thunder,
        apparentC: 33,
        windKmh: 45,
        uvMax: 9,
      ));
      expect(a.length, lessThanOrEqualTo(3));
      for (var i = 1; i < a.length; i++) {
        expect(a[i].priority, greaterThanOrEqualTo(a[i - 1].priority));
      }
    });
  });

  group('W-16 冲突消解矩阵', () {
    test('防暑 + 防晒 → 合并为「注意防暑防晒」一条', () {
      final a = buildAdvice(const AdviceInput(apparentC: 35, uvMax: 9));
      expect(keysOf(a), [AdviceKey.heatAndUv]);
      expect(a.first.text, '注意防暑防晒');
    });

    test('加厚衣物 + 大风 → 都保留', () {
      final a = buildAdvice(const AdviceInput(apparentC: 0, windKmh: 45));
      expect(keysOf(a), [AdviceKey.cold, AdviceKey.wind]);
    });

    test('雷 + 带伞 → 只留雷（语义已覆盖）', () {
      final a = buildAdvice(const AdviceInput(
        kind: WeatherKind.thunder,
        precipState: PrecipState.ongoing,
      ));
      expect(keysOf(a), [AdviceKey.thunder]);
    });

    test('天气平稳 + 任意其他 → 丢弃「平稳」', () {
      final a = buildAdvice(const AdviceInput(apparentC: 5, uvMax: 8));
      expect(keysOf(a), isNot(contains(AdviceKey.steady)));
      expect(keysOf(a), [AdviceKey.cold, AdviceKey.uv]);
    });

    test('橙色预警 + 任意建议 → 建议全部让位，只留预警', () {
      final a = buildAdvice(AdviceInput(
        apparentC: 35,
        uvMax: 9,
        kind: WeatherKind.thunder,
        alerts: [alert('暴雨橙色预警', AlertSeverity.orange)],
      ));
      expect(a, hasLength(1));
      expect(a.first.key, AdviceKey.alert);
      expect(a.first.text, '暴雨橙色预警');
    });

    test('红色预警同样让位', () {
      final a = buildAdvice(AdviceInput(
        apparentC: 35,
        alerts: [alert('暴雨红色预警', AlertSeverity.red)],
      ));
      expect(a, hasLength(1));
      expect(a.first.key, AdviceKey.alert);
    });

    test('黄色/蓝色预警不让位：普通建议照常', () {
      for (final sev in [AlertSeverity.yellow, AlertSeverity.blue]) {
        final a = buildAdvice(AdviceInput(
          apparentC: 35,
          alerts: [alert('高温黄色预警', sev)],
        ));
        expect(keysOf(a), [AdviceKey.heat], reason: sev.name);
      }
    });

    test('黄警 + 全部指标 null → 仍是「天气平稳」（预警条由 S-07 单独置顶）', () {
      final a = buildAdvice(AdviceInput(
        alerts: [alert('大风蓝色预警', AlertSeverity.blue)],
      ));
      expect(keysOf(a), [AdviceKey.steady]);
    });
  });

  group('W-16 去重与上限', () {
    test('同一 key 被多规则命中只留一次', () {
      // starting 与 ongoing 都会命中 umbrella，但只会出现一次
      final a = buildAdvice(const AdviceInput(precipState: PrecipState.starting));
      expect(a.where((e) => e.key == AdviceKey.umbrella), hasLength(1));
    });

    test('命中很多规则时只取前 3 条', () {
      final a = buildAdvice(const AdviceInput(
        precipState: PrecipState.starting,
        kind: WeatherKind.fog,
        apparentC: 5,
        windKmh: 45,
        uvMax: 9,
        precipProbMax: 80,
      ));
      expect(a.length, 3);
      expect(a.first.key, AdviceKey.umbrella); // P0 最高
    });

    test('AdviceKey 优先级常量符合手册（P0=0 … P3=3）', () {
      expect(AdviceKey.umbrella.priority, 0);
      expect(AdviceKey.thunder.priority, 0);
      expect(AdviceKey.cold.priority, 1);
      expect(AdviceKey.uv.priority, 2);
      expect(AdviceKey.steady.priority, 3);
    });
  });
}
