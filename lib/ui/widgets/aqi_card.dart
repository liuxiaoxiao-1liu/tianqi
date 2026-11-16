// 主屏区块：空气质量卡（Q-01…Q-04）。view.aqi == null 时整卡隐藏。
// 颜色不单独承载信息：bandLabel 文字与颜色同时出现（E-05）。
// 默认只展示「AQI + 分档 + 首要污染物 + 建议」，污染物按需展开，避免整卡过高。
import '../material.dart';
import '../strings.dart';
import '../theme/tokens.dart';
import '../theme/u03_contrast.dart';
import '../../domain/view/view_data.dart';
import 'glass_card.dart';
import 'section_title.dart';

/// AQI 卡片：数值 + 分档 + 首要污染物 + 可展开的污染物 + 健康建议。
class AqiCard extends StatefulWidget {
  const AqiCard({required this.aqi, required this.foreground, super.key});

  final AqiView aqi;
  final UiForeground foreground;

  @override
  State<AqiCard> createState() => _AqiCardState();
}

class _AqiCardState extends State<AqiCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final aqi = widget.aqi;
    final foreground = widget.foreground;
    final bandColor = AqiColors.colorFor(aqi.colorKey);
    final bandForeground = pickForeground(bandColor, minRatio: kContrastBody);
    final windowLabel = aqi.isWindowShort
        ? UiStrings.aqiWindowShort
        : UiStrings.aqiWindow;
    final canExpand = aqi.items.isNotEmpty;
    final realtime = aqi.realtime;
    final trend = aqi.trend;

    return GlassCard(
      foreground: foreground,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SectionTitle(
            title: UiStrings.airQualityTitle,
            foreground: foreground,
            trailing: HintPill(text: windowLabel, foreground: foreground),
          ),
          const SizedBox(height: UiSpacing.md),
          Semantics(
            container: true,
            excludeSemantics: true,
            label:
                '${UiStrings.semanticsAqi}，${aqi.value}，${aqi.bandLabel}，'
                '${aqi.advice}'
                '${aqi.primaryLabel == null ? '' : '，首要污染物 ${aqi.primaryLabel}'}'
                '${realtime == null ? '' : '，${realtime.windowLabel} ${realtime.value}，${realtime.bandLabel}'}',
            child: Row(
              children: <Widget>[
                Container(
                  width: 6,
                  height: 48,
                  decoration: BoxDecoration(
                    color: bandColor,
                    borderRadius: BorderRadius.circular(UiRadius.pill),
                  ),
                ),
                const SizedBox(width: UiSpacing.md),
                Text(
                  aqi.value,
                  style: theme.textTheme.headlineLarge?.copyWith(
                    color: foreground.primary,
                    fontWeight: FontWeight.w700,
                    height: 1,
                  ),
                ),
                const SizedBox(width: UiSpacing.sm),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: UiSpacing.sm,
                          vertical: UiSpacing.xxs,
                        ),
                        decoration: BoxDecoration(
                          color: bandColor,
                          borderRadius: BorderRadius.circular(UiRadius.pill),
                        ),
                        child: Text(
                          aqi.bandLabel,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: bandForeground.color,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (aqi.primaryLabel != null) ...<Widget>[
                        const SizedBox(height: UiSpacing.xs),
                        Text(
                          '${UiStrings.primaryPollutant}：${aqi.primaryLabel}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: foreground.secondary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          // P1-3：可选的实时（当小时）口径第二行，与 24h 主口径并存而不是替换。
          if (realtime != null) ...<Widget>[
            const SizedBox(height: UiSpacing.xs),
            Row(
              children: <Widget>[
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: AqiColors.colorFor(realtime.colorKey),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: UiSpacing.xs),
                Text(
                  realtime.windowLabel,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: foreground.secondary,
                  ),
                ),
                const SizedBox(width: UiSpacing.xs),
                Text(
                  realtime.value,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: foreground.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: UiSpacing.xxs),
                Text(
                  realtime.bandLabel,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: foreground.secondary,
                  ),
                ),
              ],
            ),
          ],
          if (trend != null) ...<Widget>[
            const SizedBox(height: UiSpacing.sm),
            _AqiTrendStrip(trend: trend, foreground: foreground),
          ],
          const SizedBox(height: UiSpacing.sm),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(
                Icons.health_and_safety_outlined,
                size: 16,
                color: foreground.secondary,
              ),
              const SizedBox(width: UiSpacing.xs),
              Expanded(
                child: Text(
                  aqi.advice,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: foreground.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: UiSpacing.xs),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  aqi.isOfficial
                      ? UiStrings.aqiOfficial
                      : UiStrings.aqiSelfComputed,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: foreground.secondary,
                  ),
                ),
              ),
              if (canExpand)
                TextButton(
                  onPressed: () => setState(() => _expanded = !_expanded),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(
                      horizontal: UiSpacing.sm,
                    ),
                  ),
                  child: Text(
                    _expanded
                        ? UiStrings.aqiHidePollutants
                        : UiStrings.aqiShowPollutants,
                  ),
                ),
            ],
          ),
          AnimatedSize(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 180),
            alignment: Alignment.topCenter,
            child: _expanded && canExpand
                ? Padding(
                    padding: const EdgeInsets.only(top: UiSpacing.xs),
                    child: Wrap(
                      spacing: UiSpacing.lg,
                      runSpacing: UiSpacing.sm,
                      children: <Widget>[
                        for (final item in aqi.items)
                          SizedBox(
                            width: 92,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  item.label,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: foreground.secondary,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  item.value,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    color: foreground.primary,
                                    fontWeight: item.isPrimary
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                                  maxLines: 1,
                                ),
                                Text(
                                  item.concentrationLabel,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: foreground.secondary,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}


/// P2-5：未来 24 小时 AQI 柱状条 + 最好/最差时段。
///
/// 不上折线图：24 根柱子在小屏上比折线更易读，也不需要处理刻度与命中区域。
class _AqiTrendStrip extends StatelessWidget {
  const _AqiTrendStrip({required this.trend, required this.foreground});

  final AqiTrendView trend;
  final UiForeground foreground;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final points = trend.points;

    return Semantics(
      container: true,
      excludeSemantics: true,
      label:
          '${UiStrings.aqiTrendTitle}，'
          '${UiStrings.aqiTrendBest}${trend.bestLabel}，'
          '${UiStrings.aqiTrendWorst}${trend.worstLabel}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            UiStrings.aqiTrendTitle,
            style: theme.textTheme.labelSmall?.copyWith(
              color: foreground.secondary,
            ),
          ),
          const SizedBox(height: UiSpacing.xs),
          ClipRRect(
            borderRadius: BorderRadius.circular(UiRadius.sm),
            child: Row(
              children: <Widget>[
                for (final point in points)
                  Expanded(
                    child: Container(
                      height: 22,
                      color: AqiColors.colorFor(point.colorKey),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: UiSpacing.xs),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '${UiStrings.aqiTrendBest} ${trend.bestLabel}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: foreground.secondary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                '${UiStrings.aqiTrendWorst} ${trend.worstLabel}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: foreground.secondary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
