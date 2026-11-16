/// 太阳进度（W-13）。
sealed class SunProgress {
  const SunProgress();
}

class SunProgressValue extends SunProgress {
  const SunProgressValue(this.progress);

  /// ∈ [0,1]：日出前停 0，日落后停 1（不越界绘制）。
  final double progress;
}

class SunProgressPolar extends SunProgress {
  const SunProgressPolar({required this.isDay});

  final bool isDay;
}

/// W-13 日出→日落归一化进度。
///
/// 极昼/极夜判定优先用接口的 `daylight_duration`（W-12 已实测：极夜时
/// `sunrise == sunset`，若按「相等 = 极昼」会把极夜画成太阳高悬）。
SunProgress sunProgress({
  required int now,
  required int? sunrise,
  required int? sunset,
  num? daylightSec,
}) {
  if (daylightSec != null && daylightSec.isFinite) {
    final seconds = daylightSec.round();
    if (seconds >= 86400 - 60) return const SunProgressPolar(isDay: true);
    if (seconds <= 0) return const SunProgressPolar(isDay: false);
  }
  if (sunrise == null || sunset == null) {
    return const SunProgressPolar(isDay: false);
  }
  if (sunrise == sunset) {
    // 实测语义：相等 = 0 时长（极夜）。
    return const SunProgressPolar(isDay: false);
  }
  final span = sunset - sunrise;
  if (span <= 0) return const SunProgressPolar(isDay: false);
  if (span >= 86400 - 60) return const SunProgressPolar(isDay: true);
  final p = (now - sunrise) / span;
  return SunProgressValue(p.clamp(0.0, 1.0));
}
