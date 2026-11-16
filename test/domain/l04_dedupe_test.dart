// L-04 同名去重（04 §L-04）。
//
// 断言：同 name 同 admin1 留高分；不同 country 都保留；admin1 null 退化 country_code。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/models/geocandidate.dart';
import 'package:tianqi/domain/search/l04_dedupe.dart';

GeoCandidate cand({
  required int id,
  required String name,
  String? admin1,
  String? countryCode = 'CN',
}) =>
    GeoCandidate(id: id, name: name, lat: 30.0 + id, lon: 120.0, admin1: admin1, countryCode: countryCode);

void main() {
  group('L-04 去重', () {
    test('同 name + 同 admin1 两条 → 只留第一条（已按分数降序）', () {
      final out = dedupeCandidates([
        cand(id: 1, name: '杭州', admin1: '浙江'),
        cand(id: 2, name: '杭州', admin1: '浙江'),
      ]);
      expect(out, hasLength(1));
      expect(out.single.id, 1);
    });

    test('同 name + 不同 admin1 → 都保留（杭州/浙江 与 杭州/四川）', () {
      final out = dedupeCandidates([
        cand(id: 1, name: '杭州', admin1: '浙江'),
        cand(id: 2, name: '杭州', admin1: '四川'),
      ]);
      expect(out, hasLength(2));
    });

    test('同 name + admin1 null + 不同 country → 都保留（退化到 country_code）', () {
      final out = dedupeCandidates([
        cand(id: 1, name: 'Springfield', admin1: null, countryCode: 'US'),
        cand(id: 2, name: 'Springfield', admin1: null, countryCode: 'CA'),
      ]);
      expect(out, hasLength(2));
    });

    test('同 name + admin1 null + 同 country → 合并', () {
      final out = dedupeCandidates([
        cand(id: 1, name: 'X', admin1: null, countryCode: 'CN'),
        cand(id: 2, name: 'X', admin1: null, countryCode: 'CN'),
      ]);
      expect(out, hasLength(1));
    });

    test('保持输入顺序（稳定去重）', () {
      final out = dedupeCandidates([
        cand(id: 1, name: 'A', admin1: 'x'),
        cand(id: 2, name: 'B', admin1: 'y'),
        cand(id: 3, name: 'A', admin1: 'x'),
        cand(id: 4, name: 'C', admin1: 'z'),
      ]);
      expect(out.map((e) => e.id), [1, 2, 4]);
    });

    test('空输入 → 空输出', () {
      expect(dedupeCandidates(const []), isEmpty);
    });
  });

  group('L-04 归一化', () {
    test('去空白 + 全角转半角 + 小写', () {
      expect(normalizeCandidateName('  ＨＡＮＧＺＨＯＵ '), 'hangzhou');
      expect(normalizeCandidateName('杭 州'), '杭州');
      expect(normalizeCandidateName('AB\tCD'), 'abcd');
    });

    test('全角数字与标点也归一', () {
      expect(normalizeCandidateName('１２３'), '123');
    });

    test('candidateKey 使用归一化后的名字（大小写/全角不影响去重）', () {
      final a = candidateKey(cand(id: 1, name: 'ABC', admin1: 'X'));
      final b = candidateKey(cand(id: 2, name: 'ａｂｃ', admin1: 'X'));
      expect(a, b);
    });

    test('candidateKey 的 admin1 为空时退化为 country_code', () {
      final key = candidateKey(cand(id: 1, name: 'X', admin1: '', countryCode: 'CN'));
      expect(key, 'x|CN');
    });
  });
}
