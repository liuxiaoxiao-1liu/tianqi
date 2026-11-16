/// 生活指数（P2-4）：和风 `indices` 接口的一条。
///
/// 和风 v7 `/v7/indices/1d?type=0` 一次返回当天全部类型（运动/洗车/穿衣/紫外线/
/// 感冒/晾晒/空气污染扩散/舒适度…），因此一条 = 一个类型，UI 平铺展示。
class LifeIndex {
  const LifeIndex({
    required this.type,
    required this.name,
    required this.level,
    required this.category,
    this.text = '',
    this.date = '',
  });

  /// 和风类型码（"1" 运动 / "2" 洗车 / "3" 穿衣 …），用于稳定排序。
  final String type;

  /// 类型名（和风给的中文名，如「运动」）。
  final String name;

  /// 等级 1–5（1 最差/最少，5 最好），未知为 0。
  final int level;

  /// 等级文案（如「较适宜」「强」）。
  final String category;

  /// 建议正文（可空）。
  final String text;

  /// 归属日期（`yyyy-MM-dd`，可空）。
  final String date;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'type': type,
    'name': name,
    'level': level,
    'category': category,
    if (text.isNotEmpty) 'text': text,
    if (date.isNotEmpty) 'date': date,
  };

  static LifeIndex? fromJson(Map<String, dynamic> j) {
    final type = j['type']?.toString();
    final name = j['name']?.toString();
    if (type == null || name == null) return null;
    return LifeIndex(
      type: type,
      name: name,
      level: _levelOf(j['level']),
      category: j['category']?.toString() ?? '',
      text: j['text']?.toString() ?? '',
      date: j['date']?.toString() ?? '',
    );
  }

  /// 只保留「能读出意思」的条目：没有 category 的视为无效。
  bool get isUsable => category.isNotEmpty;

  /// 数值型等级 → 语义强调（UI 只在 3 档以上用强调色）。
  bool get isStrong => level >= 4;
}

/// 和风把 level 当字符串给（`"level":"4"`），缓存里又存成 int，两种都要认。
int _levelOf(Object? value) {
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? 0;
  return 0;
}
