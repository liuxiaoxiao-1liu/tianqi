import 'dart:convert';

import '../../core/clock.dart';
import '../../domain/cache_policy/c01_cache_key.dart';
import '../../domain/cache_policy/c06_lru.dart';
import '../../domain/cache_policy/c07_migration.dart';
import '../../domain/models/snapshot.dart';
import 'key_value_store.dart';

/// 缓存读写（C-06 实现 / C-07 迁移入口）。
abstract class CacheStore {
  Future<Snapshot?> read(String key);
  Future<void> write(Snapshot snapshot);
  Future<void> remove(String key);
  Future<List<String>> cachedKeys();
  Future<void> clear();

  /// 迁移期 shadow 缓存（C-06）：单独命名空间、单独计数，**不计入 20 条容量**。
  Future<void> writeShadow(Snapshot snapshot);
  Future<Snapshot?> readShadow(String key);
  Future<void> clearShadow();
}

/// 基于键值存储的缓存。
///
/// - 写入前裁剪（C-06）：hourly → 48、daily → 7，超 64KB 继续裁；
/// - 超容量按 lastAccess 批量淘汰；
/// - 读取时走 C-07 迁移，任何解析失败 → null（当作无缓存，无感知）。
class KeyValueCacheStore implements CacheStore {
  KeyValueCacheStore({
    required this.store,
    required this.clock,
    this.capacity = kMainCacheCapacity,
    this.maxEntryBytes = kMaxEntryBytes,
    this.migrations,
    this.touchIntervalSeconds = 60,
  });

  final KeyValueStore store;
  final Clock clock;
  final int capacity;
  final int maxEntryBytes;
  final Map<int, JsonMigration>? migrations;

  /// lastAccess 的最小写入间隔（秒）。
  ///
  /// LRU 精度到分钟级即可（容量 20 条、刷新间隔 ≥15 分钟），
  /// 换来的是「读缓存不再每次都写盘」。设 0 可恢复逐次精确记录。
  final int touchIntervalSeconds;

  static const String _prefix = 'cache:';
  static const String _indexKey = 'cache:index';
  static const String _shadowPrefix = 'shadow:';
  static const String _shadowIndexKey = 'shadow:index';

