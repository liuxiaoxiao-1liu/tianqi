import '../models/weather_kind.dart';

/// 三色渐变（0xRRGGBB，域层不依赖 Flutter 的 Color，U-02 再转）。
class Gradient3 {
  const Gradient3(this.top, this.mid, this.bottom);

  final int top;
  final int mid;
  final int bottom;

  List<int> get channels => [top, mid, bottom];
}

/// W-03 主题令牌选择。
///
/// 把 `(kind, isDay)` 映射到图标、文案 key、渐变色组。
/// 约束：令牌表是**纯数据**，不含逻辑分支；新增天气类型只加数据不改代码。
class ThemeToken {
  const ThemeToken({
    required this.iconKey,
    required this.labelKey,
    required this.dayGradient,
    required this.nightGradient,
    this.dayNightAgnostic = false,
  });

  final String iconKey;
  final String labelKey;
  final Gradient3 dayGradient;
  final Gradient3 nightGradient;

  /// 雾、雷、雪：昼夜共用同一套渐变。
  final bool dayNightAgnostic;

  Gradient3 gradientFor(bool isDay) {
    if (dayNightAgnostic) return dayGradient;
    return isDay ? dayGradient : nightGradient;
  }
}

/// 令牌表（纯数据，可外置为资源）。
const Map<WeatherKind, ThemeToken> kThemeTokens = {
  WeatherKind.clear: ThemeToken(
    iconKey: 'clear',
    labelKey: 'weather.clear',
    dayGradient: Gradient3(0xFF4A90D9, 0xFF6FB3E0, 0xFFB7D9F0),
    nightGradient: Gradient3(0xFF1B2A4A, 0xFF2A3F60, 0xFF3D5A80),
  ),
  WeatherKind.mostlyClear: ThemeToken(
    iconKey: 'mostly_clear',
    labelKey: 'weather.mostlyClear',
    dayGradient: Gradient3(0xFF5B9BD5, 0xFF7FB6E3, 0xFFC6DEF0),
    nightGradient: Gradient3(0xFF1F2D4D, 0xFF31445F, 0xFF44567A),
  ),
  WeatherKind.partly: ThemeToken(
    iconKey: 'partly',
    labelKey: 'weather.partly',
    dayGradient: Gradient3(0xFF78909C, 0xFF90A4AE, 0xFFCFD8DC),
    nightGradient: Gradient3(0xFF263238, 0xFF37474F, 0xFF546E7A),
  ),
  WeatherKind.overcast: ThemeToken(
    iconKey: 'overcast',
    labelKey: 'weather.overcast',
    dayGradient: Gradient3(0xFF78909C, 0xFF8D9DA6, 0xFFB0BEC5),
    nightGradient: Gradient3(0xFF232B2F, 0xFF37474F, 0xFF4E5860),
  ),
  WeatherKind.fog: ThemeToken(
    iconKey: 'fog',
    labelKey: 'weather.fog',
    dayGradient: Gradient3(0xFF9E9E9E, 0xFFBDBDBD, 0xFFE0E0E0),
    nightGradient: Gradient3(0xFF424242, 0xFF616161, 0xFF757575),
    dayNightAgnostic: true,
  ),
  WeatherKind.drizzle: ThemeToken(
    iconKey: 'drizzle',
    labelKey: 'weather.drizzle',
    dayGradient: Gradient3(0xFF546E7A, 0xFF78909C, 0xFFB0BEC5),
    nightGradient: Gradient3(0xFF1E2A30, 0xFF2E3C44, 0xFF3E4E58),
  ),
  WeatherKind.rain: ThemeToken(
    iconKey: 'rain',
    labelKey: 'weather.rain',
    dayGradient: Gradient3(0xFF37474F, 0xFF546E7A, 0xFF78909C),
    nightGradient: Gradient3(0xFF1A2226, 0xFF263238, 0xFF37474F),
  ),
  WeatherKind.freezingRain: ThemeToken(
    iconKey: 'freezing_rain',
    labelKey: 'weather.freezingRain',
    dayGradient: Gradient3(0xFF455A64, 0xFF607D8B, 0xFF90A4AE),
    nightGradient: Gradient3(0xFF1C2529, 0xFF2B3A42, 0xFF3D4F59),
  ),
  WeatherKind.freezingDrizzle: ThemeToken(
    iconKey: 'freezing_drizzle',
    labelKey: 'weather.freezingDrizzle',
    dayGradient: Gradient3(0xFF4E6A75, 0xFF6B8792, 0xFF9DB4BD),
    nightGradient: Gradient3(0xFF1D292E, 0xFF2C3B41, 0xFF3E5057),
  ),
  WeatherKind.snow: ThemeToken(
    iconKey: 'snow',
    labelKey: 'weather.snow',
    dayGradient: Gradient3(0xFF90A4AE, 0xFFB0BEC5, 0xFFECEFF1),
    nightGradient: Gradient3(0xFF37474F, 0xFF546E7A, 0xFF78909C),
    dayNightAgnostic: true,
  ),
  WeatherKind.snowShowers: ThemeToken(
    iconKey: 'snow_showers',
    labelKey: 'weather.snowShowers',
    dayGradient: Gradient3(0xFF9FB3BC, 0xFFC0CFD6, 0xFFE8EEF1),
    nightGradient: Gradient3(0xFF3D4C55, 0xFF586A75, 0xFF7A8C96),
    dayNightAgnostic: true,
  ),
  WeatherKind.showers: ThemeToken(
    iconKey: 'showers',
    labelKey: 'weather.showers',
    dayGradient: Gradient3(0xFF455A64, 0xFF607D8B, 0xFF90A4AE),
    nightGradient: Gradient3(0xFF1C2529, 0xFF2B3A42, 0xFF3D4F59),
  ),
  WeatherKind.thunder: ThemeToken(
    iconKey: 'thunder',
    labelKey: 'weather.thunder',
    dayGradient: Gradient3(0xFF37474F, 0xFF4E5A64, 0xFF6D7A85),
    nightGradient: Gradient3(0xFF141B1F, 0xFF20292E, 0xFF2E3A40),
    dayNightAgnostic: true,
  ),
  WeatherKind.unknown: ThemeToken(
    iconKey: 'unknown',
    labelKey: 'weather.unknown',
    dayGradient: Gradient3(0xFF78909C, 0xFF90A4AE, 0xFFB0BEC5),
    nightGradient: Gradient3(0xFF232B2F, 0xFF37474F, 0xFF4E5860),
  ),
};

/// 无对应令牌时 fallback 到 UNKNOWN，禁止返回 null。
ThemeToken themeTokenOf(WeatherKind kind, {required bool isDay}) {
  final token = kThemeTokens[kind] ?? kThemeTokens[WeatherKind.unknown]!;
  // 返回一个基于昼夜的稳定值；渐变由 U-02 再叠加时段与云量。
  return token;
}

/// 供 U-02 使用的渐变入口。
Gradient3 gradientFor(WeatherKind kind, {required bool isDay}) {
  final token = kThemeTokens[kind] ?? kThemeTokens[WeatherKind.unknown]!;
  return token.gradientFor(isDay);
}
