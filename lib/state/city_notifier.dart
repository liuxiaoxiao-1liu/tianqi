import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/location/location_service.dart';
import '../data/settings/settings_store.dart';
import '../domain/models/legal_consent.dart';
import '../domain/geo/haversine.dart';
import '../domain/models/location.dart'
    show Location, LocationNameSource;
import '../domain/search/l01_fix_quality.dart';
import '../domain/search/l02_resolve_name.dart';
import '../domain/search/l08_city_list.dart';
import '../domain/search/l09_city_groups.dart';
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

  /// P3-8：当前存在的分组名（去重、按首次出现排序）。「当前位置」恒为未分组。
  List<String> get groups => groupNames(
    records
        .where((LocationRecord r) => !r.location.isCurrentLocation)
        .map((LocationRecord r) => r.group),
  );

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
      // 「开局锁定」修正：下面两种情况启动时后台再定位一次——
      // 1) 当前城市本身是「定位城市」：用户换城市/移动后不用手动点；
      // 2) 列表里只有那条**默认兜底城市**（上海）：说明上次定位失败留下了兜底值，
      //    升级到修复版后应自动纠正（否则老用户会一直卡在「上海」）。
      // 用户手动选中过的其它城市不会被改：只在上面两条命中时才跑。
      final current = state.current;
      final onlyDefaultFallback =
          state.records.length == 1 && current?.id == kDefaultCity.id;
      if ((current?.isCurrentLocation ?? false) || onlyDefaultFallback) {
        unawaited(relocalize());
      }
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

  /// P3-8：把城市移入某个分组；`null` = 移出分组。
  ///
  /// 「当前位置」不参与分组（它恒置顶且不可删除，分组对它没有意义）。
  /// 返回 false 表示没有改动（城市不存在 / 是当前位置 / 组名规范化后没变）。
  Future<bool> setGroup(String id, String? group) => _exclusive(() async {
    final target = state.records.where(
      (LocationRecord r) => r.location.id == id,
    );
    if (target.isEmpty) return false;
    if (target.first.location.isCurrentLocation) return false;

    final name = normalizeGroupName(group);
    if (target.first.group == name) return false;

    final before = state.records;
    final records = before
        .map(
          (LocationRecord r) => r.location.id == id
              ? r.copyWith(group: name, clearGroup: name == null)
              : r,
        )
        .toList();
    state = state.copyWith(records: records);
    await _persist(op: name == null ? 'ungroup' : 'group', before: before);
    return true;
  });

  /// P3-8：重命名分组。目标名已存在时等价于「合并到那个组」。
  Future<bool> renameGroup(String from, String to) => _exclusive(() async {
    final source = normalizeGroupName(from);
    final target = normalizeGroupName(to);
    if (source == null || target == null || source == target) return false;
    final before = state.records;
    if (!before.any((LocationRecord r) => r.group == source)) return false;

    final records = before
        .map(
          (LocationRecord r) =>
              r.group == source ? r.copyWith(group: target) : r,
        )
        .toList();
    state = state.copyWith(records: records);
    await _persist(op: 'renameGroup', before: before);
    return true;
  });

  /// P3-8：解散分组——组内城市回到「未分组」，**城市本身不删**。
  /// 返回受影响的条目数（0 表示分组不存在）。
  Future<int> removeGroup(String name) => _exclusive(() async {
    final target = normalizeGroupName(name);
    if (target == null) return 0;
    final before = state.records;
    final hits = before.where((LocationRecord r) => r.group == target).length;
    if (hits == 0) return 0;

    final records = before
        .map(
          (LocationRecord r) =>
              r.group == target ? r.copyWith(clearGroup: true) : r,
        )
        .toList();
    state = state.copyWith(records: records);
    await _persist(op: 'removeGroup', before: before);
    return hits;
  });

  /// P3-8：按筛选视图里的新顺序重排。
  ///
  /// 只回填这些城市原来占的槽位，其它分组的城市位置不动——
  /// 否则在「家」里拖动会顺手把「未分组」的顺序打乱。
  Future<void> reorderSubset(List<String> orderedIds) => _exclusive(() async {
    final before = state.records;
    final cities = applyOrderToSubset(
      state.cities,
      orderedIds,
      (Location c) => c.id,
    );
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

  /// 重新定位（「开局锁不到地点」的修复路径）。
  ///
  /// 触发点：
  /// - 首页「添加你所在的城市」提示条 / 城市页的「重新定位」按钮（用户手动）；
  /// - 启动时当前城市是「定位城市」→ 后台自动跑一次（见 [_init]）。
  ///
  /// 只有真的拿到定位（`isCurrentLocation`）才改当前城市，绝不把用户手选的城市顶掉；
  /// 位置变化 < 1km 时只收掉提示条，不触发天气重算。
  Future<bool> relocalize() => _exclusive(_relocalize);

  Future<bool> _relocalize() async {
    final settings = ref.read(settingsProvider);
    final consent = ref.read(consentProvider);
    final resolution = await ref
        .read(locationServiceProvider)
        .resolve(
          lastViewedCity: settings.home,
          defaultCity: settings.home ?? kDefaultCity,
          skipGps: consent.status == ConsentStatus.browseOnly,
        );

    final located = resolution.location;
    if (located == null || !located.isCurrentLocation) {
      _set(
        state.copyWith(
          lastMessage: resolution.permissionDenied
              ? kRelocateDeniedMessage
              : kRelocateFailedMessage,
          locationPermissionDenied: resolution.permissionDenied,
        ),
      );
      return false;
    }

    final prev = state.current;
    if (prev != null &&
        prev.isCurrentLocation &&
        haversineLatLon(prev.lat, prev.lon, located.lat, located.lon) <= 1.0) {
      _set(state.copyWith(showAddCityHint: false, clearMessage: true));
      return true;
    }

    final before = state.records;
    final next = <LocationRecord>[];
    var replaced = false;
    for (final record in before) {
      final slot =
          record.location.isCurrentLocation ||
          (prev != null && record.location.id == prev.id);
      if (!replaced && slot) {
        next.add(
          LocationRecord(location: located, order: record.order, group: null),
        );
        replaced = true;
      } else {
        next.add(record);
      }
    }
    if (!replaced) {
      next.insert(0, LocationRecord(location: located, order: -1));
    }

    _set(
      state.copyWith(
        records: next,
        currentId: located.id,
        showAddCityHint: false,
        locationPermissionDenied: false,
        clearMessage: true,
      ),
    );
    await _persist(op: 'relocate', before: before);
    // 名称后到：不阻塞，反查回来再替换（P1-4）。
    unawaited(_backfillName(located));
    return true;
  }

  void dismissLocationDenied() =>
      state = state.copyWith(locationPermissionDenied: false);

  void clearMessage() => state = state.copyWith(clearMessage: true);

  List<LocationRecord> _toRecords(List<Location> cities) {
    // 分组是条目属性，重建 records 时必须按 id 带回来；
    // 否则任何一次排序/增删都会把用户分好的组清空（而且看起来像随机丢数据）。
    final groups = <String, String?>{
      for (final r in state.records) r.location.id: r.group,
    };
    // 「当前位置」固定置顶（order = -1），其余 0..n-1。
    var order = 0;
    return cities
        .map(
          (c) => c.isCurrentLocation
              ? LocationRecord(location: c, order: -1)
              : LocationRecord(
                  location: c,
                  order: order++,
                  group: groups[c.id],
                ),
        )
        .toList();
  }

  List<LocationRecord> _normalizeRecords(List<LocationRecord> records) {
    // order 冲突 → 重排为 0..n-1（L-08 边界）；分组原样保留。
    final sorted = [...records]..sort((a, b) => a.order.compareTo(b.order));
    var order = 0;
    return sorted
        .map(
          (r) => r.location.isCurrentLocation
              ? LocationRecord(location: r.location, order: -1)
              : LocationRecord(
                  location: r.location,
                  order: order++,
                  group: r.group,
                ),
        )
        .toList();
  }
}
