// 设置页（§4.4）：单位、刷新间隔、减少动效与写实背景、每日通知、桌面小组件、逐源署名与隐私。
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../material.dart';
import '../strings.dart';
import '../theme/tokens.dart';
import '../../core/units.dart';
import '../../state/notification_notifier.dart';
import '../../state/providers.dart';
import 'about_screen.dart';
import '../widgets/legal_sections.dart';
import '../widgets/scene_page_scaffold.dart';
import '../widgets/surface.dart';

/// state 层的通知错误原因 → 用户可见文案（ui 层负责映射，避免 state 依赖 ui）。
String _notificationErrorText(NotificationError? error) => switch (error) {
  NotificationError.permissionDenied => UiStrings.notificationPermissionDenied,
  // 初始化失败等没有具体原因的情况，也提示去系统设置检查通知权限。
  null => UiStrings.notificationPermissionDenied,
};

/// P2-3：请求把小组件钉到桌面；不支持时给出「长按空白处」的手动路径。
Future<void> _requestPin(
  BuildContext context,
  WidgetRef ref, {
  required bool wide,
}) async {
  final bool ok = await ref
      .read(homeWidgetServiceProvider)
      .requestPin(wide: wide);
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        ok ? UiStrings.widgetPinRequested : UiStrings.widgetPinUnsupported,
      ),
    ),
  );
}

/// 设置页。
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final notification = ref.watch(notificationProvider);
    final theme = Theme.of(context);

    return ScenePageScaffold(
      title: UiStrings.settingsTitle,
      surface: ScenePageSurface.veil,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          UiSpacing.lg,
          UiSpacing.sm,
          UiSpacing.lg,
          UiSpacing.xxl,
        ),
        children: <Widget>[
          _SettingsSection(
            title: UiStrings.unitsSection,
            children: <Widget>[
              _ChoiceChips<TempUnit>(
                label: UiStrings.temperatureUnit,
                options: const <({String label, TempUnit value})>[
                  (label: '°C', value: TempUnit.celsius),
                  (label: '°F', value: TempUnit.fahrenheit),
                ],
                selected: settings.units.temp,
                onSelected: (TempUnit value) =>
                    notifier.setUnits(settings.units.copyWith(temp: value)),
              ),
              const SizedBox(height: UiSpacing.md),
              _ChoiceChips<WindUnit>(
                label: UiStrings.windUnit,
                options: const <({String label, WindUnit value})>[
                  (label: 'km/h', value: WindUnit.kmh),
                  (label: 'm/s', value: WindUnit.ms),
                  (label: 'mph', value: WindUnit.mph),
                ],
                selected: settings.units.wind,
                onSelected: (WindUnit value) =>
                    notifier.setUnits(settings.units.copyWith(wind: value)),
              ),
            ],
          ),
          _SettingsSection(
            title: UiStrings.refreshSection,
            children: <Widget>[
              _ChoiceChips<int>(
                label: UiStrings.refreshInterval,
                options: const <({String label, int value})>[
                  (label: '15 分钟', value: 15),
                  (label: '30 分钟', value: 30),
                  (label: '60 分钟', value: 60),
                ],
                selected: settings.refreshIntervalMinutes,
                onSelected: notifier.setRefreshIntervalMinutes,
              ),
            ],
          ),
          _SettingsSection(
            title: UiStrings.motionSection,
            children: <Widget>[
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(UiStrings.reduceMotion),
                value: settings.reduceMotion,
                // M3 默认拇指是 onPrimary；这里原本覆盖成 primary，拇指与轨道同色相，
                // 「已开启」反而比「关闭」更糊。显式给轨道与拇指一对高对比色。
                activeTrackColor: theme.colorScheme.primary,
                activeThumbColor: theme.colorScheme.onPrimary,
                onChanged: notifier.setReduceMotion,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(UiStrings.sceneBackground),
                subtitle: const Text(UiStrings.sceneBackgroundHint),
                value: settings.sceneBackground,
                // M3 默认拇指是 onPrimary；这里原本覆盖成 primary，拇指与轨道同色相，
                // 「已开启」反而比「关闭」更糊。显式给轨道与拇指一对高对比色。
                activeTrackColor: theme.colorScheme.primary,
                activeThumbColor: theme.colorScheme.onPrimary,
                onChanged: notifier.setSceneBackground,
              ),
            ],
          ),
          _SettingsSection(
            title: UiStrings.notificationSection,
            children: <Widget>[
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(UiStrings.dailyNotification),
                subtitle: const Text(UiStrings.dailyNotificationHint),
                value: notification.enabled,
                // M3 默认拇指是 onPrimary；这里原本覆盖成 primary，拇指与轨道同色相，
                // 「已开启」反而比「关闭」更糊。显式给轨道与拇指一对高对比色。
                activeTrackColor: theme.colorScheme.primary,
                activeThumbColor: theme.colorScheme.onPrimary,
                // 本地设置读完之前禁用开关，避免用默认值覆盖已保存的开启状态。
                onChanged: !notification.isLoaded
                    ? null
                    : (bool value) async {
                        final bool ok = await ref
                            .read(notificationProvider.notifier)
                            .setEnabled(value);
                        // P2-2：权限被拒时开关已回滚，这里把 state 层的原因映射成文案提示。
                        if (!ok && context.mounted) {
                          final NotificationError? error = ref
                              .read(notificationProvider)
                              .lastError;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(_notificationErrorText(error)),
                            ),
                          );
                        }
                      },
              ),
            ],
          ),
          _SettingsSection(
            title: UiStrings.widgetSection,
            children: <Widget>[
              Text(
                UiStrings.widgetHint,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: UiSpacing.sm),
              Wrap(
                spacing: UiSpacing.sm,
                runSpacing: UiSpacing.xs,
                children: <Widget>[
                  OutlinedButton.icon(
                    icon: const Icon(Icons.add_to_home_screen, size: 18),
                    label: const Text(UiStrings.widgetAddWide),
                    onPressed: () => _requestPin(context, ref, wide: true),
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.add_to_home_screen, size: 18),
                    label: const Text(UiStrings.widgetAddSmall),
                    onPressed: () => _requestPin(context, ref, wide: false),
                  ),
                ],
              ),
            ],
          ),
          _SettingsSection(
            title: UiStrings.dataSourceSection,
            children: <Widget>[
              const DataSourceSection(showTitle: false),
              const SizedBox(height: UiSpacing.md),
              const Divider(height: 1),
              const SizedBox(height: UiSpacing.md),
              const PrivacySection(),
              const SizedBox(height: UiSpacing.xs),
              const PrivacyEntryTile(),
              const Divider(height: 1),
              const AboutEntryTile(),
            ],
          ),
        ],
      ),
    );
  }
}

