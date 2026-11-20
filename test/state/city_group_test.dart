// P3-8 城市分组：state 层。分组必须能持久化、能在排序/增删后活下来，
// 而且「在某个分组里拖动」不能打乱其它分组的位置。
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/core/clock.dart';
import 'package:tianqi/data/cache/key_value_store.dart';
import 'package:tianqi/data/location/location_service.dart';
import 'package:tianqi/data/location/position_source.dart';
import 'package:tianqi/data/settings/settings_store.dart';
import 'package:tianqi/domain/models/geo_point.dart';
import 'package:tianqi/domain/models/location.dart';
import 'package:tianqi/state/city_notifier.dart';
import 'package:tianqi/state/providers.dart';

const int kNow = 1794671100;

const Location beijing = Location(
  id: 'geo:39.904,116.407',
  name: '北京',
  lat: 39.904,
  lon: 116.407,
  tz: 'Asia/Shanghai',
  nameSource: LocationNameSource.manual,
);
const Location hangzhou = Location(
  id: 'geo:30.294,120.164',
  name: '杭州',
  lat: 30.294,
  lon: 120.164,
  tz: 'Asia/Shanghai',
  nameSource: LocationNameSource.manual,
);
const Location chengdu = Location(
  id: 'geo:30.572,104.066',
  name: '成都',
  lat: 30.572,
  lon: 104.066,
  tz: 'Asia/Shanghai',
  nameSource: LocationNameSource.manual,
);

Future<ProviderContainer> makeContainer(
  MemoryKeyValueStore store, {
  List<LocationRecord>? seed,
}) async {
  if (seed != null) await CityStore(store).write(seed);
  final clock = FixedClock(kNow);
  return ProviderContainer(
    overrides: [
      keyValueStoreProvider.overrideWithValue(store),
      clockProvider.overrideWithValue(clock),
      locationServiceProvider.overrideWithValue(
        LocationService(
          source: FakePositionSource(position: const GeoPoint(30.294, 120.164)),
          store: store,
          clock: clock,
        ),
      ),
    ],
  );
}

Future<CityListState> initState(ProviderContainer container) async {
  container.read(cityListProvider);
  await container.read(cityListProvider.notifier).init();
  await Future<void>.delayed(Duration.zero);
  return container.read(cityListProvider);
}

const seed = <LocationRecord>[
  LocationRecord(location: beijing, order: 0),
  LocationRecord(location: hangzhou, order: 1),
  LocationRecord(location: chengdu, order: 2),
];

