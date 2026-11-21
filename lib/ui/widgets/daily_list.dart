// 主屏区块：未来 7 天列表（W-08/W-12 + U-08 错峰动画 + U-06 字号策略）。
// 条数上限 `kMaxForecastDays`（=7，与套餐/缓存一致）。
// 每天的温度条用 rangeL/rangeR 画冷暖段，跨天可比。
import 'dart:math' as math;

import '../material.dart';
import '../layout/u06_text_scale.dart';
import '../motion/u08_stagger.dart';
import '../strings.dart';
import '../theme/tokens.dart';
import '../u05_budget.dart';
import '../../domain/view/view_data.dart';
import 'glass_card.dart';
import 'section_title.dart';

/// 7 天预报列表。默认展开今天，点按任意一天查看降水/紫外线/风速。
class DailyList extends StatefulWidget {
  const DailyList({
    required this.days,
    required this.foreground,
    required this.policy,
    super.key,
    this.reduceMotion = false,
  });

  final List<DayView> days;
  final UiForeground foreground;
  final TextScalePolicy policy;
  final bool reduceMotion;

  @override
  State<DailyList> createState() => _DailyListState();
}

class _DailyListState extends State<DailyList> {
  int? _expandedIndex = 0;

  @override
  Widget build(BuildContext context) {
    // 缓存里可能带昨天：从「今天」开始截取，避免列表首行是昨天。
    final todayIndex = widget.days.indexWhere((DayView d) => d.isToday);
    final source = todayIndex > 0 ? widget.days.skip(todayIndex) : widget.days;
    final visible = source.take(kMaxForecastDays).toList();
    if (visible.isEmpty) {
      return GlassCard(
        variant: GlassVariant.frosted,
        foreground: widget.foreground,
        child: InlineEmpty(foreground: widget.foreground),
      );
    }
    final expandedIndex =
        _expandedIndex != null && _expandedIndex! < visible.length
        ? _expandedIndex
        : null;

    return GlassCard(
      variant: GlassVariant.frosted,
      foreground: widget.foreground,
      padding: const EdgeInsets.symmetric(vertical: UiSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SectionTitle(
            title: UiStrings.dailyTitle(visible.length),
            foreground: widget.foreground,
            padding: const EdgeInsets.symmetric(horizontal: UiSpacing.lg),
          ),
          const SizedBox(height: UiSpacing.xs),
          // U-05：条数固定（7 天，由 kMaxForecastDays 决定），用 Column 比嵌套 ListView 更可控。
          for (var i = 0; i < visible.length; i++) ...<Widget>[
            if (i > 0)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: UiSpacing.lg),
                child: Container(
                  height: 1,
                  color: widget.foreground.dividerColor,
                ),
              ),
            StaggeredEntry(
              key: ValueKey<int>(visible[i].time),
              index: i,
              reduceMotion: widget.reduceMotion,
              child: _DayRow(
                day: visible[i],
                foreground: widget.foreground,
                policy: widget.policy,
                showProbability: !widget.policy.hideSecondaryMetrics,
                expanded: expandedIndex == i,
                reduceMotion: widget.reduceMotion,
                onTap: () => setState(
                  () => _expandedIndex = expandedIndex == i ? null : i,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _DayRow extends StatelessWidget {
  const _DayRow({
    required this.day,
    required this.foreground,
    required this.policy,
    required this.showProbability,
    required this.expanded,
    required this.reduceMotion,
    required this.onTap,
  });

  final DayView day;
  final UiForeground foreground;
  final TextScalePolicy policy;
  final bool showProbability;
  final bool expanded;
  final bool reduceMotion;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final labelStyle = theme.textTheme.labelMedium?.copyWith(
      color: foreground.primary,
    );
    final secondaryStyle = theme.textTheme.labelSmall?.copyWith(
      color: foreground.secondary,
    );

    // U-06：日期列与温度列按字号放大（1.8 倍封顶），同时按可用宽度封顶比例，
    // 保证 Row 永不溢出（大字号 + 窄屏时由 FittedBox/省略号兜底）。
    final columnFactor = math.max(1.0, math.min(policy.scale, 1.8));
    final details = <String>[
      if (day.probLabel != null)
        '${UiStrings.dailyProbability} ${day.probLabel}',
      if (day.uvLabel != null) '${UiStrings.dailyUv} ${day.uvLabel}',
      if (day.windLabel != null) '${UiStrings.dailyWind} ${day.windLabel}',
    ];

    return Semantics(
      container: true,
      button: true,
      excludeSemantics: true,
      hint: expanded ? UiStrings.dailyCollapseHint : UiStrings.dailyExpandHint,
      label:
          '${day.dayLabel} ${day.dateLabel}，最低 ${day.lowLabel}，'
          '最高 ${day.highLabel}'
          '${details.isEmpty ? '' : '，${details.join('，')}'}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(
            horizontal: UiSpacing.lg,
            vertical: UiSpacing.xs,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  final available = constraints.maxWidth;
                  final labelColumnWidth = math.min(
                    52 * columnFactor,
                    available * 0.20,
                  );
                  final tempColumnWidth = math.min(
                    92 * columnFactor,
                    available * 0.32,
                  );
                  final probColumnWidth = math.min(
                    34 * columnFactor,
                    available * 0.12,
                  );
                  return Row(
                    children: <Widget>[
                      SizedBox(
                        width: labelColumnWidth,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              day.dayLabel,
                              style: labelStyle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              day.dateLabel,
                              style: secondaryStyle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        WeatherIcons.iconFor(day.iconKey),
                        size: 20,
                        color: foreground.primary,
                      ),
                      const SizedBox(width: UiSpacing.sm),
                      if (showProbability && day.probLabel != null)
                        SizedBox(
                          width: probColumnWidth,
                          child: Text(
                            day.probLabel!,
                            style: secondaryStyle,
                            maxLines: 1,
                            textAlign: TextAlign.center,
                          ),
                        )
                      else
                        const SizedBox(width: UiSpacing.xs),
                      Expanded(
                        child: _RangeBar(
                          low: day.rangeL,
                          high: day.rangeR,
                          trackColor: foreground.dividerColor,
                        ),
                      ),
                      const SizedBox(width: UiSpacing.sm),
                      SizedBox(
                        width: tempColumnWidth,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerEnd,
                          child: Text.rich(
                            // 与主屏大温度、通知、小组件、分享卡统一：最高在前、最低在后。
                            TextSpan(
                              children: <TextSpan>[
                                TextSpan(
                                  text: day.highLabel,
                                  style: labelStyle,
                                ),
                                // 分隔符必须显式给样式，否则回落到 DefaultTextStyle
                                // （深色主题下是深色），看起来像两个数字断开。
                                TextSpan(
                                  text: ' / ',
                                  style: labelStyle?.copyWith(
                                    color: foreground.secondary,
                                  ),
                                ),
                                TextSpan(
                                  text: day.lowLabel,
                                  style: labelStyle?.copyWith(
                                    color: foreground.secondary,
                                  ),
                                ),
                              ],
                            ),
                            maxLines: 1,
                          ),
                        ),
                      ),
                      const SizedBox(width: UiSpacing.xxs),
                      AnimatedRotation(
                        turns: expanded ? 0.5 : 0,
                        duration: reduceMotion
                            ? Duration.zero
                            : const Duration(milliseconds: 160),
                        child: Icon(
                          Icons.expand_more,
                          size: 18,
                          color: foreground.secondary,
                        ),
                      ),
                    ],
                  );
                },
              ),
              AnimatedSize(
                duration: reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                alignment: Alignment.topCenter,
                child: expanded
                    ? Padding(
                        padding: const EdgeInsets.only(top: UiSpacing.xs),
                        child: _DayDetails(day: day, foreground: foreground),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 7 天详情：降水概率 / 紫外线 / 最大风速，缺失项显示「—」。
class _DayDetails extends StatelessWidget {
  const _DayDetails({required this.day, required this.foreground});

  final DayView day;
  final UiForeground foreground;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = <({String label, String value})>[
      (label: UiStrings.dailyProbability, value: day.probLabel ?? '—'),
      (label: UiStrings.dailyUv, value: day.uvLabel ?? '—'),
      (label: UiStrings.dailyWind, value: day.windLabel ?? '—'),
    ];
    return Wrap(
      spacing: UiSpacing.lg,
      runSpacing: UiSpacing.xs,
      children: <Widget>[
        for (final item in items)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                item.label,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: foreground.secondary,
                ),
              ),
              Text(
                item.value,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: foreground.primary,
                ),
              ),
            ],
          ),
      ],
    );
  }
}

/// W-08：低温到高温的冷暖渐变段。
class _RangeBar extends StatelessWidget {
  const _RangeBar({
    required this.low,
    required this.high,
    required this.trackColor,
  });

  final double low;
  final double high;
  final Color trackColor;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final width = constraints.maxWidth;
        final l = low.clamp(0.0, 1.0).toDouble();
        final r = high.clamp(0.0, 1.0).toDouble();
        final leftRatio = math.min(l, r);
        final rightRatio = math.max(l, r);
        final segmentWidth = math.max((rightRatio - leftRatio) * width, 6.0);
        final left = (leftRatio * width).clamp(
          0.0,
          math.max(width - segmentWidth, 0.0).toDouble(),
        );

        return SizedBox(
          height: 8,
          child: Stack(
            children: <Widget>[
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: trackColor,
                    borderRadius: BorderRadius.circular(UiRadius.pill),
                  ),
                ),
              ),
              Positioned(
                left: left,
                width: segmentWidth,
                top: 0,
                bottom: 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: <Color>[kRangeCool, kRangeWarm],
                    ),
                    borderRadius: BorderRadius.circular(UiRadius.pill),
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
