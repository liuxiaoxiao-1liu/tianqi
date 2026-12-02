// 设置页：单位、刷新间隔、减少动效与写实背景、每日通知、桌面小组件、逐源署名与隐私。
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../material.dart';
import '../strings.dart';
import '../theme/tokens.dart';
import '../../core/units.dart';
import '../../data/background/background_limit.dart';
import '../../data/notifications/notification_service.dart';
import '../../data/widgets/widget_prefs.dart';
import '../../domain/policy/s02_weather_change.dart';
import '../../state/change_alert_notifier.dart';
import '../../state/notification_notifier.dart';
import '../../state/providers.dart';
import '../../state/settings_notifier.dart';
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

/// 打开系统的「本应用通知设置」，打不开就给出手动路径（1.8.0）。
///
/// 不静默失败：少数 ROM 把这个 intent 裁掉了，那时用户点按钮毫无反应，
/// 会以为按钮是坏的。宁可多一条提示，也不留一个点了没反应的控件。
Future<void> _openNotificationSettings(
  BuildContext context,
  NotificationNotifier notifier,
) async {
  final bool ok = await notifier.openSystemNotificationSettings();
  if (!context.mounted) return;
  if (!ok) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text(UiStrings.notificationOpenFailed)));
  }
}

/// 设置页「提醒哪些变化」里的一个分组开关。
///
/// 一个分组可能对应多个 [WeatherChangeKind]（降雨 = 开始 + 结束，
/// 温度 = 降温 + 升温）：用户眼里是一件事，判定层要分开。
class _ChangeKindGroup {
  const _ChangeKindGroup({required this.label, required this.kinds});

  final String label;
  final List<WeatherChangeKind> kinds;
}

/// 6 个可见分组，顺序与需求一致。
const List<_ChangeKindGroup> _kChangeKindGroups = <_ChangeKindGroup>[
  _ChangeKindGroup(
    label: UiStrings.changeKindRain,
    kinds: <WeatherChangeKind>[
      WeatherChangeKind.rainStarting,
      WeatherChangeKind.rainEnding,
    ],
  ),
  _ChangeKindGroup(
    label: UiStrings.changeKindTemperature,
    kinds: <WeatherChangeKind>[
      WeatherChangeKind.temperatureDrop,
      WeatherChangeKind.temperatureRise,
    ],
  ),
  _ChangeKindGroup(
    label: UiStrings.changeKindWind,
    kinds: <WeatherChangeKind>[WeatherChangeKind.strongWind],
  ),
  _ChangeKindGroup(
    label: UiStrings.changeKindVisibility,
    kinds: <WeatherChangeKind>[WeatherChangeKind.lowVisibility],
  ),
  _ChangeKindGroup(
    label: UiStrings.changeKindAqi,
    kinds: <WeatherChangeKind>[WeatherChangeKind.airQualityWorse],
  ),
  _ChangeKindGroup(
    label: UiStrings.changeKindAlert,
    kinds: <WeatherChangeKind>[WeatherChangeKind.officialAlert],
  ),
];

/// 把分组内所有类型一次性开/关（一次写盘，见 [SettingsNotifier.setChangeKinds]）。
Future<void> _setChangeKindGroup(
  SettingsNotifier notifier,
  _ChangeKindGroup group,
  bool enabled,
) => notifier.setChangeKinds(group.kinds, enabled: enabled);

/// 后台可靠性提示（1.5.0）。
///
/// 只在「开了天气提醒 + 系统确实在限制后台」时出现。
/// 目的是把用户视角的「开关亮着却收不到通知」翻译成一句能动手的话：
/// 去关电池优化 / 去允许自启动。
///
/// 为什么不是「自动修复」：能做的只有「跳到正确的系统页面」——电池优化可以弹
/// 系统原生授权框（`REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`，用途说明见 `docs/07-发布与合规.md`），
/// 但厂商自启动页没有公开 API（实测 ColorOS 直接 `SecurityException`）。
/// 所以只能「如实告知 + 一键跳转」，这也是社区通行做法。
class _BackgroundLimitCard extends ConsumerStatefulWidget {
  const _BackgroundLimitCard();

  @override
  ConsumerState<_BackgroundLimitCard> createState() =>
      _BackgroundLimitCardState();
}

