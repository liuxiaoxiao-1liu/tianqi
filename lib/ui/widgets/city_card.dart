// 城市卡片：名称 + 缓存温度（无缓存显示「—」，不为此发网络）。
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../material.dart';
import '../strings.dart';
import '../theme/tokens.dart';
import '../../data/settings/settings_store.dart';
import '../../domain/format/t06_format.dart';
import '../../domain/models/snapshot.dart';
import '../../state/city_notifier.dart';
import '../../state/providers.dart';

/// 城市列表卡片。
///
/// 温度来自 `repositoryProvider.readSnapshot(loc)`（纯本地缓存读取），
/// 没有缓存就显示「—」，**不为列表页发网络请求**（§4.2）。
class CityCard extends ConsumerStatefulWidget {
  const CityCard({
    required this.record,
    required this.isSelected,
    super.key,
    this.onTap,
    this.onLongPress,
    this.dragHandle,
  });

  final LocationRecord record;
  final bool isSelected;
  final VoidCallback? onTap;

  /// P3-8：长按 = 移动到分组（读屏用户走同一入口的自定义语义动作）。
  final VoidCallback? onLongPress;

  /// 拖拽手柄（由 ReorderableListView 的 parent 提供，≥48dp）。
  final Widget? dragHandle;

  @override
  ConsumerState<CityCard> createState() => _CityCardState();
}

class _CityCardState extends ConsumerState<CityCard> {
  Future<Snapshot?>? _snapshot;
  int _revision = -1;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant CityCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.record.location.id != widget.record.location.id) _load();
  }

  void _load() {
    _snapshot = ref
        .read(repositoryProvider)
        .readSnapshot(widget.record.location);
  }

  @override
  Widget build(BuildContext context) {
    // P1-5：列表页批量预取完成后（tempRevision 自增）重读缓存，温度从「—」变成实测值。
    final revision = ref.watch(
      cityListProvider.select((CityListState s) => s.tempRevision),
    );
    if (revision != _revision) {
      _revision = revision;
      _load();
    }

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final units = ref.watch(settingsProvider).units;
    final location = widget.record.location;
    final isCurrent = location.isCurrentLocation;
    final group = widget.record.group;
    final subtitle = isCurrent
        ? UiStrings.pinnedHint
        : (widget.isSelected ? UiStrings.viewingNow : UiStrings.reorderHint);
    // 分组名也要进语义标签：只靠视觉小标签，读屏用户不知道自己在哪个组。
    final semanticsLabel = <String>[
      location.displayName,
      if (group != null) '分组 $group',
      subtitle,
    ].join('，');

    return Container(
      // 选中态用圆角描边卡（与设置页胶囊、气泡同一种圆角语言）；
      // 未选中只留一条细分隔线，保持列表安静。
      clipBehavior: Clip.antiAlias,
      decoration: widget.isSelected
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(UiRadius.md),
              color: scheme.primary.withValues(alpha: 0.10),
              border: Border.all(
                color: scheme.primary.withValues(alpha: 0.45),
              ),
            )
          : BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: pageCardBorderOf(context).withValues(alpha: 0.7),
                ),
              ),
            ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Semantics(
              button: widget.onTap != null,
              label: semanticsLabel,
              excludeSemantics: true,
              customSemanticsActions: widget.onLongPress == null
                  ? null
                  : <CustomSemanticsAction, VoidCallback>{
                      const CustomSemanticsAction(label: UiStrings.moveToGroup):
                          widget.onLongPress!,
                    },
              child: InkWell(
                onTap: widget.onTap,
                onLongPress: widget.onLongPress,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 64),
                  padding: const EdgeInsets.symmetric(
                    horizontal: UiSpacing.md,
                    vertical: UiSpacing.sm,
                  ),
                  child: Row(
                    children: <Widget>[
                      Icon(
                        isCurrent ? Icons.my_location : Icons.location_on,
                        size: 20,
                        color: widget.isSelected
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: UiSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                Flexible(
                                  child: Text(
                                    location.displayName,
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(
                                          color: scheme.onSurface,
                                          fontWeight: FontWeight.w600,
                                        ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (isCurrent) ...<Widget>[
                                  const SizedBox(width: UiSpacing.xs),
                                  _CurrentBadge(),
                                ],
                                if (group != null) ...<Widget>[
                                  const SizedBox(width: UiSpacing.xs),
                                  _GroupBadge(name: group),
                                ],
                              ],
                            ),
                            Text(
                              subtitle,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: UiSpacing.sm),
                      FutureBuilder<Snapshot?>(
                        future: _snapshot,
                        builder:
                            (
                              BuildContext context,
                              AsyncSnapshot<Snapshot?> snapshot,
                            ) {
                              final forecast = snapshot.data?.forecast;
                              final label = forecast == null
                                  ? UiStrings.cityTempNoCache
                                  : ValueFormatter().format(
                                      forecast.data.current.tempC,
                                      ValueStyle.temperature,
                                      units: units,
                                    );
                              return Semantics(
                                label:
                                    '${UiStrings.temperatureSemantics} $label',
                                excludeSemantics: true,
                                child: Text(
                                  label,
                                  style: theme.textTheme.titleLarge?.copyWith(
                                    color: forecast == null
                                        ? scheme.onSurfaceVariant
                                        : scheme.onSurface,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              );
                            },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (widget.dragHandle != null) widget.dragHandle!,
        ],
      ),
    );
  }
}

class _CurrentBadge extends StatelessWidget {
  const _CurrentBadge();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: UiSpacing.xs,
        vertical: 1,
      ),
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(UiRadius.pill),
      ),
      child: Text(
        UiStrings.currentLocationBadge,
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: scheme.primary, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// P3-8：分组小标签（中性色，避免与「定位」主色混淆）。
class _GroupBadge extends StatelessWidget {
  const _GroupBadge({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: UiSpacing.xs,
        vertical: 1,
      ),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(UiRadius.pill),
      ),
      child: Text(
        name,
        style: theme.textTheme.labelSmall?.copyWith(
          color: scheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}
