// 主屏区块：逐小时横滑（W-06/W-07/W-15 + U-01 温度曲线）。
// 曲线穿过每个小时点；数据不足时显示「预报缺段」。
import 'dart:math' as math;

import '../material.dart';
import '../paint/curve_painter.dart';
import '../motion/u04_transition.dart';
import '../strings.dart';
import '../theme/tokens.dart';
import '../u05_budget.dart';
import '../layout/u06_text_scale.dart';
import '../../domain/view/view_data.dart';
import 'glass_card.dart';
import 'section_title.dart';

/// 逐小时条：横向滚动，24 个点；曲线用 U-01 自绘。
class HourlyStrip extends StatelessWidget {
  const HourlyStrip({
    required this.view,
    required this.foreground,
    required this.policy,
    super.key,
  });

  final ViewData view;
  final UiForeground foreground;
  final TextScalePolicy policy;

  static const double _headerHeight = 72;
  static const double _probHeight = 20;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hours = view.hours;
    final curveHeight = 64 * policy.curveHeightFactor;

    // U-06：表头/概率行按字号放大（固定高度会把字切掉）；标签密度按档位降低，
    // 避免相邻小时的温度标签互相叠在一起。
    final scaleFactor = math.max(1.0, math.min(policy.scale, 2.0));
    final headerHeight = _headerHeight + (scaleFactor - 1) * 40;
    final probHeight = _probHeight + (scaleFactor - 1) * 16;
    final labelStep = switch (policy.bucket) {
      TextScaleBucket.normal => 1,
      TextScaleBucket.compact => 2,
      TextScaleBucket.singleColumn => 3,
    };

    if (hours.isEmpty) {
      return GlassCard(
        variant: GlassVariant.frosted,
        foreground: foreground,
        child: InlineEmpty(foreground: foreground),
      );
    }

    final width = hours.length * kHourCellWidth;
    final points = _buildCurvePoints(
      view.curve,
      hours.length,
      width,
      curveHeight,
    );
    final totalHeight = headerHeight + curveHeight + probHeight;

    // 峰值/谷值：只标第一个最高点与最低点；全天恒温时不标，避免噪音。
    int? peakIndex;
    int? valleyIndex;
    double? maxTemp;
    double? minTemp;
    for (var i = 0; i < hours.length; i++) {
      final value = NumericLabel.parse(hours[i].tempLabel)?.value;
      if (value == null) continue;
      if (maxTemp == null || value > maxTemp) {
        maxTemp = value;
        peakIndex = i;
      }
      if (minTemp == null || value < minTemp) {
        minTemp = value;
        valleyIndex = i;
      }
    }
    final showExtremes =
        maxTemp != null && minTemp != null && maxTemp != minTemp;

