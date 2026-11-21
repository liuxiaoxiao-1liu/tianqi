// 主屏区块：指标网格（W-05/W-11/W-12）。单项为「—」照常显示；U-06 控制列数与「更多」。
import '../material.dart';
import '../layout/u06_text_scale.dart';
import '../strings.dart';
import '../theme/tokens.dart';
import '../../domain/view/view_data.dart';
import 'glass_card.dart';

/// 指标网格。
class MetricsGrid extends StatefulWidget {
  const MetricsGrid({
    required this.metrics,
    required this.foreground,
    required this.policy,
    super.key,
  });

  final List<MetricView> metrics;
  final UiForeground foreground;
  final TextScalePolicy policy;

  static const Set<String> _primaryKeys = <String>{
    'humidity',
    'wind',
    'uv',
    'sunrise',
  };

  @override
  State<MetricsGrid> createState() => _MetricsGridState();
}

class _MetricsGridState extends State<MetricsGrid> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final primary = <MetricView>[];
    final secondary = <MetricView>[];
    for (final metric in widget.metrics) {
      if (MetricsGrid._primaryKeys.contains(metric.key)) {
        primary.add(metric);
      } else {
        secondary.add(metric);
      }
    }

    final showSecondary = !widget.policy.hideSecondaryMetrics || _expanded;
    final visible = <MetricView>[...primary, if (showSecondary) ...secondary];

    // 指标直接排在场景上：只靠文字阴影与留白分层，不再加面板。
    return GlassCard(
      variant: GlassVariant.plain,
      foreground: widget.foreground,
      padding: const EdgeInsets.all(UiSpacing.md),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final singleColumn = widget.policy.singleColumnMetrics;
          final width = constraints.maxWidth;
          // 卡片内边距会吃掉可用宽度；阈值按面板内宽重算，避免正常字号误判成单列。
          final itemWidth = singleColumn || width < 260
              ? width
              : (width - UiSpacing.sm) / 2;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Wrap(
                spacing: UiSpacing.sm,
                runSpacing: UiSpacing.sm,
                children: <Widget>[
                  for (final metric in visible)
                    SizedBox(
                      width: itemWidth,
                      child: _MetricTile(
                        metric: metric,
                        foreground: widget.foreground,
                      ),
                    ),
                ],
              ),
              if (widget.policy.hideSecondaryMetrics && secondary.isNotEmpty)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton(
                    onPressed: () => setState(() => _expanded = !_expanded),
                    style: TextButton.styleFrom(
                      foregroundColor: widget.foreground.primary,
                    ),
                    child: Text(
                      _expanded
                          ? UiStrings.fewerMetrics
                          : UiStrings.moreMetrics,
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({required this.metric, required this.foreground});

  final MetricView metric;
  final UiForeground foreground;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: metric.accessibilityLabel,
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.symmetric(
          horizontal: UiSpacing.md,
          vertical: UiSpacing.sm,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(
                  WeatherIcons.iconFor(metric.iconKey),
                  size: 14,
                  color: foreground.secondary,
                ),
                const SizedBox(width: UiSpacing.xs),
                Expanded(
                  child: Text(
                    metric.label,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: foreground.secondary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: UiSpacing.xs),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Expanded(
                  child: Text(
                    metric.value,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: foreground.primary,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (metric.trend != null)
                  Icon(
                    _trendIcon(metric.trend),
                    size: 14,
                    color: foreground.secondary,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static IconData _trendIcon(String? trend) => switch (trend) {
    '上升' => Icons.arrow_upward,
    '下降' => Icons.arrow_downward,
    '稳定' => Icons.remove,
    _ => Icons.remove,
  };
}
