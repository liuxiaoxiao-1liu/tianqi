// 分享卡片（P2-6）：一张能直接发给朋友的图。
//
// 硬约束：**不含坐标**（隐私承诺「坐标只在本机」不能靠分享图破功）。
// 视觉与主屏同一套写实场景：章节 × 昼夜决定整图背景，U-03 决定前景明暗，
// 信息层用半透明玻璃条托底。卡片本身仍是不透明的导出图，保证在聊天窗口里可读。
import '../material.dart';
import '../scene/scene_types.dart';
import '../strings.dart';
import '../theme/tokens.dart';
import '../u05_budget.dart';
import '../../domain/view/view_data.dart';
import '../../domain/weather/w03_theme_tokens.dart';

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

  /// 与主屏一致的天气渐变（U-02），同时是场景素材缺失时的兜底背景。
  final List<Color> colors;

  static const double width = 360;
  static const double height = 480;
  static const double radius = 24;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bool night = !view.isDay;
    final SceneChapter chapter = sceneChapterOf(view.kind);
    // 只用到章节与昼夜：风/湿度等参数仅用于主屏的动画叠加层。
    final SceneInput scene = SceneInput(
      chapter: chapter,
      night: night,
      windKmh: 0,
      windDirDeg: 0,
      rainIntensity: 0,
      rhPct: 0,
    );
    final SceneInk ink = decideSceneInk(input: scene, fallbackGradient: colors);
    final UiForeground foreground = UiForeground.fromScene(
      darkInk: ink.darkInk,
    );
    // 用实况天气类型取图标，而不是逐小时列表的第一项（夜里第一项可能已经是明天）。
    final String iconKey = kThemeTokens[view.kind]?.iconKey ?? 'unknown';

    return SizedBox(
      width: width,
      height: height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            // 兜底渐变：素材解码失败时也不会出现白底。
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: colors,
                ),
              ),
            ),
            Image.asset(
              scenePathFor(chapter, night),
              fit: BoxFit.cover,
              alignment: Alignment.topCenter,
              filterQuality: FilterQuality.medium,
              errorBuilder: (BuildContext _, Object _, StackTrace? _) =>
                  const SizedBox.shrink(),
            ),
            // 没有夜景素材的章节（目前只有多云）沿用主屏的压暗偏蓝。
            if (scene.nightDim > 0)
              ColoredBox(
                color: kSceneNightDimColor.withValues(alpha: scene.nightDim),
              ),
            _PhotoScrim(
              foreground: foreground,
              topOpacity: ink.bandScrimOpacity,
            ),
            Padding(
              padding: const EdgeInsets.all(UiSpacing.xl),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _Header(view: view, foreground: foreground, iconKey: iconKey),
                  const Spacer(flex: 2),
                  _CityLine(view: view, foreground: foreground),
                  const SizedBox(height: UiSpacing.xs),
                  _TemperatureLine(view: view, foreground: foreground),
                  const SizedBox(height: UiSpacing.lg),
                  _MetricStrip(view: view, foreground: foreground),
                  if (view.advice.isNotEmpty) ...<Widget>[
                    const SizedBox(height: UiSpacing.md),
                    _AdviceLine(
                      text: view.advice.first,
                      foreground: foreground,
                    ),
                  ],
                  const Spacer(flex: 3),
                  if (view.days.isNotEmpty)
                    _ForecastPanel(
                      days: view.days.take(3).toList(),
                      foreground: foreground,
                    ),
                  const SizedBox(height: UiSpacing.md),
                  Text(
                    UiStrings.shareCardFooter,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: foreground.secondary,
                      fontSize: 9,
                      height: 1.5,
                      shadows: foreground.textShadow,
                    ),
                  ),
                ],
              ),
            ),
            IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(radius),
                  border: Border.all(color: foreground.borderColor),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 照片遮罩：顶部按 U-03 的决策托住标题，底部压深托住预报与署名。
class _PhotoScrim extends StatelessWidget {
  const _PhotoScrim({required this.foreground, required this.topOpacity});

  final UiForeground foreground;
  final double topOpacity;

  @override
  Widget build(BuildContext context) {
    final Color scrim = foreground.onLight ? Colors.white : Colors.black;
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const <double>[0, 0.55],
                colors: <Color>[
                  scrim.withValues(alpha: topOpacity),
                  scrim.withValues(alpha: 0),
                ],
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const <double>[0.5, 1],
                colors: <Color>[
                  scrim.withValues(alpha: 0),
                  scrim.withValues(alpha: foreground.onLight ? 0.32 : 0.58),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.view,
    required this.foreground,
    required this.iconKey,
  });

