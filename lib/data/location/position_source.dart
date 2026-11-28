import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../../domain/models/geo_point.dart';
import '../../domain/search/l01_fix_quality.dart';

/// 定位能力的抽象：便于在测试里替换，避免测试依赖真实 GPS（L-01 降级链要可测）。
abstract class PositionSource {
  /// 权限是否已授予（粗略必选，精确可选：用户在系统弹窗里可以只给「大致位置」）。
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

  /// 本进程是否已经主动请求过一次「精确位置」升级（避免每次刷新都弹窗）。
  static bool _preciseRequested = false;

  @override
  Future<bool> ensurePermission() async {
    var permission = await Geolocator.checkPermission();

    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    } else if (permission == LocationPermission.whileInUse &&
        !_preciseRequested) {
      // 「大致位置」已授予不代表精确位置已授予：Android 12+ 需要再请求一次才会弹
      // 「升级到精确」的对话框。每个进程只主动问一次；用户选「大致」就保持现状，
      // 后面 getCurrentPosition 的精度阶梯会自动降级。
      _preciseRequested = true;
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
  /// 只拿到**粗略定位**（用户在系统弹窗里选了「大致」）时：
  /// - 部分机型（2026-11-20 真机实测 ColorOS / Android 16）对
  ///   `accuracy: medium` 的请求**根本不派发**，会一路等到超时才失败；
  /// - 即便拿到点，系统对粗定位的 accuracy 常见 2000m；**不再按精度丢弃**（2026-11-21）。
  ///
  /// 2026-11-21 真机定位**永远失败**的根因：geolocator 在 GMS 存在时默认走
  /// `FusedLocationProviderClient`，而 ColorOS 把
  /// `Location Controller Extra Package: com.google.android.gms` 标成 **[disabled]**，
  /// 第三方应用通过 fused 的请求拿不到任何回调（`getCurrentPosition` 超时、
  /// `getLastKnownPosition` 返回 null），降级链只能落到默认城市。
  /// 系统自己的网络定位（`network` provider）工作正常，但它属于 AOSP `LocationManager`。
  ///
  /// 因此这里改成四步，优先走不依赖 GMS 的 AOSP 通道：
  /// 1. `AndroidSettings(forceLocationManager: true)` + low 精度请求（网络定位，通常 1s 内出点）；
  /// 2. 拿不到就退「最近一次已知位置」（同样走 LocationManager）；
  /// 3. 仍拿不到，再用一次默认 fused 通道（覆盖没有 LocationManager provider 的机型），3s 短超时；
  /// 4. 用 [isUsableFix] 只判 `(0,0)` 与非法经纬度——**不再按精度丢弃**。
  @override
  Future<GeoPoint?> currentPosition({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    Position? fix;
    var source = 'current';

    // 1) AOSP LocationManager（不依赖 GMS；国内 ROM 上唯一可靠的通道）。
    //    按 high → medium → low 逐级降精度：用户给了精确位置时 high 走 GPS/网络混合，
    //    只给「大致位置」时 high 会被系统拒绝，自动退到 medium（WiFi）或 low（基站）。
    for (final accuracy in <LocationAccuracy>[
      LocationAccuracy.high,
      LocationAccuracy.medium,
      LocationAccuracy.low,
    ]) {
      try {
        final got = await Geolocator.getCurrentPosition(
          locationSettings: AndroidSettings(
            accuracy: accuracy,
            timeLimit: timeout,
            forceLocationManager: true,
          ),
        );
        fix = got;
        break;
      } catch (_) {
        fix = null;
      }
    }

    // 2) 系统缓存的最近位置（同样强制 LocationManager）。
    if (fix == null) {
      try {
        fix = await Geolocator.getLastKnownPosition(
          forceAndroidLocationManager: true,
        );
        source = 'lastKnown';
      } catch (_) {
        fix = null;
      }
    }

    // 3) 兜底：默认 fused 通道（有些机型没有 LocationManager provider）。
    if (fix == null) {
      try {
        fix = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.low,
            timeLimit: Duration(seconds: 3),
          ),
        );
        source = 'fused';
      } catch (_) {
        fix = null;
      }
    }
    final position = fix;
    if (position == null) return null;

    final point = GeoPoint(position.latitude, position.longitude);
    final accepted = isUsableFix(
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

  /// [ensurePermission] 被调用了几次（1.6.0 权限引导直接调它，不取坐标）。
  int permissionCalls = 0;

  @override
  Future<bool> isServiceEnabled() async => serviceEnabled;

  @override
  Future<bool> openAppSettings() async {
    openSettingsCalls++;
    return true;
  }

  int openSettingsCalls = 0;

  @override
  Future<bool> ensurePermission() async {
    permissionCalls++;
    return permissionGranted;
  }

  @override
  Future<GeoPoint?> currentPosition({
    Duration timeout = const Duration(seconds: 8),
  }) async {
    positionCalls++;
    return position;
  }
}
