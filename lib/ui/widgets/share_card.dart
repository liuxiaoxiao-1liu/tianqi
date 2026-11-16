// 分享卡片（P2-6）：一张能直接发给朋友的图。
//
// 硬约束：**不含坐标**（隐私承诺「坐标只在本机」不能靠分享图破功）。
// 卡片只取「城市名 / 温度 / 天气 / 高低温 / 更新时间」这些用户已看到的公开信息。
import '../material.dart';
import '../strings.dart';
import '../theme/tokens.dart';
import '../../domain/view/view_data.dart';

/// 分享时附带的文字：同样不含坐标。
String shareTextFor(ViewData view) =>
    '${view.cityName} ${view.tempLabel} ${view.conditionLabel}，'
    '${view.highLowLabel} · 来自${UiStrings.appTitle}';

/// 分享卡片本体。固定尺寸便于导出成图（宽 360dp）。
class ShareCard extends StatelessWidget {
  const ShareCard({
    required this.view,
    required this.colors,
    super.key,
  });

  final ViewData view;

  /// 与主屏一致的天气渐变（U-02）。
  final List<Color> colors;

  static const double width = 360;
  static const double height = 460;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final foreground = UiForeground.fromGradient(colors);

    return SizedBox(
      width: width,
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: colors,
          ),
        ),
        child: Stack(
          children: <Widget>[
            // 轻遮罩：保证任意天气配色下文字都有对比度（U-03）。
            if (foreground.maskOpacity > 0)
              Positioned.fill(
                child: ColoredBox(color: foreground.maskColor),
              ),
            Padding(
              padding: const EdgeInsets.all(UiSpacing.xl),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Icon(
                        Icons.wb_sunny_outlined,
                        size: 20,
                        color: foreground.primary,
                      ),
                      const SizedBox(width: UiSpacing.xs),
                      Text(
                        UiStrings.appTitle,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: foreground.primary,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.5,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        view.updatedLabel,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: foreground.secondary,
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  Text(
                    view.cityName,
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: foreground.primary,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: UiSpacing.xs),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: <Widget>[
                      Text(
                        view.tempLabel,
                        style: theme.textTheme.displayLarge?.copyWith(
                          color: foreground.primary,
                          fontWeight: FontWeight.w700,
                          height: 1,
                        ),
                      ),
                      const SizedBox(width: UiSpacing.sm),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Text(
                          view.conditionLabel,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: foreground.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: UiSpacing.sm),
                  Text(
                    view.highLowLabel,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: foreground.secondary,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    UiStrings.shareCardFooter,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: foreground.secondary,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
