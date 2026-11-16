import 'package:geolocator/geolocator.dart';

import '../../domain/models/geo_point.dart';

/// 定位能力的抽象：便于在测试里替换，避免测试依赖真实 GPS（L-01 降级链要可测）。
abstract class PositionSource {
  /// 权限是否已授予（只申请粗略定位，不申请精确，§5.3）。
  Future<bool> ensurePermission();

  /// 当前坐标；失败返回 null（各层失败静默降级）。
  Future<GeoPoint?> currentPosition({Duration timeout});

  /// 设备时区名（定位后、地理编码返回前作为 T-01 的兜底 tz）。
  String get deviceTimezone;

  /// 平台定位服务是否开启。
  Future<bool> isServiceEnabled();

  /// 打开本应用的系统设置页（P2-7：拒绝权限后的引导路径）。
  Future<bool> openAppSettings();
}

/// geolocator 实现（官方维护，权限 API 完整）。
class GeolocatorPositionSource implements PositionSource {
  GeolocatorPositionSource({this.deviceTimezone = 'Asia/Shanghai'});

  @override
  final String deviceTimezone;

  @override
  Future<bool> isServiceEnabled() => Geolocator.isLocationServiceEnabled();

  @override
  Future<bool> openAppSettings() => Geolocator.openAppSettings();

  @override
  Future<bool> ensurePermission() async {
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      return false;
    }
    return true;
  }

  @override
  Future<GeoPoint?> currentPosition({
    Duration timeout = const Duration(seconds: 8),
  }) async {
    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: timeout,
        ),
      );
      final point = GeoPoint(position.latitude, position.longitude);
      // L-01 边界：模拟器返回 (0,0) → 视为失败。
      if (point.isNullIsland || !point.isValid) return null;
      // 精度 <= 1000m 才接受。
      if (position.accuracy > 1000) return null;
      return point;
    } catch (_) {
      return null;
    }
  }
}

/// 测试实现：可控返回。
class FakePositionSource implements PositionSource {
  FakePositionSource({
    this.position,
    this.permissionGranted = true,
    this.serviceEnabled = true,
    this.deviceTimezone = 'Asia/Shanghai',
  });

  GeoPoint? position;
  bool permissionGranted;
  bool serviceEnabled;

  @override
  final String deviceTimezone;

  int positionCalls = 0;

  @override
  Future<bool> isServiceEnabled() async => serviceEnabled;

  @override
  Future<bool> openAppSettings() async {
    openSettingsCalls++;
    return true;
  }

  int openSettingsCalls = 0;

  @override
  Future<bool> ensurePermission() async => permissionGranted;

  @override
  Future<GeoPoint?> currentPosition({
    Duration timeout = const Duration(seconds: 8),
  }) async {
    positionCalls++;
    return position;
  }
}
