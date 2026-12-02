import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// 键值存储的抽象，便于用内存实现做单测（不 mock SharedPreferences 插件）。
abstract class KeyValueStore {
  Future<String?> getString(String key);
  Future<void> setString(String key, String value);
  Future<void> remove(String key);
  Future<Set<String>> keys();
}

/// SharedPreferences 单文件实现（预算 240KB，docs/06-测试与质量.md）。
class PrefsKeyValueStore implements KeyValueStore {
  SharedPreferences? _prefs;

  Future<SharedPreferences> get _instance async {
    return _prefs ??= await SharedPreferences.getInstance();
  }

  @override
  Future<String?> getString(String key) async =>
      (await _instance).getString(key);

  @override
  Future<void> setString(String key, String value) async =>
      (await _instance).setString(key, value);

  @override
  Future<void> remove(String key) async => (await _instance).remove(key);

  @override
  Future<Set<String>> keys() async => (await _instance).getKeys();
}

/// 内存实现（测试与降级路径）。
class MemoryKeyValueStore implements KeyValueStore {
  MemoryKeyValueStore([Map<String, String>? initial]) : _map = {...?initial};

  final Map<String, String> _map;

  @override
  Future<String?> getString(String key) async => _map[key];

  @override
  Future<void> setString(String key, String value) async => _map[key] = value;

  @override
  Future<void> remove(String key) async => _map.remove(key);

  @override
  Future<Set<String>> keys() async => _map.keys.toSet();

  /// 便于断言体积。
  int totalBytes() =>
      _map.values.fold<int>(0, (sum, v) => sum + utf8.encode(v).length);
}