  final ViewData view;
  final UiForeground foreground;
  final String iconKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // 晴夜用月牙，避免在星空背景上放一个太阳。
    final bool clearNight =
        !view.isDay && (iconKey == 'clear' || iconKey == 'mostly_clear');
    return Row(
      children: <Widget>[
        Icon(
          clearNight ? Icons.nightlight_round : WeatherIcons.iconFor(iconKey),
          size: 16,
          color: foreground.primary,
        ),
        const SizedBox(width: UiSpacing.xs),
        Text(
          UiStrings.appTitle,
          style: theme.textTheme.titleSmall?.copyWith(
            color: foreground.primary,
            fontSize: 12,
            fontWeight: FontWeight.w600,
            letterSpacing: 1.2,
            shadows: foreground.textShadow,
          ),
        ),
        const Spacer(),
        Text(
          view.updatedLabel,
          style: theme.textTheme.labelSmall?.copyWith(
            color: foreground.secondary,
            fontSize: 10,
            shadows: foreground.textShadow,
          ),
        ),
      ],
    );
  }
}

class _CityLine extends StatelessWidget {
  const _CityLine({required this.view, required this.foreground});

  final ViewData view;
  final UiForeground foreground;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: <Widget>[
        Icon(Icons.place_outlined, size: 14, color: foreground.secondary),
        const SizedBox(width: 2),
        Flexible(
          child: Text(
            view.cityName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelLarge?.copyWith(
              color: foreground.primary,
              fontSize: 13,
              fontWeight: FontWeight.w600,
              letterSpacing: 1.2,
              shadows: foreground.textShadow,
            ),
          ),
        ),
      ],
    );
  }
}

class _TemperatureLine extends StatelessWidget {
  const _TemperatureLine({required this.view, required this.foreground});

  final ViewData view;
  final UiForeground foreground;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // 数字与单位分开排版：与主屏的「天气头版」同一套层级。
    final RegExpMatch? match = RegExp(r'^(-?\d+(?:\.\d+)?)(.*)$')
        .firstMatch(view.tempLabel);
    final String number = match?.group(1) ?? view.tempLabel;
    final String unit = match?.group(2) ?? '';

    return SizedBox(
      width: double.infinity,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: <Widget>[
            Text(
              number,
              style: theme.textTheme.displayLarge?.copyWith(
                color: foreground.primary,
                fontSize: 92,
                height: 0.9,
                fontWeight: FontWeight.w200,
                letterSpacing: -4,
                shadows: foreground.strongTextShadow,
              ),
            ),
            if (unit.isNotEmpty)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 2, bottom: 14),
                child: Text(
                  unit,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: foreground.primary.withValues(alpha: 0.86),
                    fontSize: 30,
                    height: 1,
                    fontWeight: FontWeight.w400,
                    shadows: foreground.textShadow,
                  ),
                ),
              ),
            const SizedBox(width: UiSpacing.md),
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                view.conditionLabel,
                maxLines: 1,
                style: theme.textTheme.titleLarge?.copyWith(
                  color: foreground.primary,
                  fontSize: 20,
                  fontWeight: FontWeight.w500,
                  shadows: foreground.textShadow,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 体感 / 高低温 / AQI 排成一条玻璃信息条。
class _MetricStrip extends StatelessWidget {
  const _MetricStrip({required this.view, required this.foreground});

  final ViewData view;
  final UiForeground foreground;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final AqiView? aqi = view.aqi;
    // 高低温已经在下方三日预报里，信息条换成体感 + 湿度，避免同一张卡片重复。
    String? humidity;
    for (final MetricView metric in view.metrics) {
      if (metric.key == 'humidity') {
        humidity = '${metric.label} ${metric.value}';
        break;
      }
    }
    final TextStyle? itemStyle = theme.textTheme.bodySmall?.copyWith(
      color: foreground.primary,
      fontSize: 11,
      height: 1.2,
      shadows: foreground.textShadow,
    );

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: UiSpacing.md,
        vertical: 10,
      ),
      decoration: BoxDecoration(
        color: foreground.cardStrongColor,
        borderRadius: BorderRadius.circular(UiRadius.md),
        border: Border.all(color: foreground.borderColor, width: 0.8),
      ),
      child: Row(
        children: <Widget>[
          Expanded(child: Text(view.feelsLabel, style: itemStyle, maxLines: 1)),
          if (humidity != null) ...<Widget>[
            _StripDivider(color: foreground.dividerColor),
            Expanded(
              child: Text(
                humidity,
                style: itemStyle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
          if (aqi != null) ...<Widget>[
            _StripDivider(color: foreground.dividerColor),
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: AqiColors.colorFor(aqi.colorKey),
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 5),
            Text(
              'AQI ${aqi.value}',
              style: itemStyle?.copyWith(fontWeight: FontWeight.w600),
              maxLines: 1,
            ),
            const SizedBox(width: 3),
            Text(
              aqi.bandLabel,
              style: itemStyle?.copyWith(color: foreground.secondary),
              maxLines: 1,
            ),
          ],
        ],
      ),
    );
  }
}

