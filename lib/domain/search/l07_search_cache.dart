import '../models/geocandidate.dart';
import 'l06_normalize.dart';

/// L-07 搜索缓存与负缓存。
///
/// 正缓存：key = normalize(query)，TTL 24h，LRU 50 条，**只缓存非空结果**；
/// 负缓存：key 同上，TTL 10min，只缓存「两次尝试都空」的结论。
///
/// 合规约束（docs/05-接口与数据契约.md）：只能缓存用户实际搜过的少量查询（≤50 条，本地设备内），
/// 禁止做「全国城市库预下载」或建立本地地名索引。
const int kSearchCacheCapacity = 50;
const int kSearchPositiveTtlSeconds = 24 * 60 * 60;
const int kSearchNegativeTtlSeconds = 10 * 60;

class SearchCacheEntry {
  const SearchCacheEntry({
    required this.query,
    required this.results,
    required this.storedAt,
    required this.negative,
    required this.lastAccess,
  });

  final String query;
  final List<GeoCandidate> results;
  final int storedAt;
  final bool negative;
  final int lastAccess;

  SearchCacheEntry touch(int now) => SearchCacheEntry(
    query: query,
    results: results,
    storedAt: storedAt,
    negative: negative,
    lastAccess: now,
  );
}

class SearchCacheHit {
  const SearchCacheHit({required this.entry, required this.isNegativeHit});

  final SearchCacheEntry entry;

  /// 命中负缓存 → 直接显示空态，不发请求。
  final bool isNegativeHit;
}

/// 内存中的搜索缓存策略（持久化在 data 层）。
class SearchCachePolicy {
  SearchCachePolicy();

  final Map<String, SearchCacheEntry> _entries = {};

  Map<String, SearchCacheEntry> get entries => Map.unmodifiable(_entries);

  /// 查：过期条目顺手清掉。
  SearchCacheHit? lookup(String rawQuery, {required int now}) {
    final key = normalizeQuery(rawQuery);
    final entry = _entries[key];
    if (entry == null) return null;
    final ttl = entry.negative
        ? kSearchNegativeTtlSeconds
        : kSearchPositiveTtlSeconds;
    if (now - entry.storedAt > ttl) {
      _entries.remove(key);
      return null;
    }
    final touched = entry.touch(now);
    _entries[key] = touched;
    return SearchCacheHit(entry: touched, isNegativeHit: touched.negative);
  }

  /// 存：只缓存非空结果（正）或明确的空结论（负）。
  void store(String rawQuery, List<GeoCandidate> results, {required int now}) {
    final key = normalizeQuery(rawQuery);
    if (key.isEmpty) return;
    final negative = results.isEmpty;
    _entries[key] = SearchCacheEntry(
      query: key,
      results: List.unmodifiable(results),
      storedAt: now,
      negative: negative,
      lastAccess: now,
    );
    _evictIfNeeded(now);
  }

  /// 用户手动下拉刷新搜索页 → 清负缓存重试一次。
  void clearNegative() => _entries.removeWhere((_, e) => e.negative);

  void clearAll() => _entries.clear();

  void _evictIfNeeded(int now) {
    if (_entries.length <= kSearchCacheCapacity) return;
    final sorted = _entries.entries.toList()
      ..sort((a, b) {
        final byAccess = a.value.lastAccess.compareTo(b.value.lastAccess);
        if (byAccess != 0) return byAccess;
        return a.key.compareTo(b.key);
      });
    final overflow = _entries.length - kSearchCacheCapacity;
    for (var i = 0; i < overflow; i++) {
      _entries.remove(sorted[i].key);
    }
  }
}
