import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/location/location_service.dart';
import '../data/settings/settings_store.dart';
import '../domain/models/location.dart';
import '../domain/search/l08_city_list.dart';
import 'providers.dart';

/// 城市列表状态（L-08）。
class CityListState {
  const CityListState({
    this.records = const [],
    this.currentId,
    this.isInitialized = false,
    this.showAddCityHint = false,
    this.lastMessage,
  });

  final List<LocationRecord> records;
  final String? currentId;
  final bool isInitialized;

  /// D1：首启不阻塞，直接展示默认城市 + 一次性「添加你所在城市」提示条。
  final bool showAddCityHint;

  final String? lastMessage;

  List<Location> get cities => records.map((r) => r.location).toList();

  Location? get current {
    for (final r in records) {
      if (r.location.id == currentId) return r.location;
    }
    return records.isEmpty ? null : records.first.location;
  }

  CityListState copyWith({
    List<LocationRecord>? records,
    String? currentId,
    bool? isInitialized,
    bool? showAddCityHint,
    String? lastMessage,
    bool clearMessage = false,
  }) => CityListState(
    records: records ?? this.records,
    currentId: currentId ?? this.currentId,
    isInitialized: isInitialized ?? this.isInitialized,
    showAddCityHint: showAddCityHint ?? this.showAddCityHint,
    lastMessage: clearMessage ? null : (lastMessage ?? this.lastMessage),
  );
}

/// 城市列表维护：加载、定位降级、增删、排序、切换。
class CityNotifier extends Notifier<CityListState> {
  @override
  CityListState build() {
    Future.microtask(init);
    return const CityListState();
  }

  CityStore get _store => ref.read(cityStoreProvider);

  Future<void> init() async {
    if (state.isInitialized) return;

    final persisted = await _store.read();
    if (persisted.isNotEmpty) {
      final currentId = await _store.readCurrentId();
      state = CityListState(
        records: _normalizeRecords(persisted),
        currentId: currentId ?? persisted.first.location.id,
        isInitialized: true,
      );
      return;
    }

    // 首次启动：走 L-01 降级链（不阻塞首屏，失败就用默认城市）。
    final settings = ref.read(settingsProvider);
    final resolution = await ref
        .read(locationServiceProvider)
        .resolve(
          lastViewedCity: settings.home,
          defaultCity: settings.home ?? kDefaultCity,
        );
    final location = resolution.location ?? kDefaultCity;

    state = CityListState(
      records: [LocationRecord(location: location, order: 0)],
      currentId: location.id,
      isInitialized: true,
      showAddCityHint: resolution.step != LocationStep.gps,
    );
    await _persist();
  }

  Future<void> _persist() async {
    await _store.write(state.records);
    final id = state.currentId;
    if (id != null) await _store.writeCurrentId(id);
  }

  /// 添加：同城不新增（L-08 50km 判定）。
  Future<bool> add(Location location) async {
    final result = addCity(state.cities, location);
    if (!result.added) {
      state = state.copyWith(lastMessage: result.message);
      return false;
    }
    final records = _toRecords(result.cities);
    state = state.copyWith(records: records, lastMessage: null);
    await _persist();
    return true;
  }

  Future<bool> remove(String id) async {
    final result = removeCity(state.cities, id);
    if (!result.removed) {
      state = state.copyWith(lastMessage: result.message);
      return false;
    }
    final records = _toRecords(result.cities);
    final currentId = state.currentId == id
        ? (records.isEmpty ? null : records.first.location.id)
        : state.currentId;
    state = state.copyWith(
      records: records,
      currentId: currentId,
      lastMessage: null,
    );
    await _persist();
    return true;
  }

  Future<void> reorder(int from, int to) async {
    final cities = reorderCities(state.cities, from, to);
    state = state.copyWith(records: _toRecords(cities));
    await _persist();
  }

  Future<void> select(String id) async {
    state = state.copyWith(currentId: id);
    await _persist();
  }

  void dismissAddCityHint() => state = state.copyWith(showAddCityHint: false);

  void clearMessage() => state = state.copyWith(clearMessage: true);

  List<LocationRecord> _toRecords(List<Location> cities) {
    // 「当前位置」固定置顶（order = -1），其余 0..n-1。
    var order = 0;
    return cities
        .map(
          (c) => c.isCurrentLocation
              ? LocationRecord(location: c, order: -1)
              : LocationRecord(location: c, order: order++),
        )
        .toList();
  }

  List<LocationRecord> _normalizeRecords(List<LocationRecord> records) {
    // order 冲突 → 重排为 0..n-1（L-08 边界）。
    final sorted = [...records]..sort((a, b) => a.order.compareTo(b.order));
    return _toRecords(sorted.map((r) => r.location).toList());
  }
}
