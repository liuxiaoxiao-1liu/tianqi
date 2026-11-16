// 09) state —— CityNotifier（L-08 / L-01 / D1 首启不阻塞）。
//
// 用 ProviderContainer + overrides 注入 MemoryKeyValueStore / FixedClock / FakePositionSource，
// 断言：首启默认城市、同城不重复添加、删除当前位置失败、持久化与排序。
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/core/clock.dart';
import 'package:tianqi/data/cache/key_value_store.dart';
import 'package:tianqi/data/location/location_service.dart';
import 'package:tianqi/data/location/position_source.dart';
import 'package:tianqi/domain/models/geo_point.dart';
import 'package:tianqi/domain/models/location.dart';
import 'package:tianqi/state/city_notifier.dart';
import 'package:tianqi/state/providers.dart';

const int kNow = 1794671100;

({ProviderContainer container, MemoryKeyValueStore store, FixedClock clock}) makeContainer({
  GeoPoint? position,
  bool permissionGranted = true,
  MemoryKeyValueStore? store,
}) {
  final kv = store ?? MemoryKeyValueStore();
  final clock = FixedClock(kNow);
  final source = FakePositionSource(
    position: position,
    permissionGranted: permissionGranted,
  );
  final container = ProviderContainer(
    overrides: [
      keyValueStoreProvider.overrideWithValue(kv),
      clockProvider.overrideWithValue(clock),
      locationServiceProvider.overrideWithValue(
        LocationService(source: source, store: kv, clock: clock),
      ),
    ],
  );
  return (container: container, store: kv, clock: clock);
}

Future<CityListState> initState(ProviderContainer container) async {
  container.read(cityListProvider);
  await container.read(cityListProvider.notifier).init();
  await Future<void>.delayed(Duration.zero);
  return container.read(cityListProvider);
}

