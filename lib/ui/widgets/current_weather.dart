// 主屏区块：当前天气主体（大温度 + 体感 + 现象 + 高低温）。
import '../material.dart';
import '../motion/u04_transition.dart';
import '../theme/tokens.dart';
import '../../domain/view/view_data.dart';

/// 当前天气主体。大温度用 U-04 过渡，切换城市时整体淡入。
class CurrentWeatherView extends StatelessWidget {
  const CurrentWeatherView({
    required this.view,
    required this.foreground,
    super.key,
    this.mode = ValueChangeMode.refresh,
    this.reduceMotion = false,
  });

  final ViewData view;
  final UiForeground foreground;
  final ValueChangeMode mode;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // 数字与单位分开排版：23 大、°C 小，层级更像杂志而不是一整块字符串。
    final match = RegExp(r'^(-?\d+(?:\.\d+)?)(.*)$').firstMatch(view.tempLabel);
    final number = match?.group(1) ?? view.tempLabel;
    final unit = match?.group(2) ?? '';
    final tempStyle = theme.textTheme.displayLarge?.copyWith(
      color: foreground.primary,
      fontSize: 96,
      height: 0.95,
      fontWeight: FontWeight.w200,
      letterSpacing: -2,
      shadows: foreground.strongTextShadow,
    );
    final unitStyle = theme.textTheme.headlineSmall?.copyWith(
      color: foreground.primary.withValues(alpha: 0.82),
      fontSize: 34,
      fontWeight: FontWeight.w400,
      height: 1,
      shadows: foreground.textShadow,
    );

    return Semantics(
      container: true,
      excludeSemantics: true,
      label:
          '${view.cityName}，温度 ${view.tempLabel}，'
          '${view.feelsLabel}，${view.conditionLabel}，今日 ${view.highLowLabel}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (view.dateHeader.isNotEmpty)
            Text(
              view.dateHeader,
              style: theme.textTheme.labelMedium?.copyWith(
                color: foreground.secondary,
                shadows: foreground.textShadow,
              ),
            ),
          const SizedBox(height: UiSpacing.xs),
          // 大字号仍要能在 320dp + textScale 3.0 下放下：用 FittedBox 自适应缩小。
          SizedBox(
            height: 112,
            width: double.infinity,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.bottomStart,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  AnimatedNumberText(
                    text: number,
                    style: tempStyle,
                    mode: mode,
                    reduceMotion: reduceMotion,
                    semanticsLabel: '温度 ${view.tempLabel}',
                  ),
                  if (unit.isNotEmpty)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                        start: 2,
                        bottom: 12,
                      ),
                      child: Text(unit, style: unitStyle),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: UiSpacing.xs),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: UiSpacing.md,
            runSpacing: UiSpacing.xs,
            children: <Widget>[
              Text(
                view.conditionLabel,
                style: theme.textTheme.titleLarge?.copyWith(
                  color: foreground.primary,
                  fontWeight: FontWeight.w600,
                  shadows: foreground.textShadow,
                ),
              ),
              Text(
                view.feelsLabel,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: foreground.secondary,
                  shadows: foreground.textShadow,
                ),
              ),
              Text(
                view.highLowLabel,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: foreground.secondary,
                  shadows: foreground.textShadow,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
