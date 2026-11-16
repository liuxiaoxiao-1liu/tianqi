// 合规区块（§5.3）：数据源逐源署名 + 隐私说明。设置页与关于页共用。
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../material.dart';
import '../strings.dart';
import '../theme/tokens.dart';
import '../../data/api/qweather_config.dart';
import '../../state/providers.dart';
import '../screens/privacy_screen.dart';

/// 数据来源：和风天气（唯一数据源），按《注明来源》条款署名。
class DataSourceSection extends ConsumerWidget {
  const DataSourceSection({super.key, this.showTitle = true});

  /// 设置页的外层卡片已给出「数据来源」标题，这里不重复渲染。
  final bool showTitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final configured = ref.watch(qweatherApiProvider) != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (showTitle) ...<Widget>[
          Text(
            UiStrings.dataSourceSection,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: UiSpacing.sm),
        ],
        Text(
          '${UiStrings.sourceCurrentPrefix}：${UiStrings.sourceQWeather}（天气 · 空气质量 · 预警 · 分钟级 · 城市搜索）',
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: UiSpacing.xs),
        Text(QWeatherConfig.attribution, style: theme.textTheme.bodyMedium),
        const SizedBox(height: UiSpacing.xs),
        _CopyableLink(
          label: UiStrings.sourceQWeather,
          url: QWeatherConfig.homepage,
        ),
        if (!configured) ...<Widget>[
          const SizedBox(height: UiSpacing.xs),
          Text(
            UiStrings.sourceMissingConfig,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ],
        const SizedBox(height: UiSpacing.sm),
        Text(
          UiStrings.sourceNote,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// 隐私说明。
class PrivacySection extends StatelessWidget {
  const PrivacySection({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          UiStrings.privacySection,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: UiSpacing.sm),
        Text(UiStrings.privacyBody, style: theme.textTheme.bodyMedium),
        const SizedBox(height: UiSpacing.xs),
        Text(
          UiStrings.permissionNote,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// 隐私政策入口（P0-3）：设置页/关于页都从这里进独立页面。
class PrivacyEntryTile extends StatelessWidget {
  const PrivacyEntryTile({super.key, this.subtitle = UiStrings.privacyMore});

  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      minTileHeight: kMinTouchTarget,
      leading: const Icon(Icons.privacy_tip_outlined),
      title: const Text(UiStrings.privacyPolicyTitle),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const PrivacyScreen()),
      ),
    );
  }
}

/// 无 url_launcher 依赖：点击链接文本即可复制（方便用户自行打开）。
class _CopyableLink extends StatelessWidget {
  const _CopyableLink({required this.label, required this.url});

  final String label;
  final String url;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: () {
        _copyToClipboard(url);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${UiStrings.copyLinkSuccess}：$url')),
        );
      },
      borderRadius: BorderRadius.circular(UiRadius.sm),
      child: Container(
        constraints: const BoxConstraints(minHeight: kMinTouchTarget),
        alignment: AlignmentDirectional.centerStart,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.open_in_new, size: 14, color: theme.colorScheme.primary),
            const SizedBox(width: UiSpacing.xs),
            Flexible(
              child: Text(
                '$label  $url',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static void _copyToClipboard(String text) {
    // 延迟到下一帧再触碰平台剪贴板，避免在 build 流程里做 I/O。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Clipboard.setData(ClipboardData(text: text));
    });
  }
}
