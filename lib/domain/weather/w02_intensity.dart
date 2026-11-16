import '../models/weather_kind.dart';

/// W-02 强度派生。
///
/// 同一种天气要区分小雨/中雨/大雨，但枚举不能爆炸：
/// 强度直接由 WMO 码个位数字推导，各源口径一致（S-09 也复用这条规则）。
Intensity intensityOf(int? code, WeatherKind kind) {
  if (code == null) return Intensity.none;

  if (const {
    WeatherKind.rain,
    WeatherKind.drizzle,
    WeatherKind.snow,
    WeatherKind.showers,
    WeatherKind.snowShowers,
  }.contains(kind)) {
    switch (code % 10) {
      case 1:
        return Intensity.light;
      case 3:
        // 80（阵雨）默认中：个位 0 归到 moderate。
        return Intensity.moderate;
      case 5:
      case 7:
      case 9:
        return Intensity.heavy;
      default:
        // code % 10 == 0（如 80）→ moderate
        return Intensity.moderate;
    }
  }

  if (kind == WeatherKind.thunder) {
    // 95 → moderate；96/99 → heavy（伴冰雹）
    return code == 95 ? Intensity.moderate : Intensity.heavy;
  }

  // 冻毛毛雨/冻雨按液性强度处理
  if (kind == WeatherKind.freezingDrizzle || kind == WeatherKind.freezingRain) {
    return code % 10 >= 5 ? Intensity.heavy : Intensity.moderate;
  }

  return Intensity.none;
}

/// 显示文案：「中雨」。
String intensityLabel(WeatherKind kind, Intensity intensity) {
  switch (kind) {
    case WeatherKind.rain:
      return switch (intensity) {
        Intensity.light => '小雨',
        Intensity.moderate => '中雨',
        Intensity.heavy => '大雨',
        Intensity.none => '雨',
      };
    case WeatherKind.snow:
      return switch (intensity) {
        Intensity.light => '小雪',
        Intensity.moderate => '中雪',
        Intensity.heavy => '大雪',
        Intensity.none => '雪',
      };
    case WeatherKind.drizzle:
      return '毛毛雨';
    case WeatherKind.showers:
      return switch (intensity) {
        Intensity.heavy => '强阵雨',
        _ => '阵雨',
      };
    case WeatherKind.snowShowers:
      return '阵雪';
    case WeatherKind.thunder:
      return intensity == Intensity.heavy ? '雷暴冰雹' : '雷阵雨';
    case WeatherKind.freezingRain:
      return '冻雨';
    case WeatherKind.freezingDrizzle:
      return '冻毛毛雨';
    default:
      return kind.label;
  }
}
