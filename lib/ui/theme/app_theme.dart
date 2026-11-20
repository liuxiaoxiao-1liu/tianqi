// 应用主题（P3-6）：跟随系统深浅色。
//
// 主屏前景仍由写实背景/渐变决定（U-02/U-03），这里负责二级页面、对话框、
// 输入框与卡片的明暗。浅色保持原有蓝白基调，深色用低饱和蓝黑，避免纯黑 OLED 断层。
import '../material.dart';
import 'tokens.dart';

/// 浅色页底。
const Color kLightScaffold = Color(0xFFF7F9FC);

/// 深色页底。
const Color kDarkScaffold = Color(0xFF10161F);

/// 构建应用主题；`brightness` 由 `MaterialApp.themeMode: system` 决定。
ThemeData buildAppTheme(Brightness brightness) {
  final bool dark = brightness == Brightness.dark;
  return ThemeData(
    brightness: brightness,
    colorScheme: ColorScheme.fromSeed(
      seedColor: kSeedColor,
      brightness: brightness,
    ),
    scaffoldBackgroundColor: dark ? kDarkScaffold : kLightScaffold,
  );
}