/// 设置页的分区：标题 + 细线，不再每项一张卡。
class _SettingsSection extends StatelessWidget {
  const _SettingsSection({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: UiSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: UiSpacing.md),
          ...children,
          const SizedBox(height: UiSpacing.md),
          const Hairline(),
        ],
      ),
    );
  }
}

/// 一组单选胶囊。
class _ChoiceChips<T> extends StatelessWidget {
  const _ChoiceChips({
    required this.label,
    required this.options,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final List<({String label, T value})> options;
  final T selected;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: UiSpacing.xs),
        Wrap(
          spacing: UiSpacing.sm,
          runSpacing: UiSpacing.xs,
          children: <Widget>[
            for (final option in options)
              Builder(
                builder: (BuildContext context) {
                  final isSelected = option.value == selected;
                  return ChoiceChip(
                    label: Text(option.label),
                    selected: isSelected,
                    showCheckmark: false,
                    elevation: 0,
                    pressElevation: 0,
                    selectedColor: theme.colorScheme.primary.withValues(
                      alpha: 0.14,
                    ),
                    backgroundColor: pageFieldColorOf(context)
                        .withValues(alpha: 0.35),
                    side: BorderSide(
                      color: isSelected
                          ? theme.colorScheme.primary.withValues(alpha: 0.55)
                          : pageCardBorderOf(context),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(UiRadius.pill),
                    ),
                    labelStyle: theme.textTheme.labelLarge?.copyWith(
                      color: isSelected
                          ? theme.colorScheme.primary
                          : theme.colorScheme.onSurface,
                      fontWeight: isSelected
                          ? FontWeight.w600
                          : FontWeight.w400,
                    ),
                    onSelected: (bool picked) {
                      if (picked) onSelected(option.value);
                    },
                  );
                },
              ),
          ],
        ),
      ],
    );
  }
}

/// 「关于」入口。
class AboutEntryTile extends StatelessWidget {
  const AboutEntryTile({super.key});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      minTileHeight: kMinTouchTarget,
      leading: const Icon(Icons.info_outline),
      title: const Text(UiStrings.aboutEntry),
      subtitle: const Text(
        '${UiStrings.version} ${UiStrings.appVersion}',
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => const AboutScreen())),
    );
  }
}