    return GlassCard(
      variant: GlassVariant.plain,
      foreground: foreground,
      padding: const EdgeInsets.symmetric(vertical: UiSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SectionTitle(
            title: UiStrings.hourlyTitle,
            foreground: foreground,
            padding: const EdgeInsets.symmetric(horizontal: UiSpacing.md),
            trailing: view.hourlyShort
                ? HintPill(
                    text: UiStrings.forecastMissing,
                    foreground: foreground,
                  )
                : null,
          ),
          const SizedBox(height: UiSpacing.sm),
          // U-05：横向滚动只建固定 24 个单元格，量级可控；曲线用 RepaintBoundary 隔离。
          SizedBox(
            height: totalHeight,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: width,
                height: totalHeight,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: <Widget>[
                    // 6% 极浅墨带：只托住曲线与概率，不把整个区块做成卡片。
                    Positioned(
                      left: 0,
                      right: 0,
                      top: headerHeight - UiSpacing.xs,
                      height: curveHeight + probHeight + UiSpacing.sm,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: foreground.rowTint,
                          borderRadius: BorderRadius.circular(UiRadius.md),
                        ),
                      ),
                    ),
                    if (points.length >= 2)
                      Positioned(
                        left: 0,
                        top: headerHeight,
                        width: width,
                        height: curveHeight,
                        child: RepaintBoundary(
                          child: CustomPaint(
                            painter: TemperatureCurvePainter(
                              points: points,
                              lineColor: foreground.primary.withValues(
                                alpha: 0.8,
                              ),
                              fillColor: foreground.primary.withValues(
                                alpha: 0.22,
                              ),
                              dotColor: foreground.primary.withValues(
                                alpha: 0.9,
                              ),
                            ),
                          ),
                        ),
                      ),
                    for (var i = 0; i < hours.length; i++)
                      Positioned(
                        left: i * kHourCellWidth,
                        top: 0,
                        width: kHourCellWidth,
                        child: Semantics(
                          container: true,
                          excludeSemantics: true,
                          label: _hourSemantics(hours[i]),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              SizedBox(
                                height: 18 * scaleFactor,
                                child: Text(
                                  hours[i].hourLabel,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: hours[i].isNow
                                        ? foreground.primary
                                        : foreground.secondary,
                                    fontWeight: hours[i].isNow
                                        ? FontWeight.w700
                                        : FontWeight.w400,
                                  ),
                                  maxLines: 1,
                                ),
                              ),
                              const SizedBox(height: UiSpacing.xs),
                              // 温度放在表头，曲线只负责走势，不再被标签切断。
                              SizedBox(
                                height: 20 * scaleFactor,
                                child:
                                    i % labelStep == 0 ||
                                        hours[i].isNow ||
                                        (showExtremes &&
                                            (i == peakIndex ||
                                                i == valleyIndex))
                                    ? FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: _HourTempLabel(
                                          hour: hours[i],
                                          foreground: foreground,
                                          isPeak:
                                              showExtremes && i == peakIndex,
                                          isValley:
                                              showExtremes && i == valleyIndex,
                                        ),
                                      )
                                    : const SizedBox.shrink(),
                              ),
                              const SizedBox(height: UiSpacing.xs),
                              Icon(
                                WeatherIcons.iconFor(hours[i].iconKey),
                                size: 20,
                                color: foreground.primary,
                              ),
                            ],
                          ),
                        ),
                      ),
                    for (var i = 0; i < hours.length; i++)
                      Positioned(
                        left: i * kHourCellWidth,
                        top: headerHeight + curveHeight,
                        width: kHourCellWidth,
                        height: probHeight,
                        child: Center(
                          child: Text(
                            hours[i].probLabel ?? '',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: foreground.secondary,
                            ),
                            maxLines: 1,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static String _hourSemantics(HourView hour) {
    final prob = hour.probLabel == null
        ? ''
        : '，${UiStrings.precipProbabilitySemantics} ${hour.probLabel}';
    return '${hour.hourLabel}，${hour.tempLabel}$prob';
  }

  static List<Offset> _buildCurvePoints(
    List<({double x, double y})> curve,
    int hourCount,
    double width,
    double curveHeight,
  ) {
    if (curve.length < 2) return const <Offset>[];
    final n = math.min(curve.length, hourCount);
    final points = <Offset>[];
    for (var i = 0; i < n; i++) {
      final x = curve.length == hourCount
          ? i * kHourCellWidth + kHourCellWidth / 2
          : curve[i].x * width;
      final y = 12 + curve[i].y.clamp(0.0, 1.0).toDouble() * (curveHeight - 24);
      points.add(Offset(x, y));
    }
    return points;
  }
}

/// 表头温度：峰值/谷值加箭头与颜色，读屏由整列语义统一描述。
class _HourTempLabel extends StatelessWidget {
  const _HourTempLabel({
    required this.hour,
    required this.foreground,
    required this.isPeak,
    required this.isValley,
  });

  final HourView hour;
  final UiForeground foreground;
  final bool isPeak;
  final bool isValley;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final Color textColor;
    if (isPeak) {
      textColor = foreground.onLight
          ? const Color(0xFFB45309)
          : const Color(0xFFFBBF24);
    } else if (isValley) {
      textColor = foreground.onLight
          ? const Color(0xFF1D4ED8)
          : const Color(0xFF93C5FD);
    } else {
      textColor = foreground.primary;
    }
    final label = isPeak
        ? '↑${hour.tempLabel}'
        : isValley
        ? '↓${hour.tempLabel}'
        : hour.tempLabel;

    return Text(
      label,
      style: theme.textTheme.labelLarge?.copyWith(
        color: textColor,
        fontWeight: isPeak || isValley ? FontWeight.w700 : FontWeight.w600,
      ),
      maxLines: 1,
    );
  }
}
