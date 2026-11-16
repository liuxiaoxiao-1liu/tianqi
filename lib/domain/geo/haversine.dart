import 'dart:math' as math;

import '../models/geo_point.dart';

/// 地球平均半径（km，L-08 规定值）。
const double kEarthRadiusKm = 6371.0088;

/// haversine 距离（km）。L-02/L-03/L-08 共用，只在这里实现一次。
double haversineKm(GeoPoint a, GeoPoint b) =>
    haversineLatLon(a.lat, a.lon, b.lat, b.lon);

double haversineLatLon(double lat1, double lon1, double lat2, double lon2) {
  final phi1 = _rad(lat1);
  final phi2 = _rad(lat2);
  final dPhi = phi2 - phi1;
  final dLambda = _rad(lon2 - lon1);
  final sinDPhi = math.sin(dPhi / 2);
  final sinDLambda = math.sin(dLambda / 2);
  final h =
      sinDPhi * sinDPhi +
      math.cos(phi1) * math.cos(phi2) * sinDLambda * sinDLambda;
  return 2 * kEarthRadiusKm * math.atan2(math.sqrt(h), math.sqrt(1 - h));
}

double _rad(double deg) => deg * math.pi / 180;
