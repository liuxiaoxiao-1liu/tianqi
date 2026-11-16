import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/models/geocandidate.dart';
import '../domain/search/l05_debounce.dart';
import 'providers.dart';

/// 搜索页状态（L-05/L-07）。
class SearchState {
  const SearchState({
    this.query = '',
    this.results = const [],
    this.isSearching = false,
    this.hint,
    this.isNegative = false,
    this.error,
  });

  final String query;
  final List<GeoCandidate> results;
  final bool isSearching;

  /// 「再输入一个字符」等提示。
  final String? hint;

  /// 两次尝试都为空的结论（负缓存）。
  final bool isNegative;

  final String? error;

  bool get isEmpty => !isSearching && results.isEmpty;

  SearchState copyWith({
    String? query,
    List<GeoCandidate>? results,
    bool? isSearching,
    String? hint,
    bool? isNegative,
    String? error,
  }) => SearchState(
    query: query ?? this.query,
    results: results ?? this.results,
    isSearching: isSearching ?? this.isSearching,
    hint: hint,
    isNegative: isNegative ?? this.isNegative,
    error: error,
  );
}

class SearchNotifier extends Notifier<SearchState> {
  Timer? _debounce;

  @override
  SearchState build() {
    ref.onDispose(() => _debounce?.cancel());
    return const SearchState();
  }

  /// 输入事件：IME composing 中不请求；未达最小长度不请求；300ms 防抖。
  void onChanged(String text, {String? composing}) {
    final decision = onSearchInput(text: text, composing: composing);
    _debounce?.cancel();

    if (!decision.issueQuery) {
      state = state.copyWith(
        query: text,
        results: const [],
        isSearching: false,
        hint: decision.hint,
        isNegative: false,
      );
      return;
    }

    state = state.copyWith(
      query: decision.query,
      hint: null,
      isNegative: false,
      isSearching: true,
    );
    _debounce = Timer(const Duration(milliseconds: kSearchDebounceMs), () {
      _run(decision.query!);
    });
  }

  Future<void> _run(String query) async {
    final results = await ref.read(repositoryProvider).search(query);
    if (state.query != query) return; // 过期查询的返回值丢弃
    state = state.copyWith(
      results: results,
      isSearching: false,
      isNegative: results.isEmpty,
    );
  }

  /// 下拉强制重试：清负缓存后再查一次（L-07 边界）。
  Future<void> retry() async {
    ref.read(repositoryProvider).searchCache.clearNegative();
    final q = state.query.trim();
    if (q.isEmpty) return;
    state = state.copyWith(isSearching: true);
    await _run(q);
  }

  void clear() {
    _debounce?.cancel();
    state = const SearchState();
  }
}