class _StripDivider extends StatelessWidget {
  const _StripDivider({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 16,
      margin: const EdgeInsets.symmetric(horizontal: UiSpacing.sm),
      color: color,
    );
  }
}

class _AdviceLine extends StatelessWidget {
  const _AdviceLine({required this.text, required this.foreground});

  final String text;
  final UiForeground foreground;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(
            Icons.tips_and_updates_outlined,
            size: 15,
            color: foreground.secondary,
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: foreground.primary,
              fontSize: 12,
              height: 1.45,
              shadows: foreground.textShadow,
            ),
          ),
        ),
      ],
    );
  }
}

/// 三日迷你预报：日期 / 图标 / 高低温 / 归一化温度条。
class _ForecastPanel extends StatelessWidget {
  const _ForecastPanel({required this.days, required this.foreground});

  final List<DayView> days;
  final UiForeground foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(
        UiSpacing.md,
        UiSpacing.md,
        UiSpacing.md,
        10,
      ),
      decoration: BoxDecoration(
        color: foreground.cardStrongColor,
        borderRadius: BorderRadius.circular(UiRadius.md),
        border: Border.all(color: foreground.borderColor, width: 0.8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          for (var i = 0; i < days.length; i++) ...<Widget>[
            if (i > 0)
              Container(
                width: 1,
                height: 62,
                margin: const EdgeInsets.symmetric(horizontal: 10),
                color: foreground.dividerColor,
              ),
            Expanded(
              child: _DayColumn(day: days[i], foreground: foreground),
            ),
          ],
        ],
      ),
    );
  }
}

class _DayColumn extends StatelessWidget {
  const _DayColumn({required this.day, required this.foreground});

  final DayView day;
  final UiForeground foreground;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          day.dayLabel,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelSmall?.copyWith(
            color: foreground.secondary,
            fontSize: 10,
            shadows: foreground.textShadow,
          ),
        ),
        const SizedBox(height: 6),
        Icon(
          WeatherIcons.iconFor(day.iconKey),
          size: 18,
          color: foreground.primary,
        ),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            '${day.highLabel} / ${day.lowLabel}',
            maxLines: 1,
            style: theme.textTheme.labelMedium?.copyWith(
              color: foreground.primary,
              fontSize: 10,
              fontWeight: FontWeight.w600,
              shadows: foreground.textShadow,
            ),
          ),
        ),
        const SizedBox(height: 7),
        _RangeBar(
          rangeL: day.rangeL,
          rangeR: day.rangeR,
          foreground: foreground,
        ),
      ],
    );
  }
}

class _RangeBar extends StatelessWidget {
  const _RangeBar({
    required this.rangeL,
    required this.rangeR,
    required this.foreground,
  });

  final double rangeL;
  final double rangeR;
  final UiForeground foreground;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double full = constraints.maxWidth;
        final double start = (rangeL.clamp(0.0, 1.0) * full).clamp(0.0, full);
        final double end = (rangeR.clamp(0.0, 1.0) * full).clamp(0.0, full);
        final double width = (end - start).clamp(3.0, full);
        return SizedBox(
          height: 3,
          child: Stack(
            children: <Widget>[
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: foreground.dividerColor,
                    borderRadius: BorderRadius.circular(UiRadius.pill),
                  ),
                ),
              ),
              Positioned(
                left: start,
                top: 0,
                bottom: 0,
                width: width,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(UiRadius.pill),
                    gradient: const LinearGradient(
                      colors: <Color>[kRangeCool, kRangeWarm],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
