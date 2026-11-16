import 'aqi_types.dart';

/// 固定顺序（同值排序的稳定性依据）。
const List<Pollutant> kPollutantOrder = [
  Pollutant.pm25,
  Pollutant.pm10,
  Pollutant.o3,
  Pollutant.no2,
  Pollutant.so2,
  Pollutant.co,
];

/// Q-04 污染物排序与首要污染物。
///
/// 1. 过滤 iaqi == null 的项（不显示未知项）；
/// 2. 按 iaqi 降序，同值按固定顺序（保证稳定）；
/// 3. primary 若在列表中 → 标记并排到首位；
/// 4. take(4)。
List<AqiItem> sortPollutants({
  required List<AqiItem> items,
  Pollutant? primary,
  int limit = 4,
}) {
  final sorted = [...items]
    ..sort((a, b) {
      final byIaqi = b.iaqi.compareTo(a.iaqi);
      if (byIaqi != 0) return byIaqi;
      return kPollutantOrder
          .indexOf(a.pollutant)
          .compareTo(kPollutantOrder.indexOf(b.pollutant));
    });

  final limited = sorted.take(limit).toList();
  if (primary == null) return limited;

  final index = limited.indexWhere((e) => e.pollutant == primary);
  if (index < 0) return limited; // primary 不在 items（数据不同步）→ 不标记

  final marked = limited[index].copyWith(isPrimary: true);
  final rest = [...limited]..removeAt(index);
  return [marked, ...rest];
}
