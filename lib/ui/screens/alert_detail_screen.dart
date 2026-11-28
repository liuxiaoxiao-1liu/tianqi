// 预警详情页（P3-7）：预警条只有标题，这里给全文与官方发布信息。
import 'package:intl/intl.dart';

import '../material.dart';
import '../strings.dart';
import '../theme/tokens.dart';
import '../theme/u03_contrast.dart';
import '../widgets/scene_page_scaffold.dart';
import '../widgets/surface.dart';
import '../../domain/models/weather_alert.dart';
import '../../domain/view/view_data.dart';

/// 单条预警的详情。
class AlertDetailScreen extends StatelessWidget {
  const AlertDetailScreen({required this.alert, super.key});

  final AlertView alert;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final background = AlertColors.colorFor(alert.colorKey);
    final onColor = pickForeground(background, minRatio: kContrastBody).color;

    return ScenePageScaffold(
      title: UiStrings.alertDetailTitle,
      surface: ScenePageSurface.paper,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          UiSpacing.lg,
          UiSpacing.lg,
          UiSpacing.lg,
          UiSpacing.xxl,
        ),
        children: <Widget>[
          // 1.5.0 无障碍：整块头部合成一个语义节点，读屏用户一次就能听到
          // 「红色预警 · 发布机构 · 标题」，而不是逐个碎片念。
          Semantics(
            label:
                '${_severityLabel(alert.severity)}预警'
                '${alert.source.isEmpty ? '' : '，发布机构 ${alert.source}'}'
                '，${alert.title}',
            container: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Wrap(
                  spacing: UiSpacing.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: UiSpacing.sm,
                        vertical: UiSpacing.xxs,
                      ),
                      decoration: BoxDecoration(
                        color: background,
                        borderRadius: BorderRadius.circular(UiRadius.pill),
                      ),
                      child: Text(
                        '${_severityLabel(alert.severity)}预警',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: onColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (alert.source.isNotEmpty)
                      Text(
                        '${UiStrings.alertSourcePrefix}：${alert.source}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: UiSpacing.md),
                SelectableText(
                  alert.title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: UiSpacing.sm),
                _MetaLine(
                  label: UiStrings.alertIssuedAt,
                  value: _time(alert.issuedAt),
                ),
                _MetaLine(
                  label: UiStrings.alertEffectiveUntil,
                  value: _time(alert.endAt == 0 ? null : alert.endAt),
                ),
                if (alert.eventCode.isNotEmpty)
                  _MetaLine(
                    label: UiStrings.alertEventCode,
                    value: alert.eventCode,
                  ),
              ],
            ),
          ),
          const SizedBox(height: UiSpacing.md),
          const Hairline(),
          const SizedBox(height: UiSpacing.md),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                UiStrings.alertContent,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: UiSpacing.sm),
              SelectableText(
                alert.description.trim().isEmpty
                    ? UiStrings.alertNoContent
                    : alert.description.trim(),
                style: theme.textTheme.bodyMedium?.copyWith(height: 1.7),
              ),
            ],
          ),
          const SizedBox(height: UiSpacing.md),
          const Hairline(),
          const SizedBox(height: UiSpacing.sm),
          Text(
            UiStrings.alertForwardNote,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  static String _time(int? epoch) {
    if (epoch == null || epoch <= 0) return UiStrings.dash;
    return DateFormat('yyyy-MM-dd HH:mm')
        .format(DateTime.fromMillisecondsSinceEpoch(epoch * 1000).toLocal());
  }

  static String _severityLabel(AlertSeverity severity) => switch (severity) {
    AlertSeverity.red => '红色',
    AlertSeverity.orange => '橙色',
    AlertSeverity.yellow => '黄色',
    AlertSeverity.blue => '蓝色',
  };
}

class _MetaLine extends StatelessWidget {
  const _MetaLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: UiSpacing.xxs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 76,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(child: Text(value, style: theme.textTheme.bodySmall)),
        ],
      ),
    );
  }
}
