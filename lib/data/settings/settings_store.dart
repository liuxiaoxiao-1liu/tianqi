import 'dart:convert';

import '../../domain/models/location.dart';
import '../../domain/models/settings.dart';
import '../../domain/search/l09_city_groups.dart';
import '../cache/key_value_store.dart';

/// 设置读写（SharedPreferences 单文件，§5.4）。
class SettingsStore {
  SettingsStore(this.store);

  final KeyValueStore store;

  static const String _key = 'settings';

  Future<AppSettings> read() async {
    final raw = await store.getString(_key);
    if (raw == null) return const AppSettings();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return const AppSettings();
      return AppSettings.fromJson(decoded);
    } catch (_) {
      return const AppSettings();
    }
  }

  Future<void> write(AppSettings settings) async =>
      store.setString(_key, jsonEncode(settings.toJson()));
}

/// 城市列表持久化（L-08：order 持久化，「当前位置」固定置顶）。
class CityStore {
  CityStore(this.store);

  final KeyValueStore store;

  static const String _citiesKey = 'cities';
  static const String _currentKey = 'cities:current';

  /// P1-6：写前快照（上一次的完整列表），用于主键被写坏时恢复。
  static const String _backupKey = 'cities:backup';

  /// P1-6：变更日志（只在本地，便于事后定位「5 城变 2 城」）。
  static const String _changeLogKey = 'cities:changeLog';
  static const int _changeLogLimit = 30;

  Future<List<LocationRecord>> read() async => _decode(await store.getString(_citiesKey));

  /// 读取列表；主键为空/损坏时回退到备份并把它写回主键。
  ///
  /// 数据丢失类问题不能靠「没复现」结案：只要主键丢了而备份还在，
  /// 这里就能把列表恢复回来，并且变更日志里能查到是哪一步写空的。
  Future<List<LocationRecord>> readRecovering() async {
    final primary = await read();
    if (primary.isNotEmpty) return primary;
    final backup = await readBackup();
    if (backup.isEmpty) return const [];
    await write(backup);
    await appendChangeLog('recover ${backup.length} from backup');
    return backup;
  }

  Future<List<LocationRecord>> readBackup() async =>
      _decode(await store.getString(_backupKey));

  Future<void> writeBackup(List<LocationRecord> records) =>
      store.setString(_backupKey, jsonEncode(records.map((r) => r.toJson()).toList()));

  Future<List<String>> readChangeLog() async {
    final raw = await store.getString(_changeLogKey);
    if (raw == null) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded.map((e) => e.toString()).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> appendChangeLog(String entry) async {
    final log = [...await readChangeLog(), entry];
    final trimmed = log.length > _changeLogLimit
        ? log.sublist(log.length - _changeLogLimit)
        : log;
    await store.setString(_changeLogKey, jsonEncode(trimmed));
  }

  List<LocationRecord> _decode(String? raw) {
    if (raw == null) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(LocationRecord.fromJson)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> write(List<LocationRecord> records) async => store.setString(
    _citiesKey,
    jsonEncode(records.map((r) => r.toJson()).toList()),
  );

  Future<String?> readCurrentId() => store.getString(_currentKey);

  Future<void> writeCurrentId(String id) => store.setString(_currentKey, id);
}

/// 城市条目 = 位置 + 持久化顺序（order 冲突时重排为 0..n-1）+ 可选分组（P3-8）。
class LocationRecord {
  const LocationRecord({
    required this.location,
    required this.order,
    this.group,
  });

  final Location location;
  final int order;

  /// 用户自定义分组名（`null` = 未分组）。
  ///
  /// 旧版本数据里没有这个键 → 读出来是 `null`，不需要升 schema、也不会丢城市。
  final String? group;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'location': location.toJson(),
    'order': order,
    // 未分组不写键：让没分过组的用户数据与旧版逐字节一致，方便回滚。
    if (group != null) 'group': group,
  };

  static LocationRecord fromJson(Map<String, dynamic> j) => LocationRecord(
    location: Location.fromJson(j['location'] as Map<String, dynamic>),
    order: (j['order'] as num?)?.toInt() ?? 0,
    group: normalizeGroupName(j['group'] as String?),
  );

  LocationRecord copyWith({
    Location? location,
    int? order,
    String? group,
    bool clearGroup = false,
  }) => LocationRecord(
    location: location ?? this.location,
    order: order ?? this.order,
    group: clearGroup ? null : (group ?? this.group),
  );
}