void main() {
  test('设置分组：状态里能看到组名，分组写进持久化', () async {
    final store = MemoryKeyValueStore();
    final container = await makeContainer(store, seed: seed);
    addTearDown(container.dispose);
    await initState(container);

    final ok = await container
        .read(cityListProvider.notifier)
        .setGroup(beijing.id, '家');
    expect(ok, isTrue);

    final state = container.read(cityListProvider);
    expect(state.groups, <String>['家']);
    expect(
      state.records.firstWhere((r) => r.location.id == beijing.id).group,
      '家',
    );

    final persisted = await CityStore(store).read();
    expect(
      persisted.firstWhere((r) => r.location.id == beijing.id).group,
      '家',
    );
  });

  test('组名会被规范化：空白 / 超长', () async {
    final store = MemoryKeyValueStore();
    final container = await makeContainer(store, seed: seed);
    addTearDown(container.dispose);
    await initState(container);

    final notifier = container.read(cityListProvider.notifier);
    await notifier.setGroup(beijing.id, '  家  ');
    await notifier.setGroup(hangzhou.id, '一二三四五六七八九十');

    expect(container.read(cityListProvider).groups, <String>['家', '一二三四五六七八']);
  });

  test('重复设置同一个组 → 返回 false（不产生多余写盘）', () async {
    final store = MemoryKeyValueStore();
    final container = await makeContainer(store, seed: seed);
    addTearDown(container.dispose);
    await initState(container);

    final notifier = container.read(cityListProvider.notifier);
    expect(await notifier.setGroup(beijing.id, '家'), isTrue);
    expect(await notifier.setGroup(beijing.id, ' 家 '), isFalse);
  });

  test('移出分组用 null，组名随之消失', () async {
    final store = MemoryKeyValueStore();
    final container = await makeContainer(store, seed: seed);
    addTearDown(container.dispose);
    await initState(container);

    final notifier = container.read(cityListProvider.notifier);
    await notifier.setGroup(beijing.id, '家');
    expect(await notifier.setGroup(beijing.id, null), isTrue);
    expect(container.read(cityListProvider).groups, isEmpty);
  });

  test('「当前位置」不参与分组：setGroup 返回 false', () async {
    final store = MemoryKeyValueStore();
    final container = await makeContainer(
      store,
      seed: const <LocationRecord>[
        LocationRecord(
          location: Location(
            id: 'cur:30.294,120.164',
            name: '当前位置',
            lat: 30.294,
            lon: 120.164,
            tz: 'Asia/Shanghai',
            isCurrentLocation: true,
            nameSource: LocationNameSource.coords,
          ),
          order: -1,
        ),
        LocationRecord(location: beijing, order: 0),
      ],
    );
    addTearDown(container.dispose);
    await initState(container);

    final state = container.read(cityListProvider);
    final currentId = state.records
        .firstWhere((r) => r.location.isCurrentLocation)
        .location
        .id;
    final ok = await container
        .read(cityListProvider.notifier)
        .setGroup(currentId, '家');
    expect(ok, isFalse);
    expect(container.read(cityListProvider).groups, isEmpty);
  });

  test('排序不会丢掉分组（回归：重建 records 必须按 id 带回 group）', () async {
    final store = MemoryKeyValueStore();
    final container = await makeContainer(store, seed: seed);
    addTearDown(container.dispose);
    await initState(container);

    final notifier = container.read(cityListProvider.notifier);
    await notifier.setGroup(beijing.id, '家');
    await notifier.reorder(0, 2); // 把北京拖到末尾

    final state = container.read(cityListProvider);
    expect(
      state.records.firstWhere((r) => r.location.id == beijing.id).group,
      '家',
      reason: '重排后分组不能丢',
    );
    expect(state.groups, <String>['家']);
  });

  test('在分组视图里重排：其它分组的城市位置不动', () async {
    final store = MemoryKeyValueStore();
    final container = await makeContainer(store, seed: seed);
    addTearDown(container.dispose);
    await initState(container);

    final notifier = container.read(cityListProvider.notifier);
    await notifier.setGroup(beijing.id, '家');
    await notifier.setGroup(hangzhou.id, '家');
    // 当前顺序：北京(家) 杭州(家) 成都(未分组)

    await notifier.reorderSubset(<String>[hangzhou.id, beijing.id]);

    final ids = container
        .read(cityListProvider)
        .records
        .map((r) => r.location.id)
        .toList();
    expect(ids, <String>[hangzhou.id, beijing.id, chengdu.id]);
  });

  test('删除城市后分组名跟着消失（不残留空分组）', () async {
    final store = MemoryKeyValueStore();
    final container = await makeContainer(store, seed: seed);
    addTearDown(container.dispose);
    await initState(container);

    final notifier = container.read(cityListProvider.notifier);
    await notifier.setGroup(beijing.id, '家');
    expect(container.read(cityListProvider).groups, <String>['家']);

    await notifier.remove(beijing.id);
    expect(container.read(cityListProvider).groups, isEmpty);
  });

  test('重命名分组：组内城市一起改名', () async {
    final store = MemoryKeyValueStore();
    final container = await makeContainer(store, seed: seed);
    addTearDown(container.dispose);
    await initState(container);

    final notifier = container.read(cityListProvider.notifier);
    await notifier.setGroup(beijing.id, '家');
    await notifier.setGroup(hangzhou.id, '家');

    expect(await notifier.renameGroup('家', '常驻'), isTrue);
    final state = container.read(cityListProvider);
    expect(state.groups, <String>['常驻']);
    expect(
      state.records
          .where((r) => r.group == '常驻')
          .map((r) => r.location.id)
          .toSet(),
      <String>{beijing.id, hangzhou.id},
    );
  });

  test('重命名到已存在的组 → 合并，不会出现两个同名组', () async {
    final store = MemoryKeyValueStore();
    final container = await makeContainer(store, seed: seed);
    addTearDown(container.dispose);
    await initState(container);

    final notifier = container.read(cityListProvider.notifier);
    await notifier.setGroup(beijing.id, '家');
    await notifier.setGroup(hangzhou.id, '公司');

    expect(await notifier.renameGroup('公司', '家'), isTrue);
    expect(container.read(cityListProvider).groups, <String>['家']);
  });

  test('重命名：同名 / 空名 / 不存在的组都返回 false', () async {
    final store = MemoryKeyValueStore();
    final container = await makeContainer(store, seed: seed);
    addTearDown(container.dispose);
    await initState(container);

    final notifier = container.read(cityListProvider.notifier);
    await notifier.setGroup(beijing.id, '家');

    expect(await notifier.renameGroup('家', ' 家 '), isFalse);
    expect(await notifier.renameGroup('家', '   '), isFalse);
    expect(await notifier.renameGroup('不存在', '新名'), isFalse);
  });

  test('解散分组：城市回到未分组，一个都不少', () async {
    final store = MemoryKeyValueStore();
    final container = await makeContainer(store, seed: seed);
    addTearDown(container.dispose);
    await initState(container);

    final notifier = container.read(cityListProvider.notifier);
    await notifier.setGroup(beijing.id, '家');
    await notifier.setGroup(hangzhou.id, '家');

    expect(await notifier.removeGroup('家'), 2);
    final state = container.read(cityListProvider);
    expect(state.groups, isEmpty);
    expect(state.records, hasLength(3), reason: '解散分组不能顺手删城市');
    expect(state.records.every((r) => r.group == null), isTrue);
    expect(await notifier.removeGroup('家'), 0, reason: '分组已不存在 → 0');
  });

  test('重启后重命名/解散的结果同样落盘', () async {
    final store = MemoryKeyValueStore();
    final first = await makeContainer(store, seed: seed);
    await initState(first);
    final notifier = first.read(cityListProvider.notifier);
    await notifier.setGroup(beijing.id, '家');
    await notifier.renameGroup('家', '常驻');
    await notifier.removeGroup('常驻');
    first.dispose();

    final second = await makeContainer(store);
    addTearDown(second.dispose);
    expect((await initState(second)).groups, isEmpty);
  });

  test('重启后分组仍在（持久化往返）', () async {
    final store = MemoryKeyValueStore();
    final first = await makeContainer(store, seed: seed);
    await initState(first);
    await first.read(cityListProvider.notifier).setGroup(beijing.id, '公司');
    first.dispose();

    final second = await makeContainer(store);
    addTearDown(second.dispose);
    final state = await initState(second);
    expect(state.groups, <String>['公司']);
  });
}
