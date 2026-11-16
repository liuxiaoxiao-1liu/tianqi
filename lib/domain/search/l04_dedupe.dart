import '../models/geocandidate.dart';

/// L-04 同名去重。
///
/// 同一城市在结果里出现多次（不同 feature_code 的行政区与城区）。
/// key = normalize(name) + "|" + (admin1 ?? "")；同 key 只保留第一个（已按 score 降序，即最高分）。
/// admin1 为 null 时（不同国家同名，不能用 admin1 合并）key 退化为 name + country_code。
List<GeoCandidate> dedupeCandidates(List<GeoCandidate> scored) {
  final seen = <String>{};
  final out = <GeoCandidate>[];
  for (final c in scored) {
    final key = candidateKey(c);
    if (seen.add(key)) out.add(c);
  }
  return out;
}

String candidateKey(GeoCandidate c) {
  final name = normalizeCandidateName(c.name);
  final admin1 = c.admin1;
  if (admin1 == null || admin1.isEmpty) {
    return '$name|${c.countryCode ?? ''}';
  }
  return '$name|$admin1';
}

/// 去空白、全角转半角、小写。
String normalizeCandidateName(String s) {
  final buffer = StringBuffer();
  for (final rune in s.runes) {
    var r = rune;
    // 全角 ASCII（FF01–FF5E）→ 半角
    if (r >= 0xFF01 && r <= 0xFF5E) {
      r = r - 0xFEE0;
    } else if (r == 0x3000) {
      r = 0x20;
    }
    buffer.writeCharCode(r);
  }
  return buffer.toString().replaceAll(RegExp(r'\s+'), '').toLowerCase();
}
