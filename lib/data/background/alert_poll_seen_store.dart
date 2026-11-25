import 'dart:convert';

import '../../domain/notifications/alert_poll.dart';
import '../cache/key_value_store.dart';

/// S-6 后台轮询的 seenIds 账本持久化。
///
/// key 固定 `changeAlerts:seenAlertIds`，值是一行 JSON：
/// `{"<alertId>": <首次见到该预警的 epoch 秒>}`。
///
/// 为什么必须落盘：后台 isolate 每次被系统唤醒都是**全新进程**，
/// 没有任何内存能跨唤醒保留。没有这份记录，每小时都会把同一条预警
/// 当成「新发布」重弹一遍，比不提醒还烦人。
///
/// 与 `ChangeAlertDedupeStore` 的区别：那边是**前台**判定的去重（24h、带 dedupeKey），
/// 这边是**后台**轮询的 seenIds（7 天、按 alert id）。两者互不干扰：
/// 前台已经提醒过的预警，后台靠 alert id 也会跳过；反之亦然。
class AlertPollSeenStore {
  AlertPollSeenStore(this.store);

  final KeyValueStore store;

  static const String key = kAlertPollSeenStoreKey;

  /// 读取 seenIds（顺带丢弃过期项，避免把 7 天前的记录一直读进来）。
  Future<Map<String, int>> read({required int now}) async {
    final String? raw = await store.getString(key);
    if (raw == null || raw.isEmpty) return <String, int>{};
    return pruneSeenAlerts(_decode(raw), now: now);
  }

  /// 落盘（先丢掉过期项，再在为空时删除 key，不留一堆 `{}`）。
  ///
  /// 写失败不抛：后台任务里任何异常都不能冒泡到 WorkManager。
  Future<void> write(Map<String, int> seen, {required int now}) async {
    final Map<String, int> alive = pruneSeenAlerts(seen, now: now);
    if (alive.isEmpty) {
      await store.remove(key);
      return;
    }
    await store.setString(key, jsonEncode(alive));
  }

  Future<void> clear() => store.remove(key);

  /// 解析一行 JSON；任何脏数据都退回空表（相当于「忘了以前提醒过什么」，
  /// 最坏结果是重弹一次，比后台崩掉强）。
  static Map<String, int> _decode(String raw) {
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) return <String, int>{};
      final Map<String, int> out = <String, int>{};
      for (final MapEntry<Object?, Object?> e in decoded.entries) {
        final String id = e.key.toString().trim();
        if (id.isEmpty) continue;
        final Object? at = e.value;
        if (at is num) {
          out[id] = at.toInt();
        } else if (at is String) {
          final int? parsed = int.tryParse(at);
          if (parsed != null) out[id] = parsed;
        }
      }
      return out;
    } catch (_) {
      return <String, int>{};
    }
  }
}
