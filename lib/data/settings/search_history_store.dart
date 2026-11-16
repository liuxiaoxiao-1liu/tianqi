import 'dart:convert';

import '../../domain/search/history.dart';
import '../cache/key_value_store.dart';

/// 搜索历史的本地持久化（P2-11）。只在本机、最多 20 条。
class SearchHistoryStore {
  SearchHistoryStore(this.store);

  final KeyValueStore store;

  static const String _key = 'search:history';

  Future<List<SearchHistoryEntry>> read() async {
    final raw = await store.getString(_key);
    if (raw == null) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(SearchHistoryEntry.fromJson)
          .whereType<SearchHistoryEntry>()
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> write(List<SearchHistoryEntry> entries) => store.setString(
    _key,
    jsonEncode(entries.map((e) => e.toJson()).toList()),
  );

  Future<void> clear() => store.remove(_key);
}
