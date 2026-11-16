import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/location/location_service.dart';
import '../data/settings/settings_store.dart';
import '../domain/models/legal_consent.dart';
import '../domain/models/location.dart';
import '../domain/search/l02_resolve_name.dart';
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
    this.locationPermissionDenied = false,
    this.tempRevision = 0,
  });

  final List<LocationRecord> records;
  final String? currentId;
  final bool isInitialized;

  /// D1：首启不阻塞，直接展示默认城市 + 一次性「添加你所在城市」提示条。
  final bool showAddCityHint;

  /// P2-7：用户拒绝了定位权限 → 首页给出「去设置」引导。
  final bool locationPermissionDenied;

  /// P1-5：列表温度预取完成一批后自增，卡片据此重读缓存。
  final int tempRevision;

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
    bool? locationPermissionDenied,
    int? tempRevision,
    bool clearMessage = false,
  }) => CityListState(
    records: records ?? this.records,
    currentId: currentId ?? this.currentId,
    isInitialized: isInitialized ?? this.isInitialized,
    showAddCityHint: showAddCityHint ?? this.showAddCityHint,
    lastMessage: clearMessage ? null : (lastMessage ?? this.lastMessage),
    locationPermissionDenied:
        locationPermissionDenied ?? this.locationPermissionDenied,
    tempRevision: tempRevision ?? this.tempRevision,
  );
}

/// 城市列表维护：加载、定位降级、增删、排序、切换。
///
/// P1-6（数据丢失类 bug 不能以「未复现」结案）：
/// - 所有读写串行化（[_exclusive]），杜绝并发删除/拖拽互相覆盖；
/// - 每次写前把旧值存进 `cities:backup`，主键被意外写空时用备份恢复；
/// - 删除是幂等的：同一 id 第二次删除直接成功返回，不当作失败；
/// - 变更日志落 `cities:changeLog`（保留最近 30 条），便于事后定位。
class CityNotifier extends Notifier<CityListState> {
  Future<void> _queue = Future<void>.value();
  bool _prefetching = false;
  bool _disposed = false;

  @override
  CityListState build() {
    ref.onDispose(() => _disposed = true);
    Future.microtask(init);
    return const CityListState();
  }

  /// 异步回调里改状态前先确认还活着：离开城市页时预取/反查可能仍在飞行中。
  void _set(CityListState next) {
    if (_disposed) return;
    state = next;
  }

  CityStore get _store => ref.read(cityStoreProvider);

