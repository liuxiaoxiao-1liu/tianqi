// 主屏区块：预警条（S-07）。无预警整条不渲染、不占位；有预警置顶。
import '../material.dart';
import '../strings.dart';
import '../theme/tokens.dart';
import '../theme/u03_contrast.dart';
import '../../domain/models/weather_alert.dart';
import '../../domain/view/view_data.dart';
import '../screens/alert_detail_screen.dart';

/// 多条预警：最多展示 3 条，剩余数量用角标提示。
class AlertList extends StatelessWidget {
  const AlertList({
    required this.alerts,
    required this.foreground,
    super.key,
    this.maxVisible = 3,
  });

  final List<AlertView> alerts;
  final UiForeground foreground;
  final int maxVisible;

  @override
  Widget build(BuildContext context) {
    final visible = alerts.take(maxVisible).toList();
    final overflow = alerts.length - visible.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (var i = 0; i < visible.length; i++)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : UiSpacing.xs),
            child: AlertBanner(alert: visible[i]),
          ),
        if (overflow > 0)
          Padding(
            padding: const EdgeInsets.only(top: UiSpacing.xs),
            child: Text(
              '+$overflow 条预警未显示',
              style: Theme.of(context).textTheme.labelSmall
                  ?.copyWith(color: foreground.primary),
            ),
          ),
      ],
    );
  }
}

/// 生效中的预警条。颜色不单独承载信息：标题与严重级文字同时出现（E-05）。
class AlertBanner extends StatelessWidget {
  const AlertBanner({required this.alert, super.key, this.overflow = 0});

  final AlertView alert;
  final int overflow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final background = AlertColors.colorFor(alert.colorKey);
    final choice = pickForeground(background, minRatio: kContrastBody);
    final onColor = choice.color;

    return Semantics(
      container: true,
      button: true,
      excludeSemantics: true,
      label:
          '${alert.title}，${_severityLabel(alert.severity)}预警，'
          '${alert.source.isEmpty ? '' : '发布机构 ${alert.source}'}',
      onTap: () => _openDetail(context),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _openDetail(context),
        child: Container(
        constraints: const BoxConstraints(minHeight: kMinTouchTarget),
        padding: const EdgeInsets.symmetric(
          horizontal: UiSpacing.md,
          vertical: UiSpacing.sm,
        ),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(UiRadius.md),
        ),
        child: Row(
          children: <Widget>[
            Icon(Icons.warning, size: 18, color: onColor),
            const SizedBox(width: UiSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  // E-05 第 7 条：颜色不单独承载信息。只靠底色分「红/橙/黄」，
                  // 红绿色盲（男性约 8%）看不出差别，所以严重级必须有可见文字。
                  Text(
                    '${_severityLabel(alert.severity)}预警',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: onColor,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    alert.title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: onColor,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (alert.source.isNotEmpty)
                    Text(
                      '${UiStrings.alertSourcePrefix}：${alert.source}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: onColor.withValues(alpha: 0.9),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
            if (overflow > 0)
              Container(
                margin: const EdgeInsetsDirectional.only(start: UiSpacing.sm),
                padding: const EdgeInsets.symmetric(
                  horizontal: UiSpacing.sm,
                  vertical: UiSpacing.xxs,
                ),
                decoration: BoxDecoration(
                  color: onColor.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(UiRadius.pill),
                ),
                child: Text(
                  '+$overflow',
                  style: theme.textTheme.labelSmall?.copyWith(color: onColor),
                ),
              ),
          ],
        ),
        ),
      ),
    );
  }

  void _openDetail(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AlertDetailScreen(alert: alert),
      ),
    );
  }

  static String _severityLabel(AlertSeverity severity) => switch (severity) {
    AlertSeverity.red => '红色',
    AlertSeverity.orange => '橙色',
    AlertSeverity.yellow => '黄色',
    AlertSeverity.blue => '蓝色',
  };
}
