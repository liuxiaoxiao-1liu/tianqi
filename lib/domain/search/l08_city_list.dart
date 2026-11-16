import '../geo/haversine.dart';
import '../models/location.dart';

/// L-08 城市列表维护与同城判定。
///
/// 同城判定：haversine(a,b) <= 50km。同名不同城不合并（杭州与四川的杭州是两个地方）。
const double kSameCityRadiusKm = 50;

/// 城市列表最大容量（C-06 容量，D4）。
const int kMaxCities = 20;

class CityListResult {
  const CityListResult({
    required this.cities,
    required this.added,
    this.message,
  });

  final List<Location> cities;
  final bool added;

  /// 「已在列表中」等提示。
  final String? message;
}

bool isSameCity(Location a, Location b) =>
    haversineLatLon(a.lat, a.lon, b.lat, b.lon) <= kSameCityRadiusKm;

/// 添加城市：同城不新增；「当前位置」固定置顶；其余追加到末尾。
CityListResult addCity(List<Location> cities, Location candidate) {
  for (final c in cities) {
    if (isSameCity(c, candidate)) {
      return CityListResult(cities: cities, added: false, message: '已在列表中');
    }
  }
  if (cities.length >= kMaxCities) {
    return CityListResult(
      cities: cities,
      added: false,
      message: '最多添加 $kMaxCities 个城市',
    );
  }
  if (candidate.isCurrentLocation) {
    // 「当前位置」置顶且唯一
    final withoutCurrent = cities.where((c) => !c.isCurrentLocation).toList();
    return CityListResult(cities: [candidate, ...withoutCurrent], added: true);
  }
  return CityListResult(cities: [...cities, candidate], added: true);
}

/// 删除：当前定位条目不可删除（按钮在 UI 层隐藏/禁用，这里二次防御）。
class CityRemoveResult {
  const CityRemoveResult({
    required this.cities,
    required this.removed,
    this.message,
  });

  final List<Location> cities;
  final bool removed;
  final String? message;
}

CityRemoveResult removeCity(List<Location> cities, String id) {
  final target = cities.where((c) => c.id == id).toList();
  if (target.isEmpty) {
    return CityRemoveResult(cities: cities, removed: false, message: '城市不存在');
  }
  if (target.first.isCurrentLocation) {
    return CityRemoveResult(
      cities: cities,
      removed: false,
      message: '当前位置不可删除',
    );
  }
  return CityRemoveResult(
    cities: cities.where((c) => c.id != id).toList(),
    removed: true,
  );
}

/// 拖拽排序：把 from 移到 to；「当前位置」固定置顶不参与拖拽。
List<Location> reorderCities(List<Location> cities, int from, int to) {
  final current = cities.where((c) => c.isCurrentLocation).toList();
  final movable = cities.where((c) => !c.isCurrentLocation).toList();
  if (from < 0 || from >= movable.length || to < 0 || to >= movable.length) {
    return cities;
  }
  final item = movable.removeAt(from);
  movable.insert(to, item);
  return [...current, ...movable];
}

/// 持久化顺序：order 冲突 → 重排为 0..n-1（「当前位置」恒为 -1）。
List<int> normalizeOrders(int count) => List<int>.generate(count, (i) => i);

/// 读取顺序字段校验：保证连续且从 0 开始。
List<int> repairedOrders(List<Location> cities) {
  final n = cities.length;
  return List<int>.generate(n, (i) => cities[i].isCurrentLocation ? -1 : i);
}
