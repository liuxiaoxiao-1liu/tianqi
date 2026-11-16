// S-01 源选择（05 §S-01）。
//
// 断言：国内坐标 + 两源健康 → 选和风（便宜/优先级高）；和风降级 → 第二源；海外坐标 → 第二源；
// 彩云 implemented=false 不入选；无候选 → null（CacheOnly）。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/models/geo_point.dart';
import 'package:tianqi/domain/provider/capability.dart';
import 'package:tianqi/domain/provider/s01_router.dart';
import 'package:tianqi/domain/provider/weather_provider.dart';

const int kNow = 1794671100;
const GeoPoint kHangzhou = GeoPoint(30.294, 120.164);
const GeoPoint kParis = GeoPoint(48.8566, 2.3522);

CapabilitySet caps(List<Capability> c) => CapabilitySet.of(c);

const List<Capability> kCoreCaps = [
  Capability.forecast,
  Capability.hourly,
  Capability.daily,
  Capability.minutely,
  Capability.alert,
  Capability.aqiCn,
  Capability.geocode,
];

ProviderDescriptor qweather({bool implemented = true}) => ProviderDescriptor(
      id: 'qweather',
      label: '和风天气',
      declared: caps(kCoreCaps),
      verified: caps(kCoreCaps),
      costPerCallYuan: 0.0007,
      attribution: '数据来源：和风天气',
      domesticOnly: true,
      implemented: implemented,
      priority: 0,
    );

ProviderDescriptor genericSource() => ProviderDescriptor(
      id: 'generic-source',
      label: '通用第二源（测试夹具）',
      declared: caps([Capability.forecast, Capability.hourly, Capability.daily, Capability.minutely, Capability.geocode]),
      verified: caps([Capability.forecast, Capability.hourly, Capability.daily, Capability.minutely, Capability.geocode]),
      costPerCallYuan: 0,
      attribution: 'test',
      implemented: true,
      priority: 1,
    );

ProviderDescriptor caiyun() => ProviderDescriptor(
      id: 'caiyun',
      label: '彩云天气',
      declared: caps(kCoreCaps),
      verified: caps(kCoreCaps),
      costPerCallYuan: 0.0025,
      attribution: '数据来源：彩云天气',
      domesticOnly: true,
      implemented: false, // 未实现：不进打分池
      priority: -1,
    );

ProviderHealth healthy(String id, Capability c) =>
    ProviderHealth(providerId: id, capability: c, successRate: 0.98);

ProviderHealth degraded(String id, Capability c, {int extra = 300}) =>
    ProviderHealth(providerId: id, capability: c, successRate: 0.4, cooldownUntil: kNow + extra);

