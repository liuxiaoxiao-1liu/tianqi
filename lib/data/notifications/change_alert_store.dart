import 'dart:convert';

import '../cache/key_value_store.dart';
import '../../domain/notifications/change_alert_schedule.dart';

/// 突变闹钟**账本**的持久化（S-3）。
///
/// key 固定 `changeAlerts:book`，值是一行 JSON：
/// `{"<eventKey>": {"id": 2007, "at": 1795539600}}`。
///
/// 为什么必须落盘：进程被系统杀掉后重启，App 需要知道系统里**已经**排了哪些
/// 突变闹钟，才能只撤「这次不再需要」的那些。没有账本就只能「全取消再全排」，
/// 而那样每次刷新都有空窗期。
class ChangeAlertBookStore {
  ChangeAlertBookStore(this.store);

  final KeyValueStore store;

  static const String key = 'changeAlerts:book';

  /// 账本条目的保留时长：过去 24 小时的条目下次读写时清掉。
  ///
  /// 事件本身就是「未来才发生」的，排完即用；超过一天的旧条目只可能是
  /// 系统没送来/被用户清掉的历史残留，留着没有意义还会无限增长。
  static const int staleSeconds = 24 * 3600;

  Future<ChangeAlertBook> read({required int now}) async {
    final String? raw = await store.getString(key);
    if (raw == null || raw.isEmpty) return const ChangeAlertBook();
    final ChangeAlertBook book = _decode(raw);
    final Map<String, ChangeAlertBookEntry> alive =
        <String, ChangeAlertBookEntry>{
          for (final MapEntry<String, ChangeAlertBookEntry> e
              in book.entries.entries)
            if (now - e.value.atEpoch < staleSeconds) e.key: e.value,
        };
    return ChangeAlertBook(alive);
  }

  Future<void> write(ChangeAlertBook book) async {
    if (book.isEmpty) {
      await store.remove(key);
      return;
    }
    await store.setString(key, jsonEncode(book.toJson()));
  }

  Future<void> clear() => store.remove(key);

  static ChangeAlertBook _decode(String raw) {
    try {
      return ChangeAlertBook.fromJson(jsonDecode(raw));
    } catch (_) {
      // 一条脏记录不能让它之后所有通知都排不上：当成空账本重来。
      return const ChangeAlertBook();
    }
  }
}

/// 突变提醒的去重记录（S-3）。
///
/// key 固定 `changeAlerts:notified`，值是一行 JSON：`{"<dedupeKey>": <epoch 秒>}`。
///
/// **只用于官方预警**：同一条预警（`alert:<id>`）永远只提醒一次。
/// 预报型突变不再走这里——它们的身份是事件键（kind + cityId），
/// 由账本负责「同一场雨只占一个闹钟」，用时间桶去重反而会双响。
class ChangeAlertDedupeStore {
  ChangeAlertDedupeStore(this.store);

  final KeyValueStore store;

  static const String key = 'changeAlerts:notified';

  /// 记录保留时长：24 小时。
  static const int ttlSeconds = 24 * 3600;

  /// 读取已提醒过的记录（dedupeKey → 首次提醒时刻），顺带丢弃过期项。
  Future<Map<String, int>> read({required int now}) async {
    final String? raw = await store.getString(key);
    if (raw == null || raw.isEmpty) return <String, int>{};
    final Map<String, int> decoded = _decode(raw);
    final Map<String, int> alive = <String, int>{};
    for (final MapEntry<String, int> e in decoded.entries) {
      if (now - e.value < ttlSeconds) alive[e.key] = e.value;
    }
    return alive;
  }

  /// 把过期的记录从存储里真正删掉（防止无限增长）。
  Future<void> prune({required int now}) async {
    final String? raw = await store.getString(key);
    if (raw == null || raw.isEmpty) return;
    final Map<String, int> decoded = _decode(raw);
    final Map<String, int> alive = <String, int>{
      for (final MapEntry<String, int> e in decoded.entries)
        if (now - e.value < ttlSeconds) e.key: e.value,
    };
    if (alive.length == decoded.length) return;
    if (alive.isEmpty) {
      await store.remove(key);
      return;
    }
    await store.setString(key, jsonEncode(alive));
  }

  /// 记录一批 dedupeKey（已存在的不覆盖首次时刻）。
  Future<void> mark(Iterable<String> dedupeKeys, {required int now}) async {
    final List<String> keys = dedupeKeys.toList();
    if (keys.isEmpty) return;
    final String? raw = await store.getString(key);
    final Map<String, int> decoded = raw == null || raw.isEmpty
        ? <String, int>{}
        : _decode(raw);
    var changed = false;
    for (final String k in keys) {
      if (decoded.containsKey(k)) continue;
      decoded[k] = now;
      changed = true;
    }
    if (!changed) return;
    await store.setString(key, jsonEncode(decoded));
  }

  Future<void> clear() => store.remove(key);

  static Map<String, int> _decode(String raw) {
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final Map<String, int> out = <String, int>{};
        for (final MapEntry<String, dynamic> e in decoded.entries) {
          final int? at = (e.value as num?)?.toInt();
          if (at != null) out[e.key] = at;
        }
        return out;
      }
      if (decoded is List<dynamic>) {
        return <String, int>{
          for (final Object? e in decoded)
            if (e is String) e: 0,
        };
      }
      return <String, int>{};
    } catch (_) {
      return <String, int>{};
    }
  }
}
