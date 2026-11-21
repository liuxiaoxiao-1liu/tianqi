// L-01「开局锁不到地点」修复的回归测试（2026-11-20）。
//
// 现象：真机上首启明明授权了定位，城市却落在默认城市（上海），且之后再也不会重新定位。
// 根因（两条）：
//   1. 只授粗略定位时系统回报 accuracy≈2000m，旧规则「<= 1000m」把真实定位判死；
//   2. 城市列表一旦持久化，`init()` 直接 return，之后再也不走定位。
//
// 这里锁住修复后的契约：
//   - 手动 `relocalize()` 成功后把当前城市换成「当前位置」；
//   - 失败不动当前城市，并给出可读原因；
//   - 位置变化 < 1km 时不新增条目、不重算天气；
//   - 启动时若当前城市是定位城市，会自动后台重定位（用户换城市后能自己跟上）。
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/core/clock.dart';
import 'package:tianqi/data/cache/key_value_store.dart';
import 'package:tianqi/data/location/location_service.dart';
import 'package:tianqi/data/location/position_source.dart';
import 'package:tianqi/domain/models/geo_point.dart';
import 'package:tianqi/domain/search/l01_fix_quality.dart';
import 'package:tianqi/state/city_notifier.dart';
import 'package:tianqi/state/providers.dart';

const int kNow = 1794671100;
const GeoPoint kHangzhou = GeoPoint(30.294, 120.164);
const GeoPoint kShanghai = GeoPoint(31.230, 121.473);

({ProviderContainer container, FakePositionSource source}) makeContainer({
  required MemoryKeyValueStore store,
  required FakePositionSource source,
}) {
  final clock = FixedClock(kNow);
  final container = ProviderContainer(
    overrides: [
      keyValueStoreProvider.overrideWithValue(store),
      clockProvider.overrideWithValue(clock),
      locationServiceProvider.overrideWithValue(
        LocationService(source: source, store: store, clock: clock),
      ),
    ],
  );
  return (container: container, source: source);
}

Future<CityListState> initState(ProviderContainer container) async {
  container.read(cityListProvider);
  await container.read(cityListProvider.notifier).init();
  await Future<void>.delayed(Duration.zero);
  return container.read(cityListProvider);
}

/// 让自动重定位（unawaited）跑完：它是排队执行的，需要几个事件循环。
Future<void> settle(ProviderContainer container) async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  group('手动重新定位', () {
    test('首启定位失败 → 默认城市；之后授权并定位成功 → 换成「当前位置」', () async {
      final store = MemoryKeyValueStore();
      final source = FakePositionSource(position: null, permissionGranted: false);
      final env = makeContainer(store: store, source: source);
      addTearDown(env.container.dispose);

      var state = await initState(env.container);
      expect(state.cities.single.id, kDefaultCity.id);
      expect(state.showAddCityHint, isTrue);

      // 用户在系统里打开了权限，且设备已有定位。
      source.permissionGranted = true;
      source.position = kHangzhou;

      final ok = await env.container.read(cityListProvider.notifier).relocalize();
      state = env.container.read(cityListProvider);
      expect(ok, isTrue);
      expect(state.cities.single.isCurrentLocation, isTrue);
      expect(state.currentId, state.cities.single.id);
      expect(state.showAddCityHint, isFalse, reason: '定位成功就不该再提示添加城市');
      expect(state.lastMessage, isNull, reason: '成功时不要留失败提示');
    });

    test('重新定位失败：当前城市不变，并给出「权限被拒」原因', () async {
      final store = MemoryKeyValueStore();
      final source = FakePositionSource(position: null, permissionGranted: false);
      final env = makeContainer(store: store, source: source);
      addTearDown(env.container.dispose);

      await initState(env.container);
      final before = env.container.read(cityListProvider);

      final ok = await env.container.read(cityListProvider.notifier).relocalize();
      final after = env.container.read(cityListProvider);
      expect(ok, isFalse);
      expect(after.currentId, before.currentId);
      expect(after.records, hasLength(before.records.length));
      expect(after.lastMessage, kRelocateDeniedMessage);
      expect(after.locationPermissionDenied, isTrue);
    });

    test('位置变化 < 1km：不新增条目，只收掉提示条', () async {
      final store = MemoryKeyValueStore();
      final source = FakePositionSource(position: kHangzhou);
      final env = makeContainer(store: store, source: source);
      addTearDown(env.container.dispose);

      var state = await initState(env.container);
      final id = state.currentId;
      expect(state.cities.single.isCurrentLocation, isTrue);

      source.position = const GeoPoint(30.2945, 120.1645);
      final ok = await env.container.read(cityListProvider.notifier).relocalize();
      state = env.container.read(cityListProvider);
      expect(ok, isTrue);
      expect(state.records, hasLength(1));
      expect(state.currentId, id, reason: '位置几乎没变，不应换条目 id');
    });

    test('位置明显变化（跨城市）：原地替换，不新增城市', () async {
      final store = MemoryKeyValueStore();
      final source = FakePositionSource(position: kHangzhou);
      final env = makeContainer(store: store, source: source);
      addTearDown(env.container.dispose);

      await initState(env.container);
      source.position = kShanghai;
      await env.container.read(cityListProvider.notifier).relocalize();
      final state = env.container.read(cityListProvider);
      expect(state.records, hasLength(1), reason: '「当前位置」恒为一条');
      expect(state.cities.single.isCurrentLocation, isTrue);
      expect(state.cities.single.lat, closeTo(kShanghai.lat, 0.001));
    });
  });

  group('启动时自动重定位', () {
    test('老数据里只剩默认兜底城市（上海）→ 升级后启动自动纠正到当前位置', () async {
      final store = MemoryKeyValueStore();
      final source = FakePositionSource(position: kHangzhou);
      // 模拟旧版本留下的「默认城市 上海」一条（当前城市就是它）。
      await store.setString(
        'cities',
        '[{"location":{"id":"geo:31.2304,121.4737","name":"上海",'
        '"lat":31.2304,"lon":121.4737,"tz":"Asia/Shanghai","admin1":"上海",'
        '"country":"中国","countryCode":"CN","isCurrentLocation":false,'
        '"nameSource":"manual"},"order":0}]',
      );
      await store.setString('cities:current', kDefaultCity.id);

      final env = makeContainer(store: store, source: source);
      addTearDown(env.container.dispose);
      await initState(env.container);
      await settle(env.container);

      final state = env.container.read(cityListProvider);
      expect(state.records, hasLength(1));
      expect(
        state.cities.single.isCurrentLocation,
        isTrue,
        reason: '只剩默认兜底城市时，启动应自动重定位（老用户不该永远卡在上海）',
      );
    });

    test('当前城市是定位城市 → 下次启动会后台更新到新位置', () async {
      final store = MemoryKeyValueStore();
      final source = FakePositionSource(position: kHangzhou);
      final first = makeContainer(store: store, source: source);
      final initial = await initState(first.container);
      expect(initial.cities.single.isCurrentLocation, isTrue);
      first.container.dispose();

      // 用户搬家：设备当前位置变了，城市列表已持久化（杭州那个点）。
      source.position = kShanghai;
      final second = makeContainer(store: store, source: source);
      addTearDown(second.container.dispose);
      await initState(second.container);
      await settle(second.container);

      final state = second.container.read(cityListProvider);
      expect(state.records, hasLength(1));
      expect(
        state.cities.single.lat,
        closeTo(kShanghai.lat, 0.001),
        reason: '启动时应自动重定位，而不是永远停在第一次的位置',
      );
    });
  });
}
