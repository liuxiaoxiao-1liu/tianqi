import '../models/geo_point.dart';
import '../models/geocandidate.dart';
import 'l03_candidate_score.dart';

/// L-06 查询归一化与重试。
///
/// 中文地名带行政后缀很常见（「杭州市」「浙江省杭州市」），直接搜会拿到垃圾结果。
/// 实测「上海市」→ 3 条结果全是美国/河南的无关地名；剥离成「上海」后能命中正确城市。
/// **这是必须做的重试，不是可选优化。**

/// 首条 score 低于此值视为「结果太差」。
const double kScoreMin = 0.15;

/// 后缀表（只剥离一层，避免把「市」从地名中间剥掉）。
const List<String> kAdminSuffixes = [
  '自治州',
  '自治县',
  '特别行政区',
  '地区',
  '市',
  '省',
  '区',
  '县',
  '州',
];

/// NFKC 近似：全角→半角、trim、合并空白。
String normalizeQuery(String q) {
  final buffer = StringBuffer();
  for (final rune in q.runes) {
    var r = rune;
    if (r >= 0xFF01 && r <= 0xFF5E) {
      r = r - 0xFEE0;
    } else if (r == 0x3000) {
      r = 0x20;
    }
    buffer.writeCharCode(r);
  }
  final trimmed = buffer.toString().trim();
  return trimmed.replaceAll(RegExp(r'\s+'), ' ');
}

/// 剥离一层行政后缀；不足 2 字不剥。
String stripSuffix(String q) {
  for (final suffix in kAdminSuffixes) {
    if (q.endsWith(suffix) && q.length - suffix.length >= 2) {
      return q.substring(0, q.length - suffix.length);
    }
  }
  return q;
}

/// 搜索尝试序列：正常一次；必要时剥离后缀重试一次。
List<String> searchAttempts(String rawQuery) {
  final normalized = normalizeQuery(rawQuery);
  if (normalized.isEmpty) return const [];
  final stripped = stripSuffix(normalized);
  if (stripped == normalized || stripped.length < 2) return [normalized];
  return [normalized, stripped];
}

/// 首条 score 是否过低 / 结果为空（决定是否重试）。
bool needsRetry(List<GeoCandidate> ranked) {
  if (ranked.isEmpty) return true;
  final top = ranked.first.score;
  return top != null && top < kScoreMin;
}

/// 完整流程的纯决策：给定「查询→已打分结果」的取数函数，返回最终结果与使用过的查询。
class SearchResolution {
  const SearchResolution({
    required this.results,
    required this.attempts,
    required this.usedQuery,
    required this.isNegative,
  });

  final List<GeoCandidate> results;
  final List<String> attempts;
  final String usedQuery;

  /// 两次尝试都空 → 负缓存结论。
  final bool isNegative;
}

SearchResolution resolveSearch({
  required String rawQuery,
  required List<GeoCandidate> Function(String query) search,
  String? currentCountry,
  ({double lat, double lon})? myCoords,
}) {
  final attempts = searchAttempts(rawQuery);
  if (attempts.isEmpty) {
    return const SearchResolution(
      results: [],
      attempts: [],
      usedQuery: '',
      isNegative: true,
    );
  }

  final scorer = CandidateScorer(
    currentCountry: currentCountry,
    myCoords: myCoords == null ? null : GeoPoint(myCoords.lat, myCoords.lon),
  );

  for (var i = 0; i < attempts.length; i++) {
    final q = attempts[i];
    final ranked = scorer.rank(search(q));
    final isLast = i == attempts.length - 1;
    if (ranked.isNotEmpty && (!needsRetry(ranked) || isLast)) {
      return SearchResolution(
        results: ranked,
        attempts: attempts,
        usedQuery: q,
        isNegative: false,
      );
    }
  }

  return SearchResolution(
    results: const [],
    attempts: attempts,
    usedQuery: attempts.last,
    isNegative: true,
  );
}
