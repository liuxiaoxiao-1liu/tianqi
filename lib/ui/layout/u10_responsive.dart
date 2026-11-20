// U-10 大屏响应式布局
//
// 手机竖屏是主战场，但平板、折叠屏展开态、手机横屏都跑同一个主屏。
// 这里只做三件事，全部是纯计算、可单测：
//   1. 列数：宽度够（≥720dp）且没有被大字号占据时，主屏从单列切成「主信息 + 次要信息」双列；
//   2. 内容宽度上限：超宽屏不再把卡片拉成一条长条，两侧留白居中；
//   3. 大字号优先：textScale > 1.30 时强制单列（两列会把卡片压到读不清）。

/// 主屏列数。
enum HomeColumns {
  /// 手机竖屏 / 窄窗口 / 大字号。
  single,

  /// 平板、折叠屏展开、横屏宽窗口。
  two,
}

/// U-10 布局策略（纯计算，无副作用）。
class ResponsivePolicy {
  const ResponsivePolicy({required this.width, required this.textScale});

  /// 从窗口宽度与字号倍率构造。
  factory ResponsivePolicy.from({
    required double width,
    required double textScale,
  }) => ResponsivePolicy(width: width, textScale: textScale);

  /// 双列所需的最小宽度（dp）。低于它调成两列只会把每列压成 320dp 以下。
  static const double twoColumnMinWidth = 720;

  /// 单列内容的舒适上限（dp）：再宽一行文字就太长，眼睛要横着扫。
  static const double maxContentWidth = 1120;

  /// 超过该字号倍率一律单列（与 U-06 的 normal 上界一致）。
  static const double twoColumnMaxTextScale = 1.30;

  final double width;
  final double textScale;

  /// 当前列数。
  HomeColumns get columns =>
      width >= twoColumnMinWidth && textScale <= twoColumnMaxTextScale
      ? HomeColumns.two
      : HomeColumns.single;

  bool get isTwoColumn => columns == HomeColumns.two;

  /// 内容实际宽度（超宽屏封顶）。
  double get contentWidth => width > maxContentWidth ? maxContentWidth : width;

  /// 左右留白：窄屏用基础间距，超宽屏把多余宽度平分到两侧居中。
  double sidePadding(double base) {
    final extra = (width - contentWidth) / 2;
    return extra > base ? extra : base;
  }
}
