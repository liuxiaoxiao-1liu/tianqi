// 城市列表页（§4.2）：「当前位置」固定置顶不可删/拖；城市卡片显示缓存温度；
// 拖拽持久化（L-08）；滑动删除 + 二次确认（U-09）。
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../material.dart';
import '../strings.dart';
import '../theme/tokens.dart';
import '../../data/settings/settings_store.dart';
import '../../domain/models/location.dart';
import '../../state/city_notifier.dart';
import '../../state/providers.dart';
import 'search_screen.dart';
import '../widgets/city_card.dart';
import '../widgets/scene_page_scaffold.dart';
import '../widgets/swipe_delete_tile.dart';

/// 城市管理页。
class CitiesScreen extends ConsumerStatefulWidget {
  const CitiesScreen({super.key});

  @override
  ConsumerState<CitiesScreen> createState() => _CitiesScreenState();
}

class _CitiesScreenState extends ConsumerState<CitiesScreen> {
  @override
  void initState() {
    super.initState();
    // P1-5：进页先补没有缓存的城市温度（并发 ≤3、走预算、不阻塞首帧）。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(cityListProvider.notifier).prefetchMissingTemps();
    });
  }

  @override
  Widget build(BuildContext context) {
    final cityState = ref.watch(cityListProvider);

    return ScenePageScaffold(
      title: UiStrings.citiesTitle,
      actions: <Widget>[
        IconButton(
          tooltip: UiStrings.addCity,
          icon: const Icon(Icons.add_location),
          onPressed: () => Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => const SearchScreen())),
        ),
      ],
      body: cityState.isInitialized
          ? _CityListBody(cityState: cityState)
          : const Center(child: CircularProgressIndicator()),
    );
  }
}

class _CityListBody extends ConsumerWidget {
  const _CityListBody({required this.cityState});

  final CityListState cityState;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final currentLocationRecords = cityState.records
        .where((LocationRecord r) => r.location.isCurrentLocation)
        .toList();
    final movable = cityState.records
        .where((LocationRecord r) => !r.location.isCurrentLocation)
        .toList();

    return ReorderableListView.builder(
      padding: const EdgeInsets.fromLTRB(
        UiSpacing.lg,
        UiSpacing.sm,
        UiSpacing.lg,
        UiSpacing.xxl,
      ),
      buildDefaultDragHandles: false,
      header: currentLocationRecords.isEmpty
          ? null
          : Padding(
              padding: const EdgeInsets.only(bottom: UiSpacing.sm),
              child: CityCard(
                record: currentLocationRecords.first,
                isSelected:
                    cityState.currentId ==
                    currentLocationRecords.first.location.id,
                onTap: () => _selectCity(
                  context,
                  ref,
                  currentLocationRecords.first.location,
                ),
              ),
            ),
      itemCount: movable.length,
      onReorderItem: (int from, int to) =>
          ref.read(cityListProvider.notifier).reorder(from, to),
      footer: _ListFooter(hasMovable: movable.isNotEmpty, theme: theme),
      itemBuilder: (BuildContext context, int index) {
        final record = movable[index];
        final location = record.location;
        return Padding(
          key: ValueKey<String>(location.id),
          padding: const EdgeInsets.only(bottom: UiSpacing.sm),
          child: SwipeDeleteTile(
            itemKey: ValueKey<String>('swipe-${location.id}'),
            onConfirmDelete: () => _confirmDelete(context, location),
            onDismissed: () => _deleteCity(context, ref, location),
            child: CityCard(
              record: record,
              isSelected: cityState.currentId == location.id,
              onTap: () => _selectCity(context, ref, location),
              dragHandle: ReorderableDelayedDragStartListener(
                index: index,
                child: Semantics(
                  label: UiStrings.reorderHint,
                  child: const SizedBox(
                    width: kMinTouchTarget,
                    height: kMinTouchTarget,
                    child: Icon(Icons.drag_handle),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Future<bool> _confirmDelete(BuildContext context, Location location) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text('${UiStrings.deleteCityTitle}${location.displayName}'),
        content: const Text(UiStrings.deleteCityBody),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text(UiStrings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text(UiStrings.delete),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  Future<void> _deleteCity(
    BuildContext context,
    WidgetRef ref,
    Location location,
  ) async {
    final ok = await ref.read(cityListProvider.notifier).remove(location.id);
    if (!context.mounted) return;
    if (!ok) {
      final message =
          ref.read(cityListProvider).lastMessage ??
          UiStrings.cannotDeleteCurrent;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
      ref.read(cityListProvider.notifier).clearMessage();
    }
  }

  Future<void> _selectCity(
    BuildContext context,
    WidgetRef ref,
    Location location,
  ) async {
    await ref.read(cityListProvider.notifier).select(location.id);
    if (!context.mounted) return;
    Navigator.of(context).pop();
  }
}

class _ListFooter extends StatelessWidget {
  const _ListFooter({required this.hasMovable, required this.theme});

  final bool hasMovable;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: UiSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (!hasMovable)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: UiSpacing.lg),
              child: Text(
                UiStrings.noOtherCities,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          Text(
            UiStrings.reorderHint,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
