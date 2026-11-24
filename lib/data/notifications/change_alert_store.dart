import 'dart:convert';

import '../cache/key_value_store.dart';

/// 突变提醒的去重记录（S-3）。
///
/// key 固定 `changeAlerts:notified`，值是一行 JSON：`{"<dedupeKey>": <epoch 秒>}`。
///
/// 为什么要存时刻而不是只存 key 列表：
/// 同一场突变在 15 分钟时间桶内会反复被判出来（每次刷新都会重跑判定），
/// 完全不记就会重复排程；但**永远**记住又会让「昨天提醒过的同一类突变」
/// 今天再也提醒不了。因此按时间过期：超过 [ttlSeconds] 的记录在每次读写时
/// 顺手清掉，既避免通知栏刷屏，也避免记录无限增长。
class ChangeAlertDedupeStore {
  ChangeAlertDedupeStore(this.store);

  final KeyValueStore store;

  static const String key = 'changeAlerts:notified';

  /// 记录保留时长：24 小时。
  ///
  /// 比任何判定窗口（最长 12h 的 AQI 窗口）都长，因此「一次数据只提醒一次」；
  /// 又足够短，第二天同类突变仍能提醒。
  static const int ttlSeconds = 24 * 3600;

  /// 读取已提醒过的记录（dedupeKey → 首次提醒时刻），顺带丢弃过期项。
  ///
  /// 读取本身**不写回**：写回交给 [prune] / [mark]，避免每次刷新都多一次写盘。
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

  /// 清空（用户关闭总开关或清空城市时调用）。
  Future<void> clear() => store.remove(key);

  /// 宽松解析：损坏的 JSON 回退成空表，绝不因为一条脏记录让提醒整体失效。
  ///
  /// 兼容旧格式（纯字符串数组）：解析成「时刻 0」的记录，等价于已过期，
  /// 下次写入时自然被清理。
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
