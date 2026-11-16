/// 城市显示名的来源（L-02）。
enum LocationNameSource {
  /// 地理编码命中（距离 ≤ 25km）。
  geocode,

  /// 有候选但距离过远（> 25km）。
  nearby,

  /// 只有坐标，没有可用候选。
  coords,

  /// 手动选择/搜索添加。
  manual,
}

/// 位置：既表示缓存键的坐标来源，也表示城市列表条目。
class Location {
  const Location({
    required this.id,
    required this.name,
    required this.lat,
    required this.lon,
    required this.tz,
    this.admin1,
    this.country,
    this.countryCode,
    this.isCurrentLocation = false,
    this.nameSource = LocationNameSource.manual,
  });

  /// 稳定标识：地理编码 id 或 `geo:<lat>,<lon>`。
  final String id;
  final String name;
  final double lat;
  final double lon;

  /// IANA 时区名（T-01 依赖）。
  final String tz;

  final String? admin1;
  final String? country;
  final String? countryCode;

  /// 列表页中「当前位置」置顶条目（L-08：不可删除）。
  final bool isCurrentLocation;

  /// 名称来源，决定 UI 是否显示「附近 ·」前缀。
  final LocationNameSource nameSource;

  /// 展示用全名：「浙江·杭州」。
  String get displayName {
    switch (nameSource) {
      case LocationNameSource.nearby:
        return '附近 · $name';
      case LocationNameSource.coords:
        return '当前位置';
      case LocationNameSource.geocode:
      case LocationNameSource.manual:
        return admin1 == null || admin1!.isEmpty ? name : '$admin1·$name';
    }
  }

  Location copyWith({
    String? id,
    String? name,
    double? lat,
    double? lon,
    String? tz,
    String? admin1,
    String? country,
    String? countryCode,
    bool? isCurrentLocation,
    LocationNameSource? nameSource,
  }) => Location(
    id: id ?? this.id,
    name: name ?? this.name,
    lat: lat ?? this.lat,
    lon: lon ?? this.lon,
    tz: tz ?? this.tz,
    admin1: admin1 ?? this.admin1,
    country: country ?? this.country,
    countryCode: countryCode ?? this.countryCode,
    isCurrentLocation: isCurrentLocation ?? this.isCurrentLocation,
    nameSource: nameSource ?? this.nameSource,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'lat': lat,
    'lon': lon,
    'tz': tz,
    'admin1': admin1,
    'country': country,
    'countryCode': countryCode,
    'isCurrentLocation': isCurrentLocation,
    'nameSource': nameSource.name,
  };

  static Location fromJson(Map<String, dynamic> json) => Location(
    id: json['id'] as String,
    name: json['name'] as String,
    lat: (json['lat'] as num).toDouble(),
    lon: (json['lon'] as num).toDouble(),
    tz: (json['tz'] as String?) ?? 'UTC',
    admin1: json['admin1'] as String?,
    country: json['country'] as String?,
    countryCode: json['countryCode'] as String?,
    isCurrentLocation: json['isCurrentLocation'] as bool? ?? false,
    nameSource: LocationNameSource.values.firstWhere(
      (s) => s.name == json['nameSource'],
      orElse: () => LocationNameSource.manual,
    ),
  );

  @override
  bool operator ==(Object other) =>
      other is Location &&
      other.id == id &&
      other.lat == lat &&
      other.lon == lon;

  @override
  int get hashCode => Object.hash(id, lat, lon);

  @override
  String toString() => 'Location($displayName @ $lat,$lon, $tz)';
}
