// L-01 定位降级链（04 §L-01）。
//
// 断言：每层单独失败；48h 过期跳过；(0,0) 哨兵；精度 > 1000m 拒绝；全失败 → 默认城市。
//
// 说明：`(0,0)` 哨兵与 `accuracy > 1000m` 的过滤写在 `GeolocatorPositionSource`
// （需要 platform channel，单测环境无法驱动）。这里验证它依赖的两个原语
// （`GeoPoint.isNullIsland` / `isValid`）以及「适配器判定失败时返回 null，
// 降级链继续往下走」这一契约。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/core/clock.dart';
import 'package:tianqi/data/cache/key_value_store.dart';
import 'package:tianqi/data/location/location_service.dart';
import 'package:tianqi/data/location/position_source.dart';
import 'package:tianqi/domain/models/geo_point.dart';
import 'package:tianqi/domain/models/location.dart';

const int kNow = 1794671100;
const GeoPoint kHangzhou = GeoPoint(30.294, 120.164);

Location lastViewed() => const Location(
      id: 'geo:39.904,116.407',
      name: '北京',
      lat: 39.904,
      lon: 116.407,
      tz: 'Asia/Shanghai',
    );

void main() {
  group('L-01 第 1 层：GPS', () {
    test('权限 + 服务都正常 → 直接用当前定位，并持久化 lastKnown', () async {
      final store = MemoryKeyValueStore();
      final clock = FixedClock(kNow);
      final source = FakePositionSource(position: kHangzhou);
      final service = LocationService(source: source, store: store, clock: clock);

      final r = await service.resolve(lastViewedCity: lastViewed());
      expect(r.step, LocationStep.gps);
      expect(r.location!.isCurrentLocation, isTrue);
      expect(r.location!.name, '当前位置');
      expect(r.location!.id, 'geo:30.294,120.164');
      expect(r.location!.tz, 'Asia/Shanghai');
      expect(r.usedSteps, [LocationStep.gps]);
      expect(await service.readLastKnown(), isNotNull);
      expect(source.positionCalls, 1);
    });

    test('定位服务关闭 → 静默降到下一层', () async {
      final source = FakePositionSource(position: kHangzhou, serviceEnabled: false);
      final service = LocationService(source: source, store: MemoryKeyValueStore(), clock: FixedClock(kNow));
      final r = await service.resolve(lastViewedCity: lastViewed());
      expect(r.step, LocationStep.lastCity);
      expect(r.usedSteps, contains(LocationStep.gps));
      expect(source.positionCalls, 0);
    });

    test('权限被拒 → 静默降到下一层', () async {
      final source = FakePositionSource(position: kHangzhou, permissionGranted: false);
      final service = LocationService(source: source, store: MemoryKeyValueStore(), clock: FixedClock(kNow));
      final r = await service.resolve(lastViewedCity: lastViewed());
      expect(r.step, LocationStep.lastCity);
      expect(source.positionCalls, 0);
    });

    test('适配器返回 null（(0,0) 哨兵 / 精度 > 1000m / 超时）→ 降到下一层', () async {
      final source = FakePositionSource(position: null);
      final service = LocationService(source: source, store: MemoryKeyValueStore(), clock: FixedClock(kNow));
      final r = await service.resolve(lastViewedCity: lastViewed());
      expect(r.step, LocationStep.lastCity);
      expect(r.location!.id, 'geo:39.904,116.407');
    });
  });

  group('L-01 (0,0) 哨兵与精度原语', () {
    test('(0,0) 被 isNullIsland 判定为定位失败', () {
      const p = GeoPoint(0, 0);
      expect(p.isNullIsland, isTrue);
      expect(p.isValid, isTrue, reason: '坐标本身合法，但语义上是哨兵值');
      expect(const GeoPoint(0.0001, 0).isNullIsland, isFalse);
    });

    test('越界坐标 isValid=false（适配器会拒绝）', () {
      const bad = GeoPoint(91, 181);
      expect(bad.isValid, isFalse);
    });

    test('精度 <= 1000m 的判定是适配器职责：这里验证合法坐标原样接受', () async {
      final source = FakePositionSource(position: const GeoPoint(30.2941, 120.1642));
      final service = LocationService(source: source, store: MemoryKeyValueStore(), clock: FixedClock(kNow));
      final r = await service.resolve();
      expect(r.step, LocationStep.gps);
    });
  });

  group('L-01 第 2 层：上次成功定位（48h）', () {
    test('48h 内 → 用 lastKnown，标记 isCurrentLocation', () async {
      final store = MemoryKeyValueStore();
      final clock = FixedClock(kNow);
      final source = FakePositionSource(position: null);
      final service = LocationService(source: source, store: store, clock: clock);
      await service.saveLastKnown(kHangzhou, 'Asia/Shanghai');

      final r = await service.resolve(lastViewedCity: lastViewed());
      expect(r.step, LocationStep.lastKnown);
      expect(r.location!.isCurrentLocation, isTrue);
      expect(r.location!.id, 'geo:30.294,120.164');
      expect(r.usedSteps, [LocationStep.gps, LocationStep.lastKnown]);
    });

    test('超过 48h → 跳过该层', () async {
      final clock = FixedClock(kNow);
      final service = LocationService(source: FakePositionSource(position: null), store: MemoryKeyValueStore(), clock: clock);
      await service.saveLastKnown(kHangzhou, 'Asia/Shanghai');
      clock.advance(48 * 3600 + 1);

      final r = await service.resolve(lastViewedCity: lastViewed());
      expect(r.step, LocationStep.lastCity);
    });

    test('正好 48h → 仍然接受（右闭）', () async {
      final clock = FixedClock(kNow);
      final service = LocationService(source: FakePositionSource(position: null), store: MemoryKeyValueStore(), clock: clock);
      await service.saveLastKnown(kHangzhou, 'Asia/Shanghai');
      clock.advance(48 * 3600);

      final r = await service.resolve(lastViewedCity: lastViewed());
      expect(r.step, LocationStep.lastKnown);
    });

    test('lastKnown 记录损坏 → 当没有', () async {
      final store = MemoryKeyValueStore({'location:lastKnown': '{broken'});
      final service = LocationService(source: FakePositionSource(position: null), store: store, clock: FixedClock(kNow));
      expect(await service.readLastKnown(), isNull);
      final r = await service.resolve(lastViewedCity: lastViewed());
      expect(r.step, LocationStep.lastCity);
    });
  });

  group('L-01 第 3/4 层：上次查看城市 / 默认城市', () {
    test('无 lastKnown → 上次查看的城市', () async {
      final service = LocationService(
        source: FakePositionSource(position: null),
        store: MemoryKeyValueStore(),
        clock: FixedClock(kNow),
      );
      final r = await service.resolve(lastViewedCity: lastViewed());
      expect(r.step, LocationStep.lastCity);
      expect(r.location!.name, '北京');
    });

    test('全部失败 → 默认城市（上海），不阻塞首屏', () async {
      final service = LocationService(
        source: FakePositionSource(position: null),
        store: MemoryKeyValueStore(),
        clock: FixedClock(kNow),
      );
      final r = await service.resolve();
      expect(r.step, LocationStep.defaultCity);
      expect(r.location!.name, '上海');
      expect(r.location!.lat, closeTo(31.2304, 1e-9));
      expect(r.location!.tz, 'Asia/Shanghai');
      expect(r.needManualPick, isFalse, reason: '首启不阻塞，直接用默认城市');
      expect(r.location, kDefaultCity);
    });

    test('设置里指定的默认城市优先于 kDefaultCity', () async {
      final custom = lastViewed();
      final service = LocationService(
        source: FakePositionSource(position: null),
        store: MemoryKeyValueStore(),
        clock: FixedClock(kNow),
      );
      final r = await service.resolve(defaultCity: custom);
      expect(r.step, LocationStep.defaultCity);
      expect(r.location!.id, custom.id);
    });

    test('每层失败都会被记入 usedSteps（counter 用途）', () async {
      final service = LocationService(
        source: FakePositionSource(position: null),
        store: MemoryKeyValueStore(),
        clock: FixedClock(kNow),
      );
      final r = await service.resolve();
      expect(r.usedSteps, [
        LocationStep.gps,
        LocationStep.lastKnown,
        LocationStep.lastCity,
        LocationStep.defaultCity,
      ]);
    });
  });
}
