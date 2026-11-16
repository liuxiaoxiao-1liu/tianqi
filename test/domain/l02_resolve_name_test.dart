// L-02 坐标 → 城市决策（04 §L-02）。
//
// 断言：d = 24.9km → geocode；25.1km → nearby；无候选 → 当前位置；
// 候选被过滤空 → 当前位置；admin1 缺失时不拼「·」。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/models/geocandidate.dart';
import 'package:tianqi/domain/search/l02_resolve_name.dart';

const double kLat = 30.294;
const double kLon = 120.164;

GeoCandidate cand({
  int id = 1,
  String name = '杭州',
  required double lat,
  required double lon,
  String? admin1 = '浙江',
  String? countryCode = 'CN',
  int? population = 11936010,
  String? featureCode = 'PPLA',
}) =>
    GeoCandidate(
      id: id,
      name: name,
      lat: lat,
      lon: lon,
      admin1: admin1,
      countryCode: countryCode,
      country: '中国',
      population: population,
      featureCode: featureCode,
    );

void main() {
  group('L-02 25km 半径', () {
    test('d = 24.9km → geocode，名称「名·admin1」', () {
      // 纬度差 0.2239° ≈ 24.9km
      final r = resolveLocationName(lat: kLat, lon: kLon, candidates: [cand(lat: kLat + 0.2239, lon: kLon)]);
      expect(r.kind, LocationNameKind.geocode);
      expect(r.name, '杭州·浙江');
      expect(r.candidate, isNotNull);
    });

    test('d = 25.1km → nearby，名称「附近 · 名」', () {
      final r = resolveLocationName(lat: kLat, lon: kLon, candidates: [cand(lat: kLat + 0.2257, lon: kLon)]);
      expect(r.kind, LocationNameKind.nearby);
      expect(r.name, '附近 · 杭州');
    });

    test('正好 25km 以内都算 geocode（右闭）', () {
      final r = resolveLocationName(lat: kLat, lon: kLon, candidates: [cand(lat: kLat + 0.2230, lon: kLon)]);
      expect(r.kind, LocationNameKind.geocode);
    });
  });

  group('L-02 无候选', () {
    test('没有候选 → 「当前位置」/coords', () {
      final r = resolveLocationName(lat: kLat, lon: kLon, candidates: const []);
      expect(r.kind, LocationNameKind.coords);
      expect(r.name, '当前位置');
      expect(r.candidate, isNull);
    });

    test('候选 admin1 缺失 → 只用名字，不拼「·」', () {
      final r = resolveLocationName(
        lat: kLat,
        lon: kLon,
        candidates: [cand(lat: kLat + 0.001, lon: kLon, admin1: null)],
      );
      expect(r.name, '杭州');
      expect(r.name.contains('·'), isFalse);
    });

    test('候选 admin1 空串 → 只用名字', () {
      final r = resolveLocationName(
        lat: kLat,
        lon: kLon,
        candidates: [cand(lat: kLat + 0.001, lon: kLon, admin1: '')],
      );
      expect(r.name, '杭州');
    });
  });

  group('L-02 候选取最高分', () {
    test('多个候选时用 L-03 打分后的第一名（人口大者胜）', () {
      final r = resolveLocationName(lat: kLat, lon: kLon, candidates: [
        cand(id: 2, name: '小镇', lat: kLat + 0.001, lon: kLon, population: null, featureCode: 'PPL'),
        cand(id: 1, name: '杭州', lat: kLat + 0.001, lon: kLon),
      ]);
      expect(r.name, '杭州·浙江');
      expect(r.candidate!.id, 1);
    });

    test('跨海（最近城市 300km 外）→ nearby 兜底', () {
      final r = resolveLocationName(lat: 0, lon: 160, candidates: [cand(lat: 30.294, lon: 120.164)]);
      expect(r.kind, LocationNameKind.nearby);
      expect(r.name, startsWith('附近 · '));
    });
  });
}
