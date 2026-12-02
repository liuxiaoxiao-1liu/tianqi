/// UV 分档（W-12）。
enum UvBand { low, moderate, high, veryHigh, extreme, unknown }

/// 极昼/极夜标记。
enum PolarState {
  none,

  /// 当日全程为昼（实测 `daylight_duration == 86400`）。
  polarDay,

  /// 当日全程为夜（实测 `daylight_duration == 0`）。
  polarNight,

  /// 数据不足以判定（日出日落缺失且没有 daylight 时长）：不猜，UI 显示「—」。
  unknown,
}

class DaylightInfo {
  const DaylightInfo({
    required this.daylightSeconds,
    required this.uvBand,
    required this.polar,
  });

  final int daylightSeconds;
  final UvBand uvBand;
  final PolarState polar;

  bool get isPolar =>
      polar == PolarState.polarDay || polar == PolarState.polarNight;

  String get daylightLabel {
    if (polar == PolarState.unknown) return '—';
    final h = daylightSeconds ~/ 3600;
    final m = (daylightSeconds % 3600) ~/ 60;
    return '$h小时${m.toString().padLeft(2, '0')}分';
  }
}

/// 日照时长与极昼极夜判定的容差：86400 ± 60 秒视为「整天」。
const int kFullDayToleranceSec = 60;

/// W-12 日照时长与 UV 分档。
///
/// 判定顺序（按可靠性）：
/// 1. **接口 `daylight_duration`**（首选，已随换源移除）：实测 Open-Meteo 极昼给 86400、极夜给 0；
/// 2. 否则用 `sunset - sunrise`（绝对秒差，天然 DST 安全）；
/// 3. 两者都没有 → `PolarState.unknown`，UI 显示「—」，**不猜**。
///
/// 为什么不能靠「sunrise == sunset」判极昼（docs/03-算法.md 原文的写法）：
/// 实测 2026-11-15 / 2025-12-21：
/// - 极夜（特罗姆瑟 12-21、朗伊尔城 12-21）：`sunrise == sunset == 当地 00:00`，`daylight_duration = 0`；
/// - 极昼（麦克默多 11-15）：`sunrise = 当地 00:00`、`sunset = 次日 00:00`，`daylight_duration = 86400`。
/// 也就是说「相等」在真实数据里代表**极夜**，照原文实现会把极夜算成 24 小时日照。
DaylightInfo daylightInfo({
  required int? sunrise,
  required int? sunset,
  required double? uvMax,
  num? daylightSec,
}) {
  final band = uvBandOf(uvMax);

  // 1. 接口直接给的当日日照时长
  if (daylightSec != null && daylightSec.isFinite) {
    final seconds = daylightSec.round().clamp(0, 86400);
    if (seconds >= 86400 - kFullDayToleranceSec) {
      return DaylightInfo(
        daylightSeconds: 86400,
        uvBand: band,
        polar: PolarState.polarDay,
      );
    }
    if (seconds <= 0) {
      return DaylightInfo(
        daylightSeconds: 0,
        uvBand: band,
        polar: PolarState.polarNight,
      );
    }
    return DaylightInfo(
      daylightSeconds: seconds,
      uvBand: band,
      polar: PolarState.none,
    );
  }

  // 2. 用日出日落差值
  if (sunrise != null && sunset != null) {
    if (sunrise == sunset) {
      // 实测语义：相等 = 0 时长（极夜）。
      return DaylightInfo(
        daylightSeconds: 0,
        uvBand: band,
        polar: PolarState.polarNight,
      );
    }
    final span = sunset - sunrise;
    if (span <= 0) {
      return DaylightInfo(
        daylightSeconds: 0,
        uvBand: band,
        polar: PolarState.polarNight,
      );
    }
    if (span >= 86400 - kFullDayToleranceSec) {
      return DaylightInfo(
        daylightSeconds: 86400,
        uvBand: band,
        polar: PolarState.polarDay,
      );
    }
    return DaylightInfo(
      daylightSeconds: span,
      uvBand: band,
      polar: PolarState.none,
    );
  }

  // 3. 数据不足：不猜
  return DaylightInfo(
    daylightSeconds: 0,
    uvBand: band,
    polar: PolarState.unknown,
  );
}

UvBand uvBandOf(double? uv) {
  if (uv == null || uv.isNaN) return UvBand.unknown;
  if (uv < 3) return UvBand.low;
  if (uv < 6) return UvBand.moderate;
  if (uv < 8) return UvBand.high;
  if (uv < 11) return UvBand.veryHigh;
  return UvBand.extreme;
}

String uvBandLabel(UvBand band) => switch (band) {
  UvBand.low => '弱',
  UvBand.moderate => '中等',
  UvBand.high => '强',
  UvBand.veryHigh => '很强',
  UvBand.extreme => '极强',
  UvBand.unknown => '—',
};