  @override
  Future<Snapshot?> read(String key) async {
    final raw = await store.getString('$_prefix$key');
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final migrated = migrateCacheJson(
        rawJson: decoded,
        currentVersion: kCacheSchemaVersion,
        migrations: migrations ?? defaultMigrations,
      );
      switch (migrated) {
        case CacheLoadDiscarded():
          return null;
        case CacheLoadOk():
          final snapshot = Snapshot.fromCacheJson(migrated.json);
          await _touch(key);
          return snapshot;
      }
    } catch (_) {
      // 解析异常一律当作无缓存（C-07 边界）。
      return null;
    }
  }

  @override
  Future<void> write(Snapshot snapshot) async {
    final trimmedForecast = snapshot.forecast == null
        ? null
        : Section(
            data: trimToBudget(
              snapshot.forecast!.data,
              maxBytes: maxEntryBytes,
            ),
            fetchedAt: snapshot.forecast!.fetchedAt,
          );
    final toWrite = trimmedForecast == null
        ? snapshot
        : snapshot.copyWith(forecast: trimmedForecast);

    var json = jsonEncode(toWrite.toCacheJson());
    // 仍超限：丢弃该条（不可再裁）——不能让一条数据挤爆预算。
    if (json.length > maxEntryBytes * 2) return;

    // 1.5.0：先写索引再写数据。
    //
    // 原顺序是「先数据、后索引」：索引写失败时数据已经在盘上，而淘汰逻辑
    // 只遍历索引 → 这条数据永远不会被读到、也永远不会被清掉，纯占空间。
    // 反过来写则最坏情况是「索引里有、数据没有」：读取时拿不到内容，
    // 下一次 write 会用同一 key 覆盖索引，_evictIfNeeded 也会把空条目清掉。
    final index = await _readIndex();
    index[snapshot.key] = clock.now();
    await _writeIndex(index);
    await store.setString('$_prefix${snapshot.key}', json);
    await _evictIfNeeded();
  }

  @override
  Future<void> remove(String key) async {
    await store.remove('$_prefix$key');
    final index = await _readIndex();
    index.remove(key);
    await _writeIndex(index);
  }

  @override
  Future<List<String>> cachedKeys() async => (await _readIndex()).keys.toList();

  @override
  Future<void> clear() async {
    final keys = await store.keys();
    for (final k in keys.where((k) => k.startsWith(_prefix)).toList()) {
      await store.remove(k);
    }
    await store.remove(_indexKey);
  }

  /// 刷新 lastAccess。
  ///
  /// 1.5.0：读路径不再每次都写盘。原来 `read()` 每次都 `_readIndex + _writeIndex`
  /// ——读一次缓存要写两次 SharedPreferences，冷启动首帧的 I/O 直接翻倍。
  /// 现在只有「距上次记录超过 [kTouchIntervalSeconds]」才写，LRU 精度损失
  /// 在分钟级完全够用（缓存容量只有 20 条）。
  Future<void> _touch(String key) async {
    final index = await _readIndex();
    final now = clock.now();
    final previous = index[key];
    if (previous != null &&
        touchIntervalSeconds > 0 &&
        now - previous < touchIntervalSeconds) {
      return;
    }
    index[key] = now;
    await _writeIndex(index);
  }

  Future<void> _evictIfNeeded() async {
    final index = await _readIndex();
    // 1.5.0：顺带清理「孤儿」——盘上有 `cache:*` 但索引里没有的条目
    // （旧版本「先写数据后写索引」失败留下的）。不清的话它们永远占空间。
    await _sweepOrphans(index);
    if (index.length <= capacity) return;
    final metas = index.entries
        .map((e) => CacheEntryMeta(key: e.key, lastAccess: e.value))
        .toList();
    final evict = selectEvictions(entries: metas, capacity: capacity);
    for (final key in evict) {
      await store.remove('$_prefix$key');
      index.remove(key);
    }
    await _writeIndex(index);
  }

  // ---------------- shadow（迁移期双跑专用）----------------

  @override
  Future<void> writeShadow(Snapshot snapshot) async {
    final json = jsonEncode(snapshot.toCacheJson());
    if (json.length > maxEntryBytes * 2) return;
    await store.setString('$_shadowPrefix${snapshot.key}', json);
    final index = await _readShadowIndex();
    index[snapshot.key] = clock.now();
    // shadow 上限 40 条（2 源 × 20），超出按 lastAccess 淘汰。
    if (index.length > kShadowCapacity) {
      final sorted = index.entries.toList()
        ..sort((a, b) => a.value.compareTo(b.value));
      final overflow = index.length - kShadowCapacity;
      for (var i = 0; i < overflow; i++) {
        await store.remove('$_shadowPrefix${sorted[i].key}');
        index.remove(sorted[i].key);
      }
    }
    await store.setString(_shadowIndexKey, jsonEncode(index));
  }

  @override
  Future<Snapshot?> readShadow(String key) async {
    final raw = await store.getString('$_shadowPrefix$key');
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      return Snapshot.fromCacheJson(decoded);
    } catch (_) {
      return null;
    }
  }

  /// 验证结束（S-05 通过）整体清除，避免残留被当成生产缓存命中。
  @override
  Future<void> clearShadow() async {
    final keys = await store.keys();
    for (final k in keys.where((k) => k.startsWith(_shadowPrefix)).toList()) {
      await store.remove(k);
    }
    await store.remove(_shadowIndexKey);
  }

  Future<Map<String, int>> _readShadowIndex() async {
    final raw = await store.getString(_shadowIndexKey);
    if (raw == null) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return decoded.map((k, v) => MapEntry(k.toString(), (v as num).toInt()));
    } catch (_) {
      return {};
    }
  }

  /// 删除盘上存在、但索引里没有指向的缓存数据，避免永久孤儿。
  Future<void> _sweepOrphans(Map<String, int> index) async {
    try {
      final all = await store.keys();
      final orphans = all
          .where((k) => k.startsWith(_prefix) && k != _indexKey)
          .map((k) => k.substring(_prefix.length))
          .where((k) => !index.containsKey(k))
          .toList();
      for (final key in orphans) {
        await store.remove('$_prefix$key');
      }
    } catch (_) {
      // 清理失败不影响正常读写。
    }
  }

  Future<Map<String, int>> _readIndex() async {
    final raw = await store.getString(_indexKey);
    if (raw == null) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return decoded.map((k, v) => MapEntry(k.toString(), (v as num).toInt()));
    } catch (_) {
      return {};
    }
  }

  Future<void> _writeIndex(Map<String, int> index) async =>
      store.setString(_indexKey, jsonEncode(index));
}
