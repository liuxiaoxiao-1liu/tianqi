import '../geo/haversine.dart';
import '../models/geocandidate.dart';
import 'l03_candidate_score.dart';

/// L-02 坐标 → 城市决策。
///
/// 预报只需要坐标，城市名只用于展示；两者解耦才能让首屏更快（名称允许后到：
/// 先渲染「当前位置」，geocode 返回后替换）。
enum LocationNameKind { geocode, nearby, coords }

class ResolvedLocationName {
  const ResolvedLocationName({
    required this.name,
    required this.kind,
    this.candidate,
  });

  final String name;
  final LocationNameKind kind;
  final GeoCandidate? candidate;
}

/// 半径 R = 25km。
const double kNearbyRadiusKm = 25;

ResolvedLocationName resolveLocationName({
  required double lat,
  required double lon,
  required List<GeoCandidate> candidates,
}) {
  if (candidates.isEmpty) {
    return const ResolvedLocationName(
      name: '当前位置',
      kind: LocationNameKind.coords,
    );
  }
  final ranked = CandidateScorer().rank(candidates);
  final best = ranked.first;
  final d = haversineLatLon(lat, lon, best.lat, best.lon);
  if (d <= kNearbyRadiusKm) {
    final admin = best.admin1;
    return ResolvedLocationName(
      name: admin == null || admin.isEmpty ? best.name : '${best.name}·$admin',
      kind: LocationNameKind.geocode,
      candidate: best,
    );
  }
  return ResolvedLocationName(
    name: '附近 · ${best.name}',
    kind: LocationNameKind.nearby,
    candidate: best,
  );
}
