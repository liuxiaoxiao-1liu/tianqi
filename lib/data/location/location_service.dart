import 'dart:convert';

import '../../core/clock.dart';
import '../../domain/models/geo_point.dart';
import '../../domain/models/location.dart';
import '../cache/key_value_store.dart';
import 'position_source.dart';

/// L-01 定位降级链的层（用于诊断计数，仅第 5 层暴露给 UI）。
enum LocationStep { gps, lastKnown, lastCity, defaultCity, manual }

class LocationResolution {
  const LocationResolution({
    this.location,
    required this.step,
    this.needManualPick = false,
    this.usedSteps = const [],
    this.permissionDenied = false,
  });

  final Location? location;
  final LocationStep step;
  final bool needManualPick;

  /// 用户拒绝了定位权限（P2-7：UI 据此给出「去设置」引导）。
  final bool permissionDenied;

  /// 走过的层（每层失败静默降级，只记录 counter）。
  final List<LocationStep> usedSteps;
}

/// 上次成功定位的持久化记录（> 48h 跳过该层）。
class LastKnownLocation {
  const LastKnownLocation({
    required this.point,
    required this.at,
    required this.tz,
  });

  final GeoPoint point;
  final int at;
  final String tz;

  Map<String, dynamic> toJson() => {
    'lat': point.lat,
    'lon': point.lon,
    'at': at,
    'tz': tz,
  };

  static LastKnownLocation? fromJson(Map<String, dynamic> j) {
    final lat = (j['lat'] as num?)?.toDouble();
    final lon = (j['lon'] as num?)?.toDouble();
    if (lat == null || lon == null) return null;
    return LastKnownLocation(
      point: GeoPoint(lat, lon),
      at: (j['at'] as num?)?.toInt() ?? 0,
      tz: j['tz'] as String? ?? 'UTC',
    );
  }
}

/// 默认城市：上海（L-01 第 4 层，可在设置修改）。
const Location kDefaultCity = Location(
  id: 'geo:31.2304,121.4737',
  name: '上海',
  lat: 31.2304,
  lon: 121.4737,
  tz: 'Asia/Shanghai',
  admin1: '上海',
  country: '中国',
  countryCode: 'CN',
  nameSource: LocationNameSource.manual,
);

/// L-01 定位降级链。
///
/// ```
/// 1. 权限 granted → 5s 超时定位（low 精度 + 最近已知位置兜底），
///    精度 <= 5000m 才接受（粗定位常见 2000m，见 `l01_fix_quality.dart`）
/// 2. → 上次成功定位坐标（> 48h 跳过本层）
/// 3. → 上次查看的城市
/// 4. → 默认城市（上海）
/// 5. → NeedManualPick
/// ```
/// 首启**不阻塞**：直接展示默认城市数据 + 顶部一次性提示条（D1）。
class LocationService {
  LocationService({
    required this.source,
    required this.store,
    required this.clock,
    this.lastKnownMaxAgeSeconds = 48 * 3600,
    this.gpsTimeout = const Duration(seconds: 5),
  });

  final PositionSource source;
  final KeyValueStore store;
  final Clock clock;
  final int lastKnownMaxAgeSeconds;
  final Duration gpsTimeout;

  static const String _key = 'location:lastKnown';

  Future<LastKnownLocation?> readLastKnown() async {
    final raw = await store.getString(_key);
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      return LastKnownLocation.fromJson(decoded);
    } catch (_) {
      return null;
    }
  }

  /// 清除「上次位置」（隐私：超过保留期的记录不能只是不用，要删掉）。
  Future<void> clearLastKnown() => store.remove(_key);

  Future<void> saveLastKnown(GeoPoint point, String tz) async {
    final record = LastKnownLocation(point: point, at: clock.now(), tz: tz);
    await store.setString(_key, jsonEncode(record.toJson()));
  }

  /// 主流程。每一步失败都静默降级。
  Future<LocationResolution> resolve({
    Location? lastViewedCity,
    Location? defaultCity,
    bool skipGps = false,
  }) async {
    final used = <LocationStep>[];
    var permissionDenied = false;

    // ---- 1. GPS（skipGps：用户选了「仅浏览，不使用定位」→ 连权限都不申请）----
    final serviceEnabled = !skipGps && await source.isServiceEnabled();
    if (serviceEnabled) {
      final granted = await source.ensurePermission();
      if (!granted) permissionDenied = true;
      if (granted) {
        final point = await source.currentPosition(timeout: gpsTimeout);
        if (point != null) {
          used.add(LocationStep.gps);
          final loc = Location(
            id: 'geo:${point.lat.toStringAsFixed(3)},${point.lon.toStringAsFixed(3)}',
            name: '当前位置',
            lat: point.lat,
            lon: point.lon,
            tz: source.deviceTimezone,
            isCurrentLocation: true,
            nameSource: LocationNameSource.coords,
          );
          await saveLastKnown(point, source.deviceTimezone);
          return LocationResolution(
            location: loc,
            step: LocationStep.gps,
            usedSteps: used,
          );
        }
      }
    }
    used.add(LocationStep.gps);

    // ---- 2. 上次成功定位（48h 内）----
    final lastKnown = await readLastKnown();
    if (lastKnown != null &&
        clock.now() - lastKnown.at > lastKnownMaxAgeSeconds) {
      // 超过 48h：按隐私承诺直接删掉，而不是「不用但留着」。
      await clearLastKnown();
    }
    if (lastKnown != null &&
        clock.now() - lastKnown.at <= lastKnownMaxAgeSeconds) {
      used.add(LocationStep.lastKnown);
      return LocationResolution(
        location: Location(
          id: 'geo:${lastKnown.point.lat.toStringAsFixed(3)},${lastKnown.point.lon.toStringAsFixed(3)}',
          name: '当前位置',
          lat: lastKnown.point.lat,
          lon: lastKnown.point.lon,
          tz: lastKnown.tz,
          isCurrentLocation: true,
          nameSource: LocationNameSource.coords,
        ),
        step: LocationStep.lastKnown,
        usedSteps: used,
        permissionDenied: permissionDenied,
      );
    }
    used.add(LocationStep.lastKnown);

    // ---- 3. 上次查看的城市 ----
    if (lastViewedCity != null) {
      used.add(LocationStep.lastCity);
      return LocationResolution(
        location: lastViewedCity,
        step: LocationStep.lastCity,
        usedSteps: used,
        permissionDenied: permissionDenied,
      );
    }
    used.add(LocationStep.lastCity);

    // ---- 4. 默认城市 ----
    final fallback = defaultCity ?? kDefaultCity;
    used.add(LocationStep.defaultCity);
    return LocationResolution(
      location: fallback,
      step: LocationStep.defaultCity,
      usedSteps: used,
      // 修：这一层以前把 permissionDenied 丢了，导致「权限被拒 + 没有上次位置」
      // 时 UI 拿不到 denied 标记（P2-7 的「去设置」引导不出现，重定位也只报泛泛的失败）。
      permissionDenied: permissionDenied,
    );
  }
}
