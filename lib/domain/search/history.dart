/// 搜索历史（P2-11）：只存「用户真正选中过的城市名」，不存输入过程。
///
/// 合规（docs/05-接口与数据契约.md）：历史只存在本机、最多 20 条、可一键清空；不做地名索引。
enum HistoryBucket { today, yesterday, earlier }

class SearchHistoryEntry {
  const SearchHistoryEntry({required this.query, required this.at});

  /// 用户选中过的城市名（不是原始输入，避免把半截拼音写进历史）。
  final String query;

  /// 选中时刻，epoch 秒。
  final int at;

  Map<String, dynamic> toJson() => <String, dynamic>{'q': query, 'at': at};

  static SearchHistoryEntry? fromJson(Map<String, dynamic> j) {
    final q = j['q']?.toString();
    if (q == null || q.isEmpty) return null;
    return SearchHistoryEntry(query: q, at: (j['at'] as num?)?.toInt() ?? 0);
  }
}

class SearchHistoryGroup {
  const SearchHistoryGroup({required this.bucket, required this.entries});

  final HistoryBucket bucket;
  final List<SearchHistoryEntry> entries;
}

/// 历史上限：够用即可，也避免把本机存储当数据库用。
const int kSearchHistoryCapacity = 20;

/// 写入一条历史：同名（忽略大小写）去重并提到最前，超过上限截断。
List<SearchHistoryEntry> mergeSearchHistory(
  List<SearchHistoryEntry> current,
  String query, {
  required int now,
  int capacity = kSearchHistoryCapacity,
}) {
  final normalized = query.trim();
  if (normalized.isEmpty) return List<SearchHistoryEntry>.of(current);
  final rest = current
      .where((e) => e.query.toLowerCase() != normalized.toLowerCase())
      .toList();
  final next = <SearchHistoryEntry>[
    SearchHistoryEntry(query: normalized, at: now),
    ...rest,
  ];
  return next.length > capacity ? next.sublist(0, capacity) : next;
}

/// 按「今天 / 昨天 / 更早」分组（按本机本地日界线，跨时区以设备为准）。
List<SearchHistoryGroup> groupSearchHistory(
  List<SearchHistoryEntry> entries, {
  required int now,
}) {
  if (entries.isEmpty) return const [];

  DateTime dayOf(int epochSeconds) {
    final d = DateTime.fromMillisecondsSinceEpoch(epochSeconds * 1000);
    return DateTime(d.year, d.month, d.day);
  }

  final today = dayOf(now);
  final yesterday = today.subtract(const Duration(days: 1));

  final buckets = <HistoryBucket, List<SearchHistoryEntry>>{
    HistoryBucket.today: <SearchHistoryEntry>[],
    HistoryBucket.yesterday: <SearchHistoryEntry>[],
    HistoryBucket.earlier: <SearchHistoryEntry>[],
  };

  for (final entry in entries) {
    final day = dayOf(entry.at);
    final bucket = day == today
        ? HistoryBucket.today
        : (day == yesterday ? HistoryBucket.yesterday : HistoryBucket.earlier);
    buckets[bucket]!.add(entry);
  }

  return <SearchHistoryGroup>[
    for (final bucket in HistoryBucket.values)
      if (buckets[bucket]!.isNotEmpty)
        SearchHistoryGroup(bucket: bucket, entries: buckets[bucket]!),
  ];
}
