// L-08 城市列表维护与同城判定（04 §L-08）。
//
// 断言：49.9/50.1km；定位漂移 200m 不重复；重排后 order 连续；当前位置不可删。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/geo/haversine.dart';
import 'package:tianqi/domain/models/location.dart';
import 'package:tianqi/domain/search/l08_city_list.dart';

Location loc(
  String id, {
  double lat = 30.294,
  double lon = 120.164,
  bool current = false,
  String name = '城市',
  String tz = 'Asia/Shanghai',
}) =>
    Location(id: id, name: name, lat: lat, lon: lon, tz: tz, isCurrentLocation: current);

/// 纬度差 dLat 对应的城市（经度相同）。
Location northLat(Location base, double dLat, String id) =>
    base.copyWith(id: id, lat: base.lat + dLat, lon: base.lon);

void main() {
  group('L-08 同城判定 50km', () {
    test('d = 49.9km → 同城；d = 50.1km → 不同城', () {
      final base = loc('a');
      final near = northLat(base, 0.4485, 'b'); // ≈49.87km
      final far = northLat(base, 0.4525, 'c'); // ≈50.32km
      expect(haversineLatLon(near.lat, near.lon, base.lat, base.lon), lessThan(50));
      expect(isSameCity(base, near), isTrue);
      expect(haversineLatLon(far.lat, far.lon, base.lat, base.lon), greaterThan(50));
      expect(isSameCity(base, far), isFalse);
    });

    test('50km 边界右闭：49.993km 同城 / 50.004km 不同城', () {
      final base = loc('a');
      final just = northLat(base, 0.4496, 'b'); // ≈49.993km
      final over = northLat(base, 0.4497, 'c'); // ≈50.004km
      expect(isSameCity(base, just), isTrue);
      expect(isSameCity(base, over), isFalse);
    });

    test('同名不同城不合并（杭州/浙江 vs 杭州/四川）', () {
      final hangzhou = loc('a', name: '杭州', lat: 30.294, lon: 120.164);
      final sichuan = loc('b', name: '杭州', lat: 30.065, lon: 102.195);
      expect(isSameCity(hangzhou, sichuan), isFalse);
    });

    test('同城半径常量 50km', () {
      expect(kSameCityRadiusKm, 50);
    });
  });

  group('L-08 添加', () {
    test('定位漂移 200m 不重复添加', () {
      final base = loc('a');
      final drifted = northLat(base, 200 / 111190, 'b'); // ≈200m（0.0018°）
      final r = addCity([base], drifted);
      expect(r.added, isFalse);
      expect(r.message, '已在列表中');
      expect(r.cities, hasLength(1));
    });

    test('新城市追加到末尾', () {
      final r = addCity([loc('a')], loc('b', lat: 39.9, lon: 116.4));
      expect(r.added, isTrue);
      expect(r.cities.map((e) => e.id), ['a', 'b']);
      expect(r.message, isNull);
    });

    test('「当前位置」置顶且唯一', () {
      final r = addCity([loc('a'), loc('b', lat: 39.9, lon: 116.4)], loc('cur', lat: 31.0, lon: 121.0, current: true));
      expect(r.added, isTrue);
      expect(r.cities.first.id, 'cur');
      expect(r.cities.where((c) => c.isCurrentLocation), hasLength(1));
    });

    test('超过 20 个城市 → 拒绝并提示', () {
      final cities = List<Location>.generate(20, (i) => loc('c$i', lat: 10.0 + i, lon: 100.0));
      final r = addCity(cities, loc('new', lat: 60, lon: 100));
      expect(r.added, isFalse);
      expect(r.message, contains('20'));
    });

    test('常量 kMaxCities = 20', () {
      expect(kMaxCities, 20);
    });
  });

  group('L-08 删除', () {
    test('当前位置不可删除', () {
      final cities = [loc('cur', current: true), loc('a')];
      final r = removeCity(cities, 'cur');
      expect(r.removed, isFalse);
      expect(r.message, '当前位置不可删除');
      expect(r.cities, hasLength(2));
    });

    test('普通城市可删除', () {
      final r = removeCity([loc('a'), loc('b')], 'a');
      expect(r.removed, isTrue);
      expect(r.cities.map((e) => e.id), ['b']);
    });

    test('不存在的 id → 不删除', () {
      final r = removeCity([loc('a')], 'zzz');
      expect(r.removed, isFalse);
      expect(r.message, '城市不存在');
    });
  });

  group('L-08 拖拽排序', () {
    test('把第 0 个移到末尾', () {
      final out = reorderCities([loc('a'), loc('b'), loc('c')], 0, 2);
      expect(out.map((e) => e.id), ['b', 'c', 'a']);
    });

    test('「当前位置」固定置顶，不参与拖拽', () {
      final out = reorderCities([loc('cur', current: true), loc('a'), loc('b')], 1, 0);
      expect(out.first.id, 'cur');
      expect(out.skip(1).map((e) => e.id), ['b', 'a']);
    });

    test('越界索引 → 原样返回', () {
      final cities = [loc('a'), loc('b')];
      expect(reorderCities(cities, -1, 0).map((e) => e.id), ['a', 'b']);
      expect(reorderCities(cities, 0, 5).map((e) => e.id), ['a', 'b']);
    });

    test('重排后 order 连续（normalizeOrders / repairedOrders）', () {
      expect(normalizeOrders(4), [0, 1, 2, 3]);
      final cities = [loc('cur', current: true), loc('a'), loc('b')];
      expect(repairedOrders(cities), [-1, 1, 2]);
    });
  });
}
