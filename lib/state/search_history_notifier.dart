import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/search/history.dart';
import 'providers.dart';

/// 搜索历史状态（P2-11）：加载、写入、清空。
class SearchHistoryNotifier extends Notifier<List<SearchHistoryEntry>> {
  @override
  List<SearchHistoryEntry> build() {
    Future.microtask(_load);
    return const [];
  }

  Future<void> _load() async {
    final store = ref.read(searchHistoryStoreProvider);
    final entries = await store.read();
    if (entries.isEmpty) return;
    state = entries;
  }

  /// 用户选中一个城市后调用（记的是城市名，不是输入过程）。
  Future<void> add(String query) async {
    final next = mergeSearchHistory(
      state,
      query,
      now: ref.read(clockProvider).now(),
    );
    state = next;
    await ref.read(searchHistoryStoreProvider).write(next);
  }

  Future<void> clear() async {
    state = const [];
    await ref.read(searchHistoryStoreProvider).clear();
  }
}
