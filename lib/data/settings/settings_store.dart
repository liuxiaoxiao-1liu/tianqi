import 'dart:convert';

import '../../domain/models/location.dart';
import '../../domain/models/settings.dart';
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

  Future<List<LocationRecord>> read() async {
    final raw = await store.getString(_citiesKey);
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

/// 城市条目 = 位置 + 持久化顺序（order 冲突时重排为 0..n-1）。
class LocationRecord {
  const LocationRecord({required this.location, required this.order});

  final Location location;
  final int order;

  Map<String, dynamic> toJson() => {
    'location': location.toJson(),
    'order': order,
  };

  static LocationRecord fromJson(Map<String, dynamic> j) => LocationRecord(
    location: Location.fromJson(j['location'] as Map<String, dynamic>),
    order: (j['order'] as num?)?.toInt() ?? 0,
  );

  LocationRecord copyWith({Location? location, int? order}) => LocationRecord(
    location: location ?? this.location,
    order: order ?? this.order,
  );
}
