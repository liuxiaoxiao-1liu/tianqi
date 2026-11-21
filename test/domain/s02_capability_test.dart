// S-02 能力协商（05 §S-02）。
//
// 断言：declared & verified；能力缺失时对应区块不渲染（UiCapabilities）；实测降级把 declared 打回。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/provider/capability.dart';

CapabilitySet caps(List<Capability> c) => CapabilitySet.of(c);

void main() {
  group('S-02 negotiate', () {
    test('capSet = declared ∩ verified', () {
      final declared = caps([Capability.forecast, Capability.minutely, Capability.alert]);
      final verified = caps([Capability.forecast, Capability.minutely]);
      final set = negotiate(declared, verified);
      expect(set.has(Capability.forecast), isTrue);
      expect(set.has(Capability.minutely), isTrue);
      expect(set.has(Capability.alert), isFalse);
    });

    test('实测全无 → 空集', () {
      final set = negotiate(caps([Capability.alert]), CapabilitySet.none);
      expect(set.isEmpty, isTrue);
    });

    test('intersect 不修改入参', () {
      final declared = caps([Capability.alert]);
      negotiate(declared, CapabilitySet.none);
      expect(declared.has(Capability.alert), isTrue);
    });

    test('| 并集', () {
      final a = caps([Capability.forecast]);
      final b = caps([Capability.minutely]);
      final both = a | b;
      expect(both.has(Capability.forecast), isTrue);
      expect(both.has(Capability.minutely), isTrue);
    });

    test('CapabilitySet.of 去重且不可变', () {
      final set = caps([Capability.forecast, Capability.forecast]);
      expect(set.values, hasLength(1));
      expect(() => set.values.add(Capability.alert), throwsUnsupportedError);
    });
  });

  group('S-02 UiCapabilities：缺失即整块不渲染', () {
    test('无 ALERT → showAlerts=false（不是灰显）', () {
      final ui = UiCapabilities(caps([Capability.forecast, Capability.minutely]));
      expect(ui.showAlerts, isFalse);
    });

    test('有 ALERT → showAlerts=true', () {
      final ui = UiCapabilities(caps([Capability.forecast, Capability.alert]));
      expect(ui.showAlerts, isTrue);
    });

    test('无 MINUTELY → 降水提示条不出现（走 hourly 概率兜底）', () {
      expect(UiCapabilities(caps([Capability.forecast])).showMinutely, isFalse);
      expect(UiCapabilities(caps([Capability.minutely])).showMinutely, isTrue);
    });

    test('无 AQI_CN → 走 Q-02 自算（aqiIsOfficial=false）', () {
      expect(UiCapabilities(caps([Capability.forecast])).aqiIsOfficial, isFalse);
      expect(UiCapabilities(caps([Capability.aqiCn])).aqiIsOfficial, isTrue);
    });

    test('空能力位 → 全部区块隐藏', () {
      final ui = UiCapabilities(CapabilitySet.none);
      expect(ui.showAlerts, isFalse);
      expect(ui.showMinutely, isFalse);
      expect(ui.aqiIsOfficial, isFalse);
    });
  });

  group('S-02 枚举完整性', () {
    test('8 个能力位都有中文标签', () {
      expect(Capability.values, hasLength(8));
      for (final c in Capability.values) {
        expect(c.label, isNotEmpty, reason: c.name);
      }
    });
  });
}