class _BackgroundLimitCardState extends ConsumerState<_BackgroundLimitCard>
    with WidgetsBindingObserver {
  BackgroundLimitStatus _status = const BackgroundLimitStatus.unknown();
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 用户可能刚从系统设置页返回：回前台时重读一次，提示能自己消失。
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  Future<void> _refresh() async {
    final status = await ref.read(backgroundLimitSourceProvider).status();
    if (!mounted) return;
    setState(() {
      _status = status;
      _loaded = true;
    });
  }

  Future<void> _open(Future<OpenResult> Function() action) async {
    final OpenResult result = await action();
    if (!mounted) return;
    if (result.opened) {
      // 系统原生授权框已弹出：用户点「允许」后回到本页，
      // didChangeAppLifecycleState 会重读状态，卡片自动消失。
      if (!result.fallback) return;
      // 只退到列表页（不是原生授权框）：给一句指引，否则用户不知道要挑自己。
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(UiStrings.backgroundLimitBatteryList),
          duration: const Duration(seconds: 6),
        ),
      );
      return;
    }
    // 目标页打不开但回落到应用详情页：告诉用户「到这里了，接下来自己找」，
    // 而不是假装成功（用户会困惑「为什么点了自启动却看到应用信息」）。
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.fallback
              ? UiStrings.backgroundLimitFallback
              : UiStrings.backgroundLimitOpenFailed,
        ),
        duration: const Duration(seconds: 6),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // 未读完 / 状态正常 → 不占位（大多数用户不需要看到这一块）。
    if (!_loaded || !_status.needsAttention) return const SizedBox.shrink();
    // 提醒全关时这块只是噪音（它的用途就是解释「开关亮着却收不到通知」）。
    final bool notifyOn =
        ref.watch(settingsProvider).changeAlertsEnabled ||
        ref.watch(notificationProvider.select((s) => s.enabled));
    if (!notifyOn) return const SizedBox.shrink();

    return Semantics(
      container: true,
      label:
          '${UiStrings.backgroundLimitTitle}。${UiStrings.backgroundLimitBody}',
      child: _SettingsSection(
        title: UiStrings.backgroundLimitTitle,
        children: <Widget>[
          ExcludeSemantics(
            child: Text(
              UiStrings.backgroundLimitBody,
              style: theme.textTheme.bodySmall,
            ),
          ),
          if (_status.isChineseOem) ...<Widget>[
            const SizedBox(height: UiSpacing.xs),
            Text(
              UiStrings.backgroundLimitOemNote,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
          const SizedBox(height: UiSpacing.sm),
          Wrap(
            spacing: UiSpacing.sm,
            runSpacing: UiSpacing.xs,
            children: <Widget>[
              if (!_status.ignoringBatteryOptimizations)
                OutlinedButton(
                  onPressed: () => _open(
                    ref
                        .read(backgroundLimitSourceProvider)
                        .openBatteryOptimization,
                  ),
                  child: const Text(UiStrings.backgroundLimitBattery),
                ),
              if (_status.isChineseOem)
                OutlinedButton(
                  onPressed: () => _open(
                    ref.read(backgroundLimitSourceProvider).openAutoStart,
                  ),
                  child: const Text(UiStrings.backgroundLimitAutoStart),
                ),
              OutlinedButton(
                onPressed: () => _open(
                  ref.read(backgroundLimitSourceProvider).openAppDetails,
                ),
                child: const Text(UiStrings.backgroundLimitAppDetails),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 设置页。
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final notification = ref.watch(notificationProvider);
    final changeAlerts = ref.watch(changeAlertProvider);
    final changeAlertsNotifier = ref.read(changeAlertProvider.notifier);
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
          const _BackgroundLimitCard(),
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
            title: UiStrings.changeSection,
            children: <Widget>[
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(UiStrings.changeMaster),
                subtitle: const Text(UiStrings.changeMasterHint),
                value: settings.changeAlertsEnabled,
                activeTrackColor: theme.colorScheme.primary,
                activeThumbColor: theme.colorScheme.onPrimary,
                // S-3/P0-2：打开开关必须真的去要通知权限。
                // Android 13+ 未授权时 zonedSchedule 会「调用成功但不展示」，
                // 不在这里申请就会出现「开关是开的、却一条都收不到」。
                onChanged: (bool value) async {
                  if (!value) {
                    // 关闭：直接落设置。state 层监听到总开关变化会撤销已排闹钟。
                    notifier.setChangeAlertsEnabled(false);
                    return;
                  }
                  // 打开：先要权限，拿到才落设置。
                  // 顺序很关键——先落设置再要权限的话，用户拒绝后开关还亮着，
                  // 但他永远收不到提醒（Android 13+ 未授权时排程「成功但不展示」）。
                  final bool granted = await changeAlertsNotifier
                      .requestPermissionForChangeAlerts();
                  if (granted) {
                    notifier.setChangeAlertsEnabled(true);
                  } else if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(UiStrings.changePermissionDenied)),
                    );
                  }
                },
              ),
              // 权限没给时给一条常驻提示，避免用户以为功能坏了。
              if (settings.changeAlertsEnabled && !changeAlerts.hasPermission)
                Padding(
                  padding: const EdgeInsets.only(top: UiSpacing.xs),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Icon(
                        Icons.notifications_off_outlined,
                        size: 16,
                        color: theme.colorScheme.error,
                      ),
                      const SizedBox(width: UiSpacing.xs),
                      Expanded(
                        child: Text(
                          UiStrings.changePermissionHint,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.error,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              // 1.8.0：权限在、但用户在系统里把渠道关掉/调成静音了。
              //
              // 这两种失效长得一模一样（开关亮着、什么也没弹），但修法不同：
              // 上面那条是「重新授权」，这条是「去通知设置把渠道档次调回来」。
              // 合并成一句提示会让用户按错地方。
              if (settings.changeAlertsEnabled && notification.needsSystemAttention)
                _NotificationChannelHint(
                  status: notification.system,
                  onOpen: () => _openNotificationSettings(
                    context,
                    ref.read(notificationProvider.notifier),
                  ),
                ),
              const SizedBox(height: UiSpacing.md),
              // 联动：总开关关闭时，下面的敏感度与分类型都不该可点——
              // 置灰比「点了没反应」更能说明它们从属于总开关。
              _ChoiceChips<AlertSensitivity>(
                label: UiStrings.changeSensitivity,
                options: const <({String label, AlertSensitivity value})>[
                  (
                    label: UiStrings.changeSensitivityConservative,
                    value: AlertSensitivity.conservative,
                  ),
                  (
                    label: UiStrings.changeSensitivityStandard,
                    value: AlertSensitivity.standard,
                  ),
                  (
                    label: UiStrings.changeSensitivitySensitive,
                    value: AlertSensitivity.sensitive,
                  ),
                ],
                selected: settings.alertSensitivity,
                onSelected: settings.changeAlertsEnabled
                    ? notifier.setAlertSensitivity
                    : null,
              ),
              const SizedBox(height: UiSpacing.xs),
              Text(
                UiStrings.changeSensitivityHint,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: UiSpacing.md),
              Text(
                UiStrings.changeKindsTitle,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: UiSpacing.xs),
              // 8 个突变类型在 UI 上收成 6 个开关：
              // 降雨（rainStarting+rainEnding）与温度（temperatureDrop+Rise）
              // 对用户来说是同一件事，拆成四个开关只会让人犹豫该关哪个。
              for (final entry in _kChangeKindGroups)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(entry.label),
                  value: !entry.kinds.any(
                    settings.disabledChangeKinds.contains,
                  ),
                  activeTrackColor: theme.colorScheme.primary,
                  activeThumbColor: theme.colorScheme.onPrimary,
                  onChanged: settings.changeAlertsEnabled
                      ? (bool value) =>
                            _setChangeKindGroup(notifier, entry, value)
                      : null,
                ),
              // 让 state 里那几个字段（scheduledCount / changes / lastError）
              // 真的有出口：否则排程成功与否用户完全看不见，
              // 而这几个字段会变成没人读的死数据。
              if (settings.changeAlertsEnabled && changeAlerts.hasPermission)
                _ChangeAlertStatusRow(state: changeAlerts),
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
              const SizedBox(height: UiSpacing.xs),
              // 1.8.0：后台会更新数据，但重画受系统 30 分钟广播限制。
              // 不提前说，用户会以为「改了没生效」是 bug。
              Text(
                UiStrings.widgetRefreshHint,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: UiSpacing.sm),
              const _WidgetLastWriteRow(),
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
///
/// [onSelected] 为 null 表示整组禁用（例如总开关关闭时的敏感度）：
/// 胶囊会跟着置灰，而不是看起来可点却点不动。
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
  final ValueChanged<T>? onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bool enabled = onSelected != null;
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
                      // 显式给了 labelStyle，ChoiceChip 的禁用色就不再自动生效，
                      // 所以禁用时自己压淡到 M3 的 38% 不透明度。
                      color: !enabled
                          ? theme.colorScheme.onSurface.withValues(alpha: 0.38)
                          : (isSelected
                                ? theme.colorScheme.primary
                                : theme.colorScheme.onSurface),
                      fontWeight: isSelected
                          ? FontWeight.w600
                          : FontWeight.w400,
                    ),
                    // 禁用时传 null：ChoiceChip 自己会按 disabled 状态降透明度，
                    // 这里只额外把标签色压淡，避免「看着能点」。
                    onSelected: enabled
                        ? (bool picked) {
                            if (picked) onSelected!(option.value);
                          }
                        : null,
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
      subtitle: const Text('${UiStrings.version} ${UiStrings.appVersion}'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => const AboutScreen())),
    );
  }
}

/// 「小组件上次更新」一行（1.8.0）。
///
/// 存在意义：小组件的数据现在由后台写，用户在桌面上看不出「到底有没有在跑」。
/// 这一行把 prefs 里的 `updatedAtMillis` 读出来，是最直接的证据。
class _WidgetLastWriteRow extends StatefulWidget {
  const _WidgetLastWriteRow();

  @override
  State<_WidgetLastWriteRow> createState() => _WidgetLastWriteRowState();
}

class _WidgetLastWriteRowState extends State<_WidgetLastWriteRow> {
  int? _atMillis;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    // 读的是本机 prefs，不联网、不含坐标；失败就当「没写过」，不显示错误。
    WidgetPrefs().readUpdatedAtMillis().then((int? value) {
      if (!mounted) return;
      setState(() {
        _atMillis = value;
        _loaded = true;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const SizedBox.shrink();
    final ThemeData theme = Theme.of(context);
    final int? at = _atMillis;
    final String text;
    if (at == null || at <= 0) {
      text = '${UiStrings.widgetLastWrite}${UiStrings.widgetNeverWritten}';
    } else {
      final DateTime time = DateTime.fromMillisecondsSinceEpoch(at);
      String two(int v) => v.toString().padLeft(2, '0');
      text =
          '${UiStrings.widgetLastWrite}${time.month}月${time.day}日 '
          '${two(time.hour)}:${two(time.minute)}';
    }
    return Text(
      text,
      style: theme.textTheme.labelSmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

/// 「通知被系统拦住了」的提示行（1.8.0）。
///
/// 与「未授予通知权限」那条分开：那条是 `POST_NOTIFICATIONS` 没给，
/// 这条是权限在、但用户在系统设置里把**渠道**关掉或降成静音。
/// 两者在界面上都表现为「开关亮着却收不到」，但用户要点的入口不同，
/// 所以文案与按钮也分开。
class _NotificationChannelHint extends StatelessWidget {
  const _NotificationChannelHint({required this.status, required this.onOpen});

  final NotificationSystemStatus status;

  /// 去系统设置（失败时由调用方弹一句「请手动进入」）。
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // 总闸关掉优先报总闸：渠道被降级通常只是总闸关掉后的连带结果，
    // 先说「通知被关了」比列一串渠道名更容易懂。
    final String text = status.enabled
        ? UiStrings.notificationChannelMuted
        : UiStrings.notificationChannelOff;

    return Padding(
      padding: const EdgeInsets.only(top: UiSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(
            Icons.notifications_paused_outlined,
            size: 16,
            color: theme.colorScheme.error,
          ),
          const SizedBox(width: UiSpacing.xs),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  text,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
                // 用文字按钮而不是整行可点：这行本身是可读文本，
                // 整行做成按钮会让「想复制这句提示」变得困难。
                TextButton(
                  onPressed: onOpen,
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text(UiStrings.notificationOpenSettings),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 「天气提醒」区的状态行：告诉用户当前排了几条、最近一条是什么。
///
/// 存在的意义是给 `ChangeAlertState` 的 scheduledCount / changes 一个真实出口——
/// 没有它，「提醒是否真的安排好了」对用户完全不可见。
class _ChangeAlertStatusRow extends StatelessWidget {
  const _ChangeAlertStatusRow({required this.state});

  final ChangeAlertState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final secondary = theme.colorScheme.onSurfaceVariant;

    final List<WeatherChange> upcoming = state.changes;
    final String text;
    if (state.scheduledCount > 0) {
      text = UiStrings.changeScheduledCount(state.scheduledCount);
    } else if (upcoming.isNotEmpty) {
      final WeatherChange first = upcoming.first;
      text = UiStrings.changeNextUp(_kindLabelOf(first.kind));
    } else {
      text = UiStrings.changeNoScheduled;
    }

    return Padding(
      padding: const EdgeInsets.only(top: UiSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(
            state.scheduledCount > 0
                ? Icons.alarm_on_outlined
                : Icons.alarm_off_outlined,
            size: 16,
            color: state.scheduledCount > 0
                ? theme.colorScheme.primary
                : secondary,
          ),
          const SizedBox(width: UiSpacing.xs),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.labelSmall?.copyWith(color: secondary),
            ),
          ),
        ],
      ),
    );
  }

  /// 突变类型的中文名（与设置页分组标签保持一致）。
  String _kindLabelOf(WeatherChangeKind kind) => switch (kind) {
    WeatherChangeKind.rainStarting ||
    WeatherChangeKind.rainEnding => UiStrings.changeKindRain,
    WeatherChangeKind.temperatureDrop ||
    WeatherChangeKind.temperatureRise => UiStrings.changeKindTemperature,
    WeatherChangeKind.strongWind => UiStrings.changeKindWind,
    WeatherChangeKind.lowVisibility => UiStrings.changeKindVisibility,
    WeatherChangeKind.airQualityWorse => UiStrings.changeKindAqi,
    WeatherChangeKind.officialAlert => UiStrings.changeKindAlert,
  };
}