void main() {
  group('首启', () {
    test('定位全失败 → 默认城市（上海），并显示一次性「添加你所在城市」提示条', () async {
      final env = makeContainer(position: null, permissionGranted: false);
      addTearDown(env.container.dispose);

      final state = await initState(env.container);
      expect(state.isInitialized, isTrue);
      expect(state.cities, hasLength(1));
      expect(state.cities.single.name, '上海');
      expect(state.cities.single.id, kDefaultCity.id);
      expect(state.currentId, kDefaultCity.id);
      expect(state.showAddCityHint, isTrue, reason: '非 GPS 路径 → 提示用户添加城市');
    });

    test('定位成功 → 当前位置条目，且不再提示添加', () async {
      final env = makeContainer(position: const GeoPoint(30.294, 120.164));
      addTearDown(env.container.dispose);

      final state = await initState(env.container);
      expect(state.cities.single.isCurrentLocation, isTrue);
      expect(state.cities.single.name, '当前位置');
      expect(state.showAddCityHint, isFalse);
      expect(state.currentId, state.cities.single.id);
    });

    test('已持久化的城市列表优先于定位（不走首启分支）', () async {
      final store = MemoryKeyValueStore({
        'cities': '[{"location":${'{"id":"geo:39.904,116.407","name":"北京","lat":39.904,"lon":116.407,"tz":"Asia/Shanghai","isCurrentLocation":false,"nameSource":"manual"}'},"order":0}]',
        'cities:current': 'geo:39.904,116.407',
      });
      final env = makeContainer(position: const GeoPoint(30.294, 120.164), store: store);
      addTearDown(env.container.dispose);

      final state = await initState(env.container);
      expect(state.cities.single.name, '北京');
      expect(state.currentId, 'geo:39.904,116.407');
      expect(state.showAddCityHint, isFalse);
    });

    test('init 幂等（重复调用不会重复添加）', () async {
      final env = makeContainer(position: null, permissionGranted: false);
      addTearDown(env.container.dispose);
      await initState(env.container);
      await env.container.read(cityListProvider.notifier).init();
      expect(env.container.read(cityListProvider).cities, hasLength(1));
    });
  });

  group('添加与去重', () {
    test('同城不重复添加（50km 内视为同一城市）', () async {
      final env = makeContainer(position: null, permissionGranted: false);
      addTearDown(env.container.dispose);
      await initState(env.container);

      final added = await env.container.read(cityListProvider.notifier).add(kDefaultCity);
      expect(added, isFalse);
      expect(env.container.read(cityListProvider).lastMessage, '已在列表中');
      expect(env.container.read(cityListProvider).cities, hasLength(1));
    });

    test('新城市追加到末尾并持久化', () async {
      final env = makeContainer(position: null, permissionGranted: false);
      addTearDown(env.container.dispose);
      await initState(env.container);

      const beijing = Location(
        id: 'geo:39.904,116.407',
        name: '北京',
        lat: 39.904,
        lon: 116.407,
        tz: 'Asia/Shanghai',
      );
      final added = await env.container.read(cityListProvider.notifier).add(beijing);
      expect(added, isTrue);
      expect(env.container.read(cityListProvider).cities.map((c) => c.name), ['上海', '北京']);
      expect(await env.store.getString('cities'), contains('北京'));
    });

    test('持久化后新建容器能读回（跨启动）', () async {
      final env = makeContainer(position: null, permissionGranted: false);
      addTearDown(env.container.dispose);
      await initState(env.container);
      await env.container.read(cityListProvider.notifier).add(const Location(
            id: 'geo:39.904,116.407',
            name: '北京',
            lat: 39.904,
            lon: 116.407,
            tz: 'Asia/Shanghai',
          ));

      final env2 = makeContainer(position: null, store: env.store);
      addTearDown(env2.container.dispose);
      final state = await initState(env2.container);
      expect(state.cities.map((c) => c.name), ['上海', '北京']);
    });
  });

  group('删除', () {
    test('当前位置不可删除', () async {
      final env = makeContainer(position: const GeoPoint(30.294, 120.164));
      addTearDown(env.container.dispose);
      final state = await initState(env.container);

      final id = state.cities.single.id;
      final removed = await env.container.read(cityListProvider.notifier).remove(id);
      expect(removed, isFalse);
      expect(env.container.read(cityListProvider).lastMessage, '当前位置不可删除');
      expect(env.container.read(cityListProvider).cities, hasLength(1));
    });

    test('普通城市可删除，并把 currentId 切到剩余第一条', () async {
      final env = makeContainer(position: null, permissionGranted: false);
      addTearDown(env.container.dispose);
      await initState(env.container);
      const beijing = Location(
        id: 'geo:39.904,116.407',
        name: '北京',
        lat: 39.904,
        lon: 116.407,
        tz: 'Asia/Shanghai',
      );
      await env.container.read(cityListProvider.notifier).add(beijing);
      await env.container.read(cityListProvider.notifier).select(beijing.id);

      final removed = await env.container.read(cityListProvider.notifier).remove(beijing.id);
      expect(removed, isTrue);
      expect(env.container.read(cityListProvider).cities.map((c) => c.name), ['上海']);
      expect(env.container.read(cityListProvider).currentId, kDefaultCity.id);
    });
  });

  group('排序与选择', () {
    test('reorder 调整顺序（order 重排为连续）', () async {
      final env = makeContainer(position: null, permissionGranted: false);
      addTearDown(env.container.dispose);
      await initState(env.container);
      await env.container.read(cityListProvider.notifier).add(const Location(
            id: 'geo:39.904,116.407',
            name: '北京',
            lat: 39.904,
            lon: 116.407,
            tz: 'Asia/Shanghai',
          ));
      await env.container.read(cityListProvider.notifier).reorder(0, 1);
      expect(env.container.read(cityListProvider).cities.map((c) => c.name), ['北京', '上海']);
    });

    test('select 切换当前城市并持久化', () async {
      final env = makeContainer(position: null, permissionGranted: false);
      addTearDown(env.container.dispose);
      await initState(env.container);
      const beijing = Location(
        id: 'geo:39.904,116.407',
        name: '北京',
        lat: 39.904,
        lon: 116.407,
        tz: 'Asia/Shanghai',
      );
      await env.container.read(cityListProvider.notifier).add(beijing);
      await env.container.read(cityListProvider.notifier).select(beijing.id);
      expect(env.container.read(cityListProvider).current?.name, '北京');
      expect(await env.store.getString('cities:current'), beijing.id);
    });

    test('dismissAddCityHint / clearMessage', () async {
      final env = makeContainer(position: null, permissionGranted: false);
      addTearDown(env.container.dispose);
      await initState(env.container);
      env.container.read(cityListProvider.notifier).dismissAddCityHint();
      expect(env.container.read(cityListProvider).showAddCityHint, isFalse);

      await env.container.read(cityListProvider.notifier).add(kDefaultCity);
      expect(env.container.read(cityListProvider).lastMessage, isNotNull);
      env.container.read(cityListProvider.notifier).clearMessage();
      expect(env.container.read(cityListProvider).lastMessage, isNull);
    });
  });
}
