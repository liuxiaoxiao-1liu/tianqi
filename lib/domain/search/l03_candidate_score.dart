import 'dart:math' as math;

import '../geo/haversine.dart';
import '../models/geo_point.dart';
import '../models/geocandidate.dart';

/// L-03 地理编码候选打分。
///
/// 和风 返回的候选顺序不可靠（实测搜「上海市」返回的是美国伊利诺伊州的 Shanghai City），
/// 必须自己排序。
///
/// ```
/// pop    = population ?? 0
/// pNorm  = log10(1 + pop) / 8             // 8 ≈ log10(2.5亿)，归一到 [0,1]
/// cBoost = countryCode == currentCountry ? 1 : 0
/// dTerm  = myCoords == null ? 0 : 1 - min(haversine(myCoords, c), 2000) / 2000
/// lBoost = {PPLA:1.0, PPLC:1.0, PPLA2:0.7, PPLA3:0.7, PPL:0.4, AIRP:0.0, SEA:0.0}[code] ?? 0.4
/// score  = 0.50*pNorm + 0.25*cBoost + 0.15*dTerm + 0.10*lBoost
///          （无定位时把 0.15 按比例并入 pNorm，保持权重和为 1）
/// 排序：score 降序 → population 降序 → name 字典序
/// ```
class CandidateScorer {
  const CandidateScorer({this.currentCountry, this.myCoords});

  final String? currentCountry;
  final GeoPoint? myCoords;

  static const Map<String, double> _lBoost = {
    'PPLA': 1.0,
    'PPLC': 1.0,
    'PPLA2': 0.7,
    'PPLA3': 0.7,
    'PPL': 0.4,
    'AIRP': 0.0,
    'SEA': 0.0,
  };

  double scoreOf(GeoCandidate c) {
    final pop = (c.population ?? 0).toDouble();
    // 和风 GeoAPI 不返回人口，只给 rank。实测 rank 是「越小越重要」
    // （杭州 11 → 萧山 23 → 桐庐 33），所以取 1 - rank/100 作为 pNorm 的替代，
    // 否则会把下辖县排在主城区前面。
    final rank = c.rank;
    final pNorm = pop > 0
        ? _log10(1 + pop) / 8
        : (rank != null ? (1 - rank / 100).clamp(0.0, 1.0) : 0.0);
    final pClamped = pNorm.clamp(0.0, 1.0);

    final cBoost = (currentCountry != null && c.countryCode == currentCountry)
        ? 1.0
        : 0.0;

    double dTerm = 0;
    if (myCoords != null) {
      final d = haversineKm(myCoords!, GeoPoint(c.lat, c.lon));
      dTerm = 1 - (d > 2000 ? 2000 : d) / 2000;
    }
    final lBoost = _lBoost[c.featureCode] ?? 0.4;

    if (myCoords == null) {
      // 0.15 按比例并入 pNorm 之后：pNorm 权重 0.65 / cBoost 0.25 / lBoost 0.10
      return 0.65 * pClamped + 0.25 * cBoost + 0.10 * lBoost;
    }
    return 0.50 * pClamped + 0.25 * cBoost + 0.15 * dTerm + 0.10 * lBoost;
  }

  /// 排序（三级兜底保证结果稳定）。
  List<GeoCandidate> rank(List<GeoCandidate> candidates) {
    final scored = candidates.map((c) => c.withScore(scoreOf(c))).toList();
    scored.sort((a, b) {
      final byScore = (b.score ?? 0).compareTo(a.score ?? 0);
      if (byScore != 0) return byScore;
      final byPop = (b.population ?? 0).compareTo(a.population ?? 0);
      if (byPop != 0) return byPop;
      return a.name.compareTo(b.name);
    });
    return scored;
  }

  static double _log10(double x) => math.log(x) / math.ln10;
}

/// 便捷入口：只排序不构造对象。
List<GeoCandidate> rankCandidates(
  List<GeoCandidate> candidates, {
  String? currentCountry,
  GeoPoint? myCoords,
}) => CandidateScorer(
  currentCountry: currentCountry,
  myCoords: myCoords,
).rank(candidates);
