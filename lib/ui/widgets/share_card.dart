// 分享卡片（P2-6）：一张能直接发给朋友的图。
//
// 硬约束：**不含坐标**（隐私承诺「坐标只在本机」不能靠分享图破功）。
// 视觉与主屏同一套「透明显影」：场景渐变直接做版面，文字靠字重、细线与留白分层，
// 不再套白色卡片。卡片本身仍是不透明的导出图，保证在聊天窗口里可读。
import '../material.dart';
import '../strings.dart';
import '../theme/tokens.dart';
import '../../domain/view/view_data.dart';

/// 分享时附带的文字：同样不含坐标。
///
/// 图片负责视觉，文案负责「不点开图片也能读到关键信息」：
/// 城市/温度/天气/高低温/体感，再补一句建议与更新时间。
String shareTextFor(ViewData view) {
  final String headline =
      '${view.cityName} ${view.tempLabel} ${view.conditionLabel}，'
      '${view.highLowLabel}，${view.feelsLabel}。';
  final String advice = view.advice.isEmpty ? '' : view.advice.first;
  return <String>[
    headline,
    if (advice.isNotEmpty) advice,
    '${view.updatedLabel} · 来自${UiStrings.appTitle}',
  ].join('\n');
}

/// 分享卡片本体。固定尺寸便于导出成图（宽 360dp）。
class ShareCard extends StatelessWidget {
  const ShareCard({required this.view, required this.colors, super.key});

  final ViewData view;

  /// 与主屏一致的天气渐变（U-02）。
  final List<Color> colors;

  static const double width = 360;
  static const double height = 460;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final foreground = UiForeground.fromGradient(colors);
    final iconKey = view.hours.isEmpty ? 'unknown' : view.hours.first.iconKey;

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
            // 右上角一层很淡的天光，给平面渐变一点层次；不影响文字对比度。
            Positioned(
              top: -90,
              right: -70,
              width: 260,
              height: 260,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: <Color>[
                      foreground.primary.withValues(alpha: 0.14),
                      foreground.primary.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
            // 轻遮罩：保证任意天气配色下文字都有对比度（U-03）。
            if (foreground.maskOpacity > 0)
              Positioned.fill(child: ColoredBox(color: foreground.maskColor)),
            Padding(
              padding: const EdgeInsets.all(UiSpacing.xl),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Icon(
                        WeatherIcons.iconFor(iconKey),
                        size: 18,
                        color: foreground.primary,
                      ),
                      const SizedBox(width: UiSpacing.xs),
                      Text(
                        UiStrings.appTitle,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: foreground.primary,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.8,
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
                  const Spacer(flex: 2),
                  Text(
                    view.cityName,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: foreground.secondary,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1.2,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: UiSpacing.xs),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: <Widget>[
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.bottomStart,
                          child: Text(
                            view.tempLabel,
                            maxLines: 1,
                            style: theme.textTheme.displayLarge?.copyWith(
                              color: foreground.primary,
                              fontSize: 96,
                              height: 0.9,
                              fontWeight: FontWeight.w200,
                              letterSpacing: -3,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: UiSpacing.sm),
                      Flexible(
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(
                            view.conditionLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: foreground.primary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: UiSpacing.sm),
                  Wrap(
                    spacing: UiSpacing.md,
                    runSpacing: UiSpacing.xs,
                    children: <Widget>[
                      Text(
                        view.feelsLabel,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: foreground.secondary,
                        ),
                      ),
                      Text(
                        view.highLowLabel,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: foreground.secondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: UiSpacing.lg),
                  Container(height: 1, color: foreground.dividerColor),
                  const SizedBox(height: UiSpacing.md),
                  if (view.advice.isNotEmpty)
                    Text(
                      view.advice.first,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: foreground.primary,
                        height: 1.5,
                      ),
                    ),
                  const Spacer(flex: 3),
                  if (view.days.isNotEmpty)
                    _MiniForecast(
                      days: view.days.take(3).toList(),
                      foreground: foreground,
                    ),
                  const SizedBox(height: UiSpacing.md),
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

/// 三日迷你预报：只给日期、图标与高低温，不抢主温度。
class _MiniForecast extends StatelessWidget {
  const _MiniForecast({required this.days, required this.foreground});

  final List<DayView> days;
  final UiForeground foreground;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: <Widget>[
        for (var i = 0; i < days.length; i++) ...<Widget>[
          if (i > 0)
            Container(
              width: 1,
              height: 38,
              margin: const EdgeInsets.symmetric(horizontal: UiSpacing.md),
              color: foreground.dividerColor,
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  days[i].dayLabel,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: foreground.secondary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: UiSpacing.xs),
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        days[i].highLabel,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: foreground.primary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      ' / ',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: foreground.secondary,
                      ),
                    ),
                    Flexible(
                      child: Text(
                        days[i].lowLabel,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: foreground.secondary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
