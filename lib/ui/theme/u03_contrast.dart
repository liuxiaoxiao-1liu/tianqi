// U-03 前景对比度自适应（WCAG 2.1）
// 规格：L(color) = 0.2126R + 0.7152G + 0.0722B（先线性化）；正文 4.5:1，大字号 3:1；
//       白 / #1A1A1A 都不够时给白字加黑色遮罩，遮罩不透明度上限 0.35。
import 'dart:math' as math;

import '../material.dart';
import 'u02_gradient.dart' show averageGradientColor;

/// 白色前景。
const Color kContrastWhite = Color(0xFFFFFFFF);

/// 深色前景（不是纯黑，避免在浅色背景上过硬）。
const Color kContrastInk = Color(0xFF1A1A1A);

/// 正文对比度下限（WCAG AA）。
const double kContrastBody = 4.5;

/// 大字号对比度下限（≥24px，或 ≥18.66px 加粗）。
const double kContrastLarge = 3.0;

/// 遮罩不透明度上限。
const double kMaxMaskOpacity = 0.35;

/// WCAG 2.1 的 sRGB 线性化。
double linearize(double channel) {
  final c = channel.clamp(0.0, 1.0).toDouble();
  return c <= 0.03928
      ? c / 12.92
      : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
}

/// 相对亮度 L。
double relativeLuminance(Color color) =>
    0.2126 * linearize(color.r) +
    0.7152 * linearize(color.g) +
    0.0722 * linearize(color.b);

/// WCAG 对比度：(较亮 + 0.05) / (较暗 + 0.05)。
double contrastRatio(Color a, Color b) {
  final la = relativeLuminance(a);
  final lb = relativeLuminance(b);
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

/// U-03 的输出：前景色 + 需要叠加的黑色遮罩不透明度。
class ForegroundChoice {
  const ForegroundChoice({
    required this.color,
    required this.maskOpacity,
    required this.minRatio,
  });

  final Color color;

  /// 0 表示不需要遮罩；最大 [kMaxMaskOpacity]。
  final double maskOpacity;

  final double minRatio;

  /// 选中的是不是浅色（白字）。
  bool get isLight => relativeLuminance(color) > 0.5;

  /// 需要覆盖在背景上的遮罩色（透明时不绘制）。
  Color get maskColor =>
      Color.from(alpha: maskOpacity, red: 0, green: 0, blue: 0);
}

/// U-03 纯函数：在给定背景上挑一个可读的前景色。
///
/// 优先级：白 → #1A1A1A → 白 + 黑色遮罩（按 1/100 递增，上限 0.35）。
ForegroundChoice pickForeground(Color bgAverage, {required double minRatio}) {
  if (contrastRatio(kContrastWhite, bgAverage) >= minRatio) {
    return ForegroundChoice(
      color: kContrastWhite,
      maskOpacity: 0,
      minRatio: minRatio,
    );
  }
  if (contrastRatio(kContrastInk, bgAverage) >= minRatio) {
    return ForegroundChoice(
      color: kContrastInk,
      maskOpacity: 0,
      minRatio: minRatio,
    );
  }

  // 中灰背景：两种纯色都不够，用白色 + 黑色遮罩压低背景亮度。
  const steps = 35;
  for (var i = 1; i <= steps; i++) {
    final opacity = i / steps * kMaxMaskOpacity;
    final masked = compositeBlack(bgAverage, opacity);
    if (contrastRatio(kContrastWhite, masked) >= minRatio) {
      return ForegroundChoice(
        color: kContrastWhite,
        maskOpacity: opacity,
        minRatio: minRatio,
      );
    }
  }
  return ForegroundChoice(
    color: kContrastWhite,
    maskOpacity: kMaxMaskOpacity,
    minRatio: minRatio,
  );
}

/// 对整组渐变取面积加权平均后做一次决策。
ForegroundChoice pickForegroundForGradient(
  List<Color> gradientColors, {
  double minRatio = kContrastBody,
}) {
  return pickForeground(
    averageGradientColor(gradientColors),
    minRatio: minRatio,
  );
}

Color compositeBlack(Color background, double opacity) {
  final t = opacity.clamp(0.0, 1.0).toDouble();
  return Color.from(
    alpha: 1,
    red: background.r * (1 - t),
    green: background.g * (1 - t),
    blue: background.b * (1 - t),
  );
}