void main() {
  const router = SourceRouter();

  group('S-01 国内城市', () {
    test('两源都健康 → 选和风（国内优先 + 预警能力）', () {
      final p = router.select(
        capability: Capability.forecast,
        coords: kHangzhou,
        providers: [qweather(), genericSource()],
        health: [healthy('qweather', Capability.forecast), healthy('generic-source', Capability.forecast)],
        now: kNow,
      );
      expect(p?.id, 'qweather');
    });

    test('和风进入降级域（冷却中）→ 选第二源', () {
      final p = router.select(
        capability: Capability.forecast,
        coords: kHangzhou,
        providers: [qweather(), genericSource()],
        health: [degraded('qweather', Capability.forecast), healthy('generic-source', Capability.forecast)],
        now: kNow,
      );
      expect(p?.id, 'generic-source');
    });

    test('冷却期结束后和风恢复可选', () {
      final p = router.select(
        capability: Capability.forecast,
        coords: kHangzhou,
        providers: [qweather(), genericSource()],
        health: [
          ProviderHealth(providerId: 'qweather', capability: Capability.forecast, cooldownUntil: kNow - 1),
          healthy('generic-source', Capability.forecast),
        ],
        now: kNow,
      );
      expect(p?.id, 'qweather');
    });

    test('健康度按 (provider, capability) 隔离：预报挂了不影响空气质量选择', () {
      final p = router.select(
        capability: Capability.aqiCn,
        coords: kHangzhou,
        providers: [qweather(), genericSource()],
        health: [degraded('qweather', Capability.forecast)],
        now: kNow,
      );
      expect(p?.id, 'qweather');
    });
  });

  group('S-01 海外城市', () {
    test('海外坐标 → 第二源（和风 domesticOnly 不覆盖）', () {
      final p = router.select(
        capability: Capability.forecast,
        coords: kParis,
        providers: [qweather(), genericSource()],
        health: [healthy('qweather', Capability.forecast), healthy('generic-source', Capability.forecast)],
        now: kNow,
      );
      expect(p?.id, 'generic-source');
    });

    test('只有和风时海外坐标 → null（CacheOnly）', () {
      final p = router.select(
        capability: Capability.forecast,
        coords: kParis,
        providers: [qweather()],
        health: const [],
        now: kNow,
      );
      expect(p, isNull);
    });
  });

  group('S-01 implemented 过滤', () {
    test('彩云 implemented=false 不参与打分（即使最便宜）', () {
      final p = router.select(
        capability: Capability.forecast,
        coords: kHangzhou,
        providers: [caiyun(), genericSource()],
        health: const [],
        now: kNow,
      );
      expect(p?.id, 'generic-source');
    });

    test('候选为空 → null（CacheOnly + 提示数据可能不新）', () {
      final p = router.select(
        capability: Capability.forecast,
        coords: kHangzhou,
        providers: const [],
        health: const [],
        now: kNow,
      );
      expect(p, isNull);
    });

    test('能力位缺失（typhoon）→ null', () {
      final p = router.select(
        capability: Capability.typhoon,
        coords: kHangzhou,
        providers: [qweather(), genericSource()],
        health: const [],
        now: kNow,
      );
      expect(p, isNull);
    });

    test('声明有但实测没有（verified 缺 alert）→ 该能力不可选', () {
      final broken = ProviderDescriptor(
        id: 'qweather',
        label: '和风',
        declared: caps(kCoreCaps),
        verified: caps([Capability.forecast]), // 契约测试只验证了 forecast
        costPerCallYuan: 0.0007,
        attribution: '',
        domesticOnly: true,
        implemented: true,
        priority: 0,
      );
      final p = router.select(
        capability: Capability.alert,
        coords: kHangzhou,
        providers: [broken, genericSource()],
        health: const [],
        now: kNow,
      );
      expect(p, isNull);
      // forecast 仍可用
      expect(
        router.select(
          capability: Capability.forecast,
          coords: kHangzhou,
          providers: [broken, genericSource()],
          health: const [],
          now: kNow,
        )?.id,
        'qweather',
      );
    });
  });

  group('S-01 预算耗尽', () {
    test('budgetExhausted 时成本项拉满，但仍优先和风（能力更强）', () {
      const routerBudget = SourceRouter(budgetExhausted: true);
      final p = routerBudget.select(
        capability: Capability.forecast,
        coords: kHangzhou,
        providers: [qweather(), genericSource()],
        health: [healthy('qweather', Capability.forecast), healthy('generic-source', Capability.forecast)],
        now: kNow,
      );
      expect(p?.id, 'qweather');
    });
  });

  group('S-01 ProviderDescriptor.covers', () {
    test('domesticOnly 覆盖国内与港澳台包围盒', () {
      final q = qweather();
      expect(q.covers(kHangzhou), isTrue);
      expect(q.covers(const GeoPoint(22.3, 114.2)), isTrue); // 香港
      expect(q.covers(kParis), isFalse);
    });

    test('非 domesticOnly 覆盖全球', () {
      expect(genericSource().covers(kParis), isTrue);
      expect(genericSource().covers(kHangzhou), isTrue);
    });

    test('capabilities = declared & verified', () {
      final q = qweather();
      expect(q.capabilities.has(Capability.alert), isTrue);
      expect(q.capabilities.has(Capability.typhoon), isFalse);
    });
  });
}
