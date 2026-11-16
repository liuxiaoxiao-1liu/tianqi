/// 坐标（WGS84）。
class GeoPoint {
  const GeoPoint(this.lat, this.lon);

  final double lat;
  final double lon;

  bool get isValid => lat >= -90 && lat <= 90 && lon >= -180 && lon <= 180;

  /// 模拟器/定位失败常见哨兵值 (0,0)，L-01 视为失败。
  bool get isNullIsland => lat == 0 && lon == 0;

  Map<String, dynamic> toJson() => {'lat': lat, 'lon': lon};

  static GeoPoint fromJson(Map<String, dynamic> json) => GeoPoint(
    (json['lat'] as num).toDouble(),
    (json['lon'] as num).toDouble(),
  );

  @override
  bool operator ==(Object other) =>
      other is GeoPoint && other.lat == lat && other.lon == lon;

  @override
  int get hashCode => Object.hash(lat, lon);

  @override
  String toString() => 'GeoPoint($lat, $lon)';
}
