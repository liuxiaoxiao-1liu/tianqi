// 主题令牌：颜色 token、图标 token、间距/圆角与前景色封装（配合 U-02/U-03）。
import '../material.dart';
import '../../domain/models/weather_kind.dart';
import '../../domain/weather/w03_theme_tokens.dart';
import 'u03_contrast.dart';

/// 浅色文字（用于深色渐变背景）。
const Color kTextOnDark = Color(0xFFFFFFFF);

/// 次要文字（用于深色渐变背景）。
const Color kTextSecondaryOnDark = Color(0xCCFFFFFF);

/// 深色文字（用于浅色背景）。
const Color kTextOnLight = kContrastInk;

/// 次要文字（用于浅色背景）。
const Color kTextSecondaryOnLight = Color(0xB31A1A1A);

/// 主题种子色（Material 3）。
const Color kSeedColor = Color(0xFF3A7BD5);

/// 中性渐变的兜底色（未知天气 / 骨架屏）。
const List<Color> kNeutralGradient = <Color>[
  Color(0xFF44607C),
  Color(0xFF5C7893),
  Color(0xFF8AA3B8),
];

/// 日温区间条的冷暖端色（W-08 rangeL/rangeR 用）。
const Color kRangeCool = Color(0xFF8CC4E8);
const Color kRangeWarm = Color(0xFFF2A65A);

/// 间距（dp）。
abstract final class UiSpacing {
  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

/// 圆角（dp）。
abstract final class UiRadius {
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 20;