  Future<T> _exclusive<T>(Future<T> Function() action) {
    final result = _queue.then((_) => action());
    _queue = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<void> init() => _exclusive(_init);

  Future<void> _init() async {
    if (state.isInitialized) return;

    final persisted = await _store.readRecovering();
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
    final consent = ref.read(consentProvider);
    final resolution = await ref
        .read(locationServiceProvider)
        .resolve(
          lastViewedCity: settings.home,
          defaultCity: settings.home ?? kDefaultCity,
          // P0-4：「仅浏览」连权限都不申请。未决定时主屏根本不会构建（ConsentGate），
          // 所以这里只认「显式选择仅浏览」，不再把 undecided 当作拒绝。
          skipGps: consent.status == ConsentStatus.browseOnly,
        );
    final location = resolution.location ?? kDefaultCity;

    state = CityListState(
      records: [LocationRecord(location: location, order: 0)],
      currentId: location.id,
      isInitialized: true,
      showAddCityHint: resolution.step != LocationStep.gps,
      locationPermissionDenied: resolution.permissionDenied,
    );
    await _persist(op: 'init', before: const <LocationRecord>[]);

    // P1-4：定位城市名反查要「允许后到」，绝不能挡住首屏。
    if (location.isCurrentLocation) unawaited(_backfillName(location));
  }

  Future<void> _persist({
    required String op,
    required List<LocationRecord> before,
  }) async {
    // 写前快照：主键一旦被写成空/半截，下次启动能从备份恢复。
    if (before.isNotEmpty) await _store.writeBackup(before);
    await _store.write(state.records);
    final id = state.currentId;
    if (id != null) await _store.writeCurrentId(id);
    await _store.appendChangeLog(
      '$op ${before.length}->${state.records.length}',
    );
  }

  /// 添加：同城不新增（L-08 50km 判定）。
  Future<bool> add(Location location) => _exclusive(() async {
    final before = state.records;
    final result = addCity(state.cities, location);
    if (!result.added) {
      state = state.copyWith(lastMessage: result.message);
      return false;
    }
    final records = _toRecords(result.cities);
    state = state.copyWith(records: records, lastMessage: null);
    await _persist(op: 'add', before: before);
    return true;
  });

  /// 删除。幂等：id 已不存在时返回 true（重复的 dismiss 回调不再报错）。
  ///
  /// 隐私：删城市必须同时删掉该城市的缓存快照与坐标（隐私政策承诺），
  /// 并把写前备份也刷新成删除后的列表——否则「已删除」的坐标还会留在 backup 里。
  Future<bool> remove(String id) => _exclusive(() async {
    final before = state.records;
    final target = before
        .where((r) => r.location.id == id)
        .map((r) => r.location)
        .toList();
    if (target.isEmpty) return true;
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
    await _persist(op: 'remove', before: before);
    // 删缓存 + 备份里也不留被删城市的坐标。
    await ref.read(repositoryProvider).purgeCache(target.first);
    await _store.writeBackup(state.records);
    return true;
  });

  Future<void> reorder(int from, int to) => _exclusive(() async {
    final before = state.records;
    if (from < 0 || from >= state.cities.length) return;
    if (to < 0 || to > state.cities.length) return;
    final cities = reorderCities(state.cities, from, to);
    state = state.copyWith(records: _toRecords(cities));
    await _persist(op: 'reorder', before: before);
  });

  Future<void> select(String id) => _exclusive(() async {
    if (state.currentId == id) return;
    final before = state.records;
    state = state.copyWith(currentId: id);
    await _persist(op: 'select', before: before);
  });

  /// P1-4：用经纬度反查城市名并回填（不阻塞、失败静默）。
  Future<void> _backfillName(Location loc) async {
    final repo = ref.read(repositoryProvider);
    final resolved = await repo.resolveName(loc);
    final candidate = resolved.candidate;
    // 只有 25km 内命中才回填；过远退回「当前位置」，避免把几十公里外的城市名安上。
    if (candidate == null || resolved.kind != LocationNameKind.geocode) return;
    if (!state.records.any((r) => r.location.id == loc.id)) return;

    final before = state.records;
    final records = before
        .map(
          (r) => r.location.id == loc.id
              ? r.copyWith(
                  location: r.location.copyWith(
                    name: candidate.name,
                    admin1: candidate.admin1,
                    country: candidate.country,
                    countryCode: candidate.countryCode,
                    nameSource: LocationNameSource.geocode,
                  ),
                )
              : r,
        )
        .toList();
    _set(state.copyWith(records: records));
    if (_disposed) return;
    await _persist(op: 'name', before: before);
  }

  /// P1-5：进入城市列表时，对没有缓存的城市批量补温度。
  ///
  /// 并发 ≤3；日额度用完就停；一次运行内不重入。
  Future<void> prefetchMissingTemps() async {
    if (_prefetching || !state.isInitialized) return;
    _prefetching = true;
    try {
      final repo = ref.read(repositoryProvider);
      final budget = repo.budget;
      final targets = <Location>[];
      for (final record in state.records) {
        final loc = record.location;
        if (await repo.hasCachedForecast(loc)) continue;
        targets.add(loc);
      }
      if (targets.isEmpty) return;

      final queue = <Location>[...targets];
      Future<void> worker() async {
        while (queue.isNotEmpty) {
          if (budget.isDailyBudgetExhausted) return;
          final loc = queue.removeAt(0);
          final ok = await repo.prefetchForecast(loc);
          if (ok && !_disposed) {
            _set(state.copyWith(tempRevision: state.tempRevision + 1));
          }
        }
      }

      await Future.wait(List<Future<void>>.generate(3, (_) => worker()));
    } finally {
      _prefetching = false;
    }
  }

  void dismissAddCityHint() => state = state.copyWith(showAddCityHint: false);

  void dismissLocationDenied() =>
      state = state.copyWith(locationPermissionDenied: false);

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
