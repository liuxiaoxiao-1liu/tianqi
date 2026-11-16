// L-03 地理编码候选打分（04 §L-03）。
//
// 断言：「杭州」(CN,浙江,11.9M) 在「杭州」(CN,四川,null) 前；「Shanghai」CN 在 US 前；
// 无定位时权重和仍为 1（用分数表达式断言）。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/models/geo_point.dart';
import 'package:tianqi/domain/models/geocandidate.dart';
import 'package:tianqi/domain/search/l03_candidate_score.dart';

GeoCandidate cand({
  required int id,
  required String name,
  String? countryCode,
  String? admin1,
  int? population,
  String? featureCode,
  double lat = 30.294,
  double lon = 120.164,
}) =>
    GeoCandidate(
      id: id,
      name: name,
      lat: lat,
      lon: lon,
      countryCode: countryCode,
      admin1: admin1,
      population: population,
      featureCode: featureCode,
    );

void main() {
  group('L-03 国内优先（cBoost 0.25）', () {
    test('「杭州」浙江（pop 11.9M）排在「杭州」四川（pop null）之前', () {
      final ranked = rankCandidates(
        [
          cand(id: 2, name: '杭州', countryCode: 'CN', admin1: '四川', population: null, featureCode: 'PPL'),
          cand(id: 1, name: '杭州', countryCode: 'CN', admin1: '浙江', population: 11936010, featureCode: 'PPLA'),
        ],
        currentCountry: 'CN',
      );
      expect(ranked.first.id, 1);
      expect(ranked.first.admin1, '浙江');
    });

    test('「Shanghai」(CN) 排在「Shanghai」(US) 之前', () {
      final ranked = rankCandidates(
        [
          cand(id: 2, name: 'Shanghai', countryCode: 'US', admin1: 'Illinois', population: 50000, featureCode: 'PPL'),
          cand(id: 1, name: 'Shanghai', countryCode: 'CN', admin1: '上海', population: 22000000, featureCode: 'PPLC'),
        ],
        currentCountry: 'CN',
      );
      expect(ranked.first.countryCode, 'CN');
    });

    test('currentCountry 为 null 时不加 country 分', () {
      final scorer = CandidateScorer(currentCountry: null);
      final sameAsNull = scorer.scoreOf(cand(id: 1, name: 'X', population: 1000));
      final scorerCn = CandidateScorer(currentCountry: 'CN');
      final cn = scorerCn.scoreOf(cand(id: 1, name: 'X', countryCode: 'CN', population: 1000));
      expect(cn - sameAsNull, closeTo(0.25, 1e-9));
    });
  });

  group('L-03 权重和为 1', () {
    test('无定位：0.65*pNorm + 0.25*cBoost + 0.10*lBoost = 1（三项都满）', () {
      final c = cand(
        id: 1,
        name: 'X',
        countryCode: 'CN',
        population: 99999999, // pNorm = log10(1e8)/8 = 1
        featureCode: 'PPLC', // lBoost = 1
      );
      final score = CandidateScorer(currentCountry: 'CN').scoreOf(c);
      expect(score, closeTo(1.0, 1e-9));
      // 表达式断言：权重和
      expect(score, closeTo(0.65 * 1 + 0.25 * 1 + 0.10 * 1, 1e-12));
    });

    test('有定位：0.50*pNorm + 0.25*cBoost + 0.15*dTerm + 0.10*lBoost = 1（同坐标、满项）', () {
      final c = cand(
        id: 1,
        name: 'X',
        countryCode: 'CN',
        population: 99999999,
        featureCode: 'PPLC',
        lat: 30.294,
        lon: 120.164,
      );
      final score = CandidateScorer(
        currentCountry: 'CN',
        myCoords: const GeoPoint(30.294, 120.164),
      ).scoreOf(c);
      expect(score, closeTo(1.0, 1e-9));
      expect(score, closeTo(0.50 * 1 + 0.25 * 1 + 0.15 * 1 + 0.10 * 1, 1e-12));
    });

    test('dTerm 随距离线性衰减（2000km 以外为 0）', () {
      final scorer = CandidateScorer(myCoords: const GeoPoint(0, 0));
      final near = scorer.scoreOf(cand(id: 1, name: 'X', lat: 0, lon: 0, population: null, featureCode: 'PPL'));
      final far = scorer.scoreOf(cand(id: 2, name: 'X', lat: 0, lon: 90, population: null, featureCode: 'PPL'));
      expect(near, greaterThan(far));
    });

    test('pNorm 有上界（人口 2.5 亿以上按 1 计）', () {
      final a = CandidateScorer().scoreOf(cand(id: 1, name: 'X', population: 250000000));
      final b = CandidateScorer().scoreOf(cand(id: 2, name: 'X', population: 999999999));
      expect(a, closeTo(b, 1e-9));
    });
  });

  group('L-03 featureCode 静态分', () {
    test('PPLA / PPLC = 1.0 > PPLA2 = 0.7 > PPL = 0.4 > AIRP/SEA = 0', () {
      double base(String code) => CandidateScorer().scoreOf(
            cand(id: 1, name: 'X', population: null, featureCode: code),
          );
      expect(base('PPLA'), closeTo(0.10, 1e-9));
      expect(base('PPLA2'), closeTo(0.07, 1e-9));
      expect(base('PPL'), closeTo(0.04, 1e-9));
      expect(base('AIRP'), closeTo(0, 1e-9));
      expect(base('SEA'), closeTo(0, 1e-9));
    });

    test('未知 featureCode → 0.4 兜底；featureCode 缺失也走兜底', () {
      expect(CandidateScorer().scoreOf(cand(id: 1, name: 'X', featureCode: 'ZZZ')),
          closeTo(0.04, 1e-9));
      expect(CandidateScorer().scoreOf(cand(id: 1, name: 'X')), closeTo(0.04, 1e-9));
    });
  });

  group('L-03 三级排序兜底', () {
    test('同分时人口多者在前，再同则 name 字典序', () {
      final ranked = rankCandidates([
        cand(id: 3, name: 'B', population: 100, featureCode: 'PPL'),
        cand(id: 2, name: 'A', population: 100, featureCode: 'PPL'),
        cand(id: 1, name: 'C', population: 200, featureCode: 'PPL'),
      ]);
      expect(ranked.map((e) => e.id), [1, 2, 3]);
    });

    test('排序结果填充 score 字段', () {
      final ranked = rankCandidates([cand(id: 1, name: 'X', population: 1000)]);
      expect(ranked.single.score, isNotNull);
      expect(ranked.single.score, greaterThan(0));
    });
  });
}
