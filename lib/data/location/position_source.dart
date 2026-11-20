import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../../domain/models/geo_point.dart';
import '../../domain/search/l01_fix_quality.dart';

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

  /// 当前坐标（L-01 第 1 层）。
  ///
  /// 只看得到**粗略定位**（本项目只申请 `ACCESS_COARSE_LOCATION`）时：
  /// - 部分机型（2026-11-20 真机实测 ColorOS / Android 16）对
  ///   `accuracy: medium` 的请求**根本不派发**，会一路等到超时才失败；
  /// - 即便拿到点，系统对粗定位的 accuracy 常见 2000m，旧规则「<= 1000m」会把它判死。
  ///
  /// 因此这里改成三步：
  /// 1. 用 low 精度请求（走网络定位，通常 1s 内出点）；
  /// 2. 拿不到就退「最近一次已知位置」（粗定位常见 2000m，城市级足够，且是唯一能秒出的来源）；
  /// 3. 统一用 [acceptFix]（门限 5km）判定，避免再把自己的结果扔掉。
  @override
  Future<GeoPoint?> currentPosition({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    Position? fix;
    try {
      fix = await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(
          accuracy: LocationAccuracy.low,
          timeLimit: timeout,
        ),
      );
    } catch (_) {
      fix = null;
    }

    var source = 'current';
    if (fix == null) {
      try {
        fix = await Geolocator.getLastKnownPosition();
        source = 'lastKnown';
      } catch (_) {
        fix = null;
      }
    }
    final position = fix;
    if (position == null) return null;

    final point = GeoPoint(position.latitude, position.longitude);
    final accepted = acceptFix(
      accuracyM: position.accuracy,
      isNullIsland: point.isNullIsland,
      isValid: point.isValid,
    );
    if (kDebugMode) {
      // 只打精度/来源/是否接受，不打坐标（诊断用）。
      debugPrint(
        '[location] $source accuracy=${position.accuracy.toStringAsFixed(0)}m '
        'accepted=$accepted',
      );
    }
    return accepted ? point : null;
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
