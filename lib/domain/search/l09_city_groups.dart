// L-09 城市分组
//
// 用户把城市按用途分组（家 / 公司 / 常出差），城市页用胶囊筛选。
// 三条规则都在这里做纯计算，UI 与存储只负责传递：
//   1. 组名规范化：去首尾空白、折叠连续空白、超过上限截断；空串视为「未分组」；
//   2. 组名去重：按首次出现顺序，避免筛选胶囊出现两个「家」；
//   3. 子集排序：只在当前筛选出的城市里拖动，其它分组的位置不能被挤动。

/// 组名最大长度（字符数，不是字节）。
const int kMaxGroupNameLength = 8;

/// 组名规范化。`null` / 空串 / 全空白 → `null`（未分组）。
String? normalizeGroupName(String? raw) {
  if (raw == null) return null;
  // 全角空格也当空白，否则「家　」会变成两个不同的组。
  final collapsed = raw.replaceAll(RegExp(r'[\s\u3000]+'), ' ').trim();
  if (collapsed.isEmpty) return null;
  final runes = collapsed.runes.toList();
  if (runes.length <= kMaxGroupNameLength) return collapsed;
  return String.fromCharCodes(runes.take(kMaxGroupNameLength));
}

/// 从条目的分组字段收集组名：去重、保持首次出现顺序、跳过未分组。
List<String> groupNames(Iterable<String?> groups) {
  final seen = <String>{};
  final out = <String>[];
  for (final raw in groups) {
    final name = normalizeGroupName(raw);
    if (name == null || !seen.add(name)) continue;
    out.add(name);
  }
  return out;
}

/// 子集重排：`orderedIds` 是当前筛选视图的新顺序。
///
/// 实现方式是「占位回填」——被排序的条目只在自己原来占的那几个槽位之间移动，
/// 其它分组的条目留在原位。这样在「家」分组里拖动不会把「未分组」的城市顶下去。
List<T> applyOrderToSubset<T>(
  List<T> all,
  List<String> orderedIds,
  String Function(T item) idOf,
) {
  if (orderedIds.isEmpty) return all;

  final byId = <String, T>{for (final item in all) idOf(item): item};
  final incoming = <T>[];
  for (final id in orderedIds) {
    final item = byId[id];
    if (item != null) incoming.add(item);
  }
  if (incoming.isEmpty) return all;

  final moving = orderedIds.toSet();
  final out = <T>[];
  var next = 0;
  for (final item in all) {
    if (moving.contains(idOf(item)) && next < incoming.length) {
      out.add(incoming[next++]);
    } else {
      out.add(item);
    }
  }
  return out;
}
