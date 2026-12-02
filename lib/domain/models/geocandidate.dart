/// 地理编码候选（docs/05-接口与数据契约.md）。
class GeoCandidate {
  const GeoCandidate({
    required this.id,
    required this.name,
    required this.lat,
    required this.lon,
    this.countryCode,
    this.country,
    this.admin1,
    this.admin2,
    this.timezone,
    this.population,
    this.featureCode,
    this.rank,
    this.score,
  });

  final int id;
  final String name;
  final double lat;
  final double lon;
  final String? countryCode;
  final String? country;
  final String? admin1;
  final String? admin2;
  final String? timezone;

  /// 实测常为 null（L-03：`pop ?? 0`）。
  final int? population;

  /// PPLA / PPLC / PPL / AIRP …（L-03 `lBoost`）。
  final String? featureCode;

  /// 源给出的位置评分（和风 GeoAPI `rank`，0–100）。
  /// 该源不提供人口，L-03 在 population 缺失时用它替代 pNorm。
  final int? rank;

  /// L-03 打分结果，排序后填充。
  final double? score;

  GeoCandidate withScore(double s) => GeoCandidate(
    id: id,
    name: name,
    lat: lat,
    lon: lon,
    countryCode: countryCode,
    country: country,
    admin1: admin1,
    admin2: admin2,
    timezone: timezone,
    population: population,
    featureCode: featureCode,
    rank: rank,
    score: s,
  );

  /// 行政区展示：`浙江·杭州`。
  String get subtitle {
    final parts = [
      admin1,
      admin2,
    ].where((e) => e != null && e.isNotEmpty).toList();
    if (parts.isEmpty) return country ?? '';
    return parts.join(' · ');
  }

  static GeoCandidate fromApiJson(Map<String, dynamic> j) => GeoCandidate(
    id: (j['id'] as num).toInt(),
    name: j['name'] as String? ?? '',
    lat: (j['latitude'] as num).toDouble(),
    lon: (j['longitude'] as num).toDouble(),
    countryCode: j['country_code'] as String?,
    country: j['country'] as String?,
    admin1: j['admin1'] as String?,
    admin2: j['admin2'] as String?,
    timezone: j['timezone'] as String?,
    population: (j['population'] as num?)?.toInt(),
    featureCode: j['feature_code'] as String?,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'lat': lat,
    'lon': lon,
    'countryCode': countryCode,
    'country': country,
    'admin1': admin1,
    'admin2': admin2,
    'timezone': timezone,
    'population': population,
    'featureCode': featureCode,
  };

  static GeoCandidate fromJson(Map<String, dynamic> j) => GeoCandidate(
    id: (j['id'] as num).toInt(),
    name: j['name'] as String? ?? '',
    lat: (j['lat'] as num).toDouble(),
    lon: (j['lon'] as num).toDouble(),
    countryCode: j['countryCode'] as String?,
    country: j['country'] as String?,
    admin1: j['admin1'] as String?,
    admin2: j['admin2'] as String?,
    timezone: j['timezone'] as String?,
    population: (j['population'] as num?)?.toInt(),
    featureCode: j['featureCode'] as String?,
  );
}
