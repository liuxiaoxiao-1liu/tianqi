// U-06 字号缩放适配
// 规格：[0.85,1.30] 正常；(1.30,1.70] 收紧（间距 ×0.8、曲线高度 −15%、次要信息收进「更多」）；
//       >1.70 单列滚动、每行一个指标、隐藏装饰；>3.0 钳制到 3.0。
/// 字号档位。
enum TextScaleBucket {
  /// [0.85, 1.30]。
  normal,

  /// (1.30, 1.70]。
  compact,

  /// > 1.70（含被钳制到 3.0 的极端值）。
  singleColumn,
}

/// U-06 的布局策略：由系统 textScale 派生，纯计算、无副作用。
class TextScalePolicy {
  const TextScalePolicy({required this.scale, required this.bucket});

  factory TextScalePolicy.fromScale(double scale) {
    final clamped = clampScale(scale);
    return TextScalePolicy(scale: clamped, bucket: bucketOf(clamped));
  }

  /// 正常布局下限（低于该值仍按正常处理）。
  static const double minNormalScale = 0.85;

  /// 正常布局上限。
  static const double normalMaxScale = 1.30;

  /// 收紧布局上限。
  static const double compactMaxScale = 1.70;

  /// 极端设置下的钳制上限。
  static const double maxScale = 3.0;

  final double scale;
  final TextScaleBucket bucket;

  /// 间距系数：收紧档 ×0.8。
  double get spacingFactor => bucket == TextScaleBucket.normal ? 1.0 : 0.8;

  /// 曲线高度系数：收紧档 −15%。
  double get curveHeightFactor => bucket == TextScaleBucket.normal ? 1.0 : 0.85;

  /// 次要指标是否收进「更多」（气压/露点/日照）。
  bool get hideSecondaryMetrics => bucket != TextScaleBucket.normal;

  /// 指标网格是否单列（每行一个）。
  bool get singleColumnMetrics => bucket == TextScaleBucket.singleColumn;

  /// 是否隐藏纯装饰元素（太阳进度、分隔线等）。
  bool get hideDecorations => bucket == TextScaleBucket.singleColumn;

  /// 按档位缩放一个基础间距。
  double gap(double base) => base * spacingFactor;

  /// 是否被钳制（> 3.0）。
  static bool isClamped(double scale) => scale > maxScale;

  static double clampScale(double scale) {
    if (scale.isNaN || scale.isInfinite) return 1.0;
    if (scale > maxScale) return maxScale;
    return scale;
  }
}

/// U-06 纯函数：textScale → 档位。
TextScaleBucket bucketOf(double scale) {
  final s = TextScalePolicy.clampScale(scale);
  if (s <= TextScalePolicy.normalMaxScale) return TextScaleBucket.normal;
  if (s <= TextScalePolicy.compactMaxScale) return TextScaleBucket.compact;
  return TextScaleBucket.singleColumn;
}