  /// 二级页面板顶部的大圆角（覆盖整个页面宽，比 [lg] 再大一档）。
  static const double xl = 24;
  static const double pill = 999;
}

/// 浅色内容页（城市/搜索/设置/关于）的描边与输入框填充。
/// 不用 Material 的 surfaceContainer：蓝种子会带出淡紫，和首页玻璃不是一套。
///
/// 透明显影之后，内容页不再铺整块白卡，层次由描边与细线给出。
const Color kPageCardColor = Color(0xFFFFFFFF);
const Color kPageCardBorder = Color(0x1A000000);

/// 深色内容页（P3-6）：比页底亮一档的蓝灰，不用纯黑。
const Color kPageCardBorderDark = Color(0x33FFFFFF);
const Color kPageFieldDark = Color(0xFF141C27);

/// 当前是否深色主题（P3-6）。
bool isDarkTheme(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark;

/// 内容页描边。
Color pageCardBorderOf(BuildContext context) =>
    isDarkTheme(context) ? kPageCardBorderDark : kPageCardBorder;

/// 输入框/胶囊的填充色。
Color pageFieldColorOf(BuildContext context) =>
    isDarkTheme(context) ? kPageFieldDark : kPageCardColor;

/// E-05：可点区域最小尺寸。
const double kMinTouchTarget = 48;

/// 文本色投票：供 U-03 决定整页前景。
class UiForeground {
  const UiForeground({
    required this.primary,
    required this.secondary,
    required this.maskOpacity,
    required this.onLight,
    this.artBacked = false,
  });

  factory UiForeground.fromGradient(List<Color> colors) {
    final choice = pickForegroundForGradient(colors, minRatio: kContrastBody);
    final onLight = !choice.isLight;
    return UiForeground(
      primary: choice.color,
      secondary: onLight ? kTextSecondaryOnLight : kTextSecondaryOnDark,
      maskOpacity: choice.maskOpacity,
      onLight: onLight,
    );
  }

  /// 写实场景背景：前景明暗由素材平均亮度决定，卡片用毛玻璃。
  factory UiForeground.fromScene({required bool darkInk}) => UiForeground(
    primary: darkInk ? kTextOnLight : kTextOnDark,
    secondary: darkInk ? kTextSecondaryOnLight : kTextSecondaryOnDark,
    maskOpacity: 0,
    onLight: darkInk,
    artBacked: true,
  );

  final Color primary;
  final Color secondary;

  /// 背景需要叠加的黑色遮罩不透明度（U-03）。
  final double maskOpacity;

  /// 是否浅色背景（用深色文字 + 深色卡片）。
  final bool onLight;

  /// 背景是写实照片：卡片需要毛玻璃与更强的半透明底色。
  final bool artBacked;

  Color get maskColor =>
      Color.from(alpha: maskOpacity, red: 0, green: 0, blue: 0);

  /// 半透明卡片底色：浅色背景用白卡、深色背景用黑卡（都是「比背景亮/暗一档」）。
  Color get cardColor => artBacked
      ? (onLight ? const Color(0x57FFFFFF) : const Color(0x4D000000))
      : (onLight ? const Color(0x14000000) : const Color(0x1FFFFFFF));

  Color get cardStrongColor => artBacked
      ? (onLight ? const Color(0x80FFFFFF) : const Color(0x66000000))
      : (onLight ? const Color(0x1F000000) : const Color(0x2EFFFFFF));

  /// 6% 淡底：透明列表行、逐小时曲线带。
  Color get rowTint => artBacked
      ? (onLight ? const Color(0x0FFFFFFF) : const Color(0x0F000000))
      : (onLight ? const Color(0x0A000000) : const Color(0x0FFFFFFF));

  /// 8% 淡底：需要托住密集数据时使用，仍不加边框。
  Color get frostColor => artBacked
      ? (onLight ? const Color(0x14FFFFFF) : const Color(0x14000000))
      : (onLight ? const Color(0x0D000000) : const Color(0x14FFFFFF));

  /// 写实背景上的文字阴影：不靠底板也能读。
  List<Shadow> get textShadow => onLight
      ? const <Shadow>[
          Shadow(color: Color(0x80FFFFFF), blurRadius: 4, offset: Offset(0, 1)),
        ]
      : const <Shadow>[
          Shadow(color: Color(0x66000000), blurRadius: 4, offset: Offset(0, 1)),
        ];

  /// 大字号（温度）用的双层柔和阴影。
  List<Shadow> get strongTextShadow => onLight
      ? const <Shadow>[
          Shadow(color: Color(0x99FFFFFF), blurRadius: 8, offset: Offset(0, 2)),
          Shadow(color: Color(0x4DFFFFFF), blurRadius: 24),
        ]
      : const <Shadow>[
          Shadow(color: Color(0x73000000), blurRadius: 8, offset: Offset(0, 2)),
          Shadow(color: Color(0x33000000), blurRadius: 24),
        ];

  Color get borderColor => artBacked
      ? (onLight ? const Color(0x59FFFFFF) : const Color(0x24FFFFFF))
      : (onLight ? const Color(0x24000000) : const Color(0x2EFFFFFF));

  Color get dividerColor => artBacked
      ? (onLight ? const Color(0x1F000000) : const Color(0x2EFFFFFF))
      : (onLight ? const Color(0x1F000000) : const Color(0x26FFFFFF));
}

/// AQI 颜色令牌（Q-03 的 colorKey 字符串 → 色值）。
abstract final class AqiColors {
  static const Map<String, Color> values = <String, Color>{
    'aqi.green': Color(0xFF2EBD59),
    'aqi.yellow': Color(0xFFF2C94C),
    'aqi.orange': Color(0xFFF2994A),
    'aqi.red': Color(0xFFEB5757),
    'aqi.purple': Color(0xFF9B51E0),
    'aqi.maroon': Color(0xFF7B1F3A),
    'aqi.unknown': Color(0xFF9E9E9E),
  };

  static Color colorFor(String? key) => values[key] ?? values['aqi.unknown']!;
}

/// 预警颜色令牌（S-07）。
abstract final class AlertColors {
  static const Map<String, Color> values = <String, Color>{
    'alert.red': Color(0xFFD64545),
    'alert.orange': Color(0xFFE8833A),
    'alert.yellow': Color(0xFFE6B94D),
    'alert.blue': Color(0xFF4A90D9),
  };

  static Color colorFor(String? key) => values[key] ?? values['alert.blue']!;
}

/// E-02：只用 `Icons.*` 常量，禁止 `IconData(0x...)` 动态构造（便于 tree-shake）。
abstract final class WeatherIcons {
  static const Map<String, IconData> values = <String, IconData>{
    // 天气现象（W-03 iconKey）
    'clear': Icons.wb_sunny,
    'mostly_clear': Icons.wb_sunny_outlined,
    'partly': Icons.wb_cloudy,
    'overcast': Icons.cloud,
    'fog': Icons.foggy,
    'drizzle': Icons.grain,
    'rain': Icons.water_drop,
    'freezing_rain': Icons.severe_cold,
    'freezing_drizzle': Icons.ac_unit,
    'snow': Icons.ac_unit,
    'snow_showers': Icons.cloudy_snowing,
    'showers': Icons.umbrella,
    'thunder': Icons.thunderstorm,
    'unknown': Icons.help_outline,
    // 指标图标
    'humidity': Icons.water_drop,
    'wind': Icons.air,
    'pressure': Icons.speed,
    'uv': Icons.wb_sunny_outlined,
    'dew': Icons.opacity,
    'sunrise': Icons.wb_twilight,
    'daylight': Icons.light_mode,
    'visibility': Icons.visibility,
  };

  static IconData iconFor(String? key) => values[key] ?? Icons.help_outline;
}

/// 顶级别名：便于测试/评审直接引用 `kWeatherIcons[key]`。
const Map<String, IconData> kWeatherIcons = WeatherIcons.values;

/// AQI 颜色表别名（key 为 Q-03 的 colorKey）。
const Map<String, Color> kAqiColors = AqiColors.values;

/// 预警颜色表别名。
const Map<String, Color> kAlertColors = AlertColors.values;

/// W-03 渐变令牌 → Flutter Color 的转换（Gradient3 是 0xAARRGGBB 的 int）。
abstract final class GradientTokens {
  static Color colorOf(int argb) => Color(argb);

  /// 单个 Gradient3 → 三色。
  static List<Color> from(Gradient3 gradient) => <Color>[
    Color(gradient.top),
    Color(gradient.mid),
    Color(gradient.bottom),
  ];

  static ThemeToken? tokenFor(WeatherKind kind) => kThemeTokens[kind];

  /// 白天渐变（未知 kind 回退到 unknown 令牌）。
  static List<Color> dayGradientFor(WeatherKind kind) {
    final token = kThemeTokens[kind] ?? kThemeTokens[WeatherKind.unknown]!;
    return from(token.dayGradient);
  }

  /// 夜间渐变。
  static List<Color> nightGradientFor(WeatherKind kind) {
    final token = kThemeTokens[kind] ?? kThemeTokens[WeatherKind.unknown]!;
    return from(token.nightGradient);
  }
}
