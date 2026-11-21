// 城市列表页（§4.2）：「当前位置」固定置顶不可删/拖；城市卡片显示缓存温度；
// 拖拽持久化（L-08）；滑动删除 + 二次确认（U-09）；分组筛选（L-09 / P3-8）。
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../material.dart';
import '../strings.dart';
import '../theme/tokens.dart';
import '../../data/settings/settings_store.dart';
import '../../domain/models/location.dart';
import '../../domain/search/l09_city_groups.dart';
import '../../state/city_notifier.dart';
import '../../state/providers.dart';
import 'search_screen.dart';
import '../widgets/city_card.dart';
import '../widgets/scene_page_scaffold.dart';
import '../widgets/swipe_delete_tile.dart';

/// 城市页的筛选状态。分「全部 / 某个分组 / 未分组」三态，
/// 不能用一个可空字符串表示：`null` 既可能是「全部」也可能是「未分组」。
enum _CityFilter { all, group, ungrouped }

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

  /// 手动重新定位（L-01）：成功就切到「当前位置」，失败用 SnackBar 说明原因。
  ///
  /// 之前没有任何手动入口：一旦首启定位失败落到默认城市，用户只能自己搜城市，
  /// 这也是「开局锁不到地点」很伤体验的原因之一。
  Future<void> _relocate() async {
    final messenger = ScaffoldMessenger.of(context);
    final notifier = ref.read(cityListProvider.notifier);
    final ok = await notifier.relocalize();
    if (!mounted) return;
    final denied = ref.read(cityListProvider).locationPermissionDenied;
    final message = ok
        ? UiStrings.relocated
        : (ref.read(cityListProvider).lastMessage ?? UiStrings.relocate);
    if (!ok) notifier.clearMessage();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        duration: Duration(seconds: ok ? 4 : 7),
        action: ok
            ? null
            : SnackBarAction(
                label: denied ? UiStrings.openSettings : UiStrings.goSearch,
                onPressed: denied
                    ? () => ref.read(positionSourceProvider).openAppSettings()
                    : () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const SearchScreen(),
                        ),
                      ),
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cityState = ref.watch(cityListProvider);

    return ScenePageScaffold(
      title: UiStrings.citiesTitle,
      surface: ScenePageSurface.clear,
      actions: <Widget>[
        IconButton(
          tooltip: UiStrings.relocate,
          icon: const Icon(Icons.my_location),
          onPressed: () => _relocate(),
        ),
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

class _CityListBody extends ConsumerStatefulWidget {
  const _CityListBody({required this.cityState});

  final CityListState cityState;

  @override
  ConsumerState<_CityListBody> createState() => _CityListBodyState();
}

class _CityListBodyState extends ConsumerState<_CityListBody> {
  _CityFilter _filter = _CityFilter.all;
  String? _group;

  @override
  Widget build(BuildContext context) {
    final cityState = widget.cityState;
    final theme = Theme.of(context);

    final currentLocation = cityState.records
        .where((LocationRecord r) => r.location.isCurrentLocation)
        .toList();
    final movable = cityState.records
        .where((LocationRecord r) => !r.location.isCurrentLocation)
        .toList();

    final groups = cityState.groups;
    // 分组被清空（最后一座城市被移走/删除）时自动回到「全部」，不留一个点不开的空胶囊。
    var filter = _filter;
    if (groups.isEmpty) filter = _CityFilter.all;
    if (filter == _CityFilter.group && !groups.contains(_group)) {
      filter = _CityFilter.all;
    }
    // 所有城市都在同一个组里时「未分组」筛选没有意义，就不显示。
    final hasUngroupedChip =
        groups.isNotEmpty && movable.any((r) => r.group == null);

    final visible = switch (filter) {
      _CityFilter.all => movable,
      _CityFilter.ungrouped =>
        movable.where((LocationRecord r) => r.group == null).toList(),
      _CityFilter.group =>
        movable.where((LocationRecord r) => r.group == _group).toList(),
    };

    return Column(
      children: <Widget>[
        if (groups.isNotEmpty)
          _GroupFilterBar(
            groups: groups,
            filter: filter,
            group: _group,
            showUngrouped: hasUngroupedChip,
            onSelectAll: () => setState(() {
              _filter = _CityFilter.all;
              _group = null;
            }),
            onSelectGroup: (String name) => setState(() {
              _filter = _CityFilter.group;
              _group = name;
            }),
            onSelectUngrouped: () => setState(() {
              _filter = _CityFilter.ungrouped;
              _group = null;
            }),
            onManage: () => _showManageGroups(groups, movable),
          ),
        Expanded(
          child: ReorderableListView.builder(
            padding: const EdgeInsets.fromLTRB(
              UiSpacing.lg,
              UiSpacing.sm,
              UiSpacing.lg,
              UiSpacing.xxl,
            ),
            buildDefaultDragHandles: false,
            // 筛选时「当前位置」不属于任何分组，跟着出现会让人以为它也被筛进来了。
            header: currentLocation.isEmpty || filter != _CityFilter.all
                ? null
                : Padding(
                    padding: const EdgeInsets.only(bottom: UiSpacing.sm),
                    child: CityCard(
                      record: currentLocation.first,
                      isSelected:
                          cityState.currentId ==
                          currentLocation.first.location.id,
                      onTap: () => _selectCity(
                        context,
                        ref,
                        currentLocation.first.location,
                      ),
                    ),
                  ),
            itemCount: visible.length,
            onReorderItem: (int from, int to) =>
                _reorderInView(visible, from, to),
            footer: _ListFooter(
              hasMovable: visible.isNotEmpty,
              emptyText: filter == _CityFilter.ungrouped
                  ? UiStrings.groupUngroupedEmpty
                  : UiStrings.groupEmpty,
              filter: filter,
              theme: theme,
              onAddCity: _openSearch,
            ),
            itemBuilder: (BuildContext context, int index) {
              final record = visible[index];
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
                    onLongPress: () => _showGroupSheet(context, record),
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
          ),
        ),
      ],
    );
  }

  /// 空列表里的「添加城市」：与右上角图标走同一个入口。
  void _openSearch() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const SearchScreen()),
    );
  }

  /// 只重排当前筛选视图：把新顺序交给 notifier，其它分组的槽位不动。
  void _reorderInView(List<LocationRecord> visible, int from, int to) {
    final ids = visible.map((LocationRecord r) => r.location.id).toList();
    if (from < 0 || from >= ids.length) return;
    final moved = ids.removeAt(from);
    ids.insert(to.clamp(0, ids.length), moved);
    unawaited(ref.read(cityListProvider.notifier).reorderSubset(ids));
  }

  Future<void> _assignGroup(LocationRecord record, String? group) async {
    await ref
        .read(cityListProvider.notifier)
        .setGroup(record.location.id, group);
  }

  /// 分组管理：重命名 / 解散。解散只把城市放回「未分组」，不删城市也不清缓存。
  Future<void> _showManageGroups(
    List<String> groups,
    List<LocationRecord> movable,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  UiSpacing.lg,
                  0,
                  UiSpacing.lg,
                  UiSpacing.sm,
                ),
                child: Text(
                  UiStrings.groupManage,
                  style: Theme.of(sheetContext).textTheme.titleMedium,
                ),
              ),
              for (final String name in groups)
                ListTile(
                  title: Text(name),
                  subtitle: Text(
                    '${movable.where((LocationRecord r) => r.group == name).length} 个城市',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      IconButton(
                        tooltip: UiStrings.groupRename,
                        icon: const Icon(Icons.drive_file_rename_outline),
                        onPressed: () {
                          Navigator.of(sheetContext).pop();
                          unawaited(_renameGroup(context, name));
                        },
                      ),
                      IconButton(
                        tooltip: UiStrings.groupDissolve,
                        icon: const Icon(Icons.folder_off_outlined),
                        onPressed: () {
                          Navigator.of(sheetContext).pop();
                          unawaited(_dissolveGroup(context, name));
                        },
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: UiSpacing.sm),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _renameGroup(BuildContext context, String name) async {
    final next = await showDialog<String>(
      context: context,
      builder: (_) =>
          _GroupNameDialog(initial: name, title: UiStrings.groupRenameTitle),
    );
    final normalized = normalizeGroupName(next);
    if (normalized == null || normalized == name) return;
    await ref.read(cityListProvider.notifier).renameGroup(name, normalized);
  }

  Future<void> _dissolveGroup(BuildContext context, String name) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text('${UiStrings.groupDissolveTitle}$name」？'),
        content: const Text(UiStrings.groupDissolveBody),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text(UiStrings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text(UiStrings.groupDissolve),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(cityListProvider.notifier).removeGroup(name);
  }

  /// 长按城市卡片 → 选择分组 / 新建分组 / 移出分组。
  Future<void> _showGroupSheet(
    BuildContext context,
    LocationRecord record,
  ) async {
    final groups = ref.read(cityListProvider).groups;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        final theme = Theme.of(sheetContext);
        return SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    UiSpacing.lg,
                    0,
                    UiSpacing.lg,
                    UiSpacing.sm,
                  ),
                  child: Text(
                    '${UiStrings.moveToGroup} · ${record.location.displayName}',
                    style: theme.textTheme.titleMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                for (final String name in groups)
                  ListTile(
                    leading: const Icon(Icons.folder_outlined),
                    title: Text(name),
                    selected: record.group == name,
                    trailing: record.group == name
                        ? const Icon(Icons.check)
                        : null,
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      unawaited(_assignGroup(record, name));
                    },
                  ),
                ListTile(
                  leading: const Icon(Icons.create_new_folder_outlined),
                  title: const Text(UiStrings.newGroup),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    unawaited(_createGroup(context, record));
                  },
                ),
                if (record.group != null)
                  ListTile(
                    leading: const Icon(Icons.folder_off_outlined),
                    title: const Text(UiStrings.removeFromGroup),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      unawaited(_assignGroup(record, null));
                    },
                  ),
                const SizedBox(height: UiSpacing.sm),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _createGroup(BuildContext context, LocationRecord record) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _GroupNameDialog(initial: record.group),
    );
    final normalized = normalizeGroupName(name);
    if (normalized == null) return; // 取消或空名
    await _assignGroup(record, normalized);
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

/// 分组筛选胶囊：全部 / 各分组 / 未分组。横向滚动，城市多了也不会换行挤成两排。
class _GroupFilterBar extends StatelessWidget {
  const _GroupFilterBar({
    required this.groups,
    required this.filter,
    required this.group,
    required this.showUngrouped,
    required this.onSelectAll,
    required this.onSelectGroup,
    required this.onSelectUngrouped,
    required this.onManage,
  });

  final List<String> groups;
  final _CityFilter filter;
  final String? group;
  final bool showUngrouped;
  final VoidCallback onSelectAll;
  final ValueChanged<String> onSelectGroup;
  final VoidCallback onSelectUngrouped;

  /// 重命名 / 解散分组的入口。
  final VoidCallback onManage;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: UiSpacing.lg),
        children: <Widget>[
          _chip(
            label: UiStrings.groupAll,
            selected: filter == _CityFilter.all,
            onSelected: onSelectAll,
          ),
          for (final String name in groups) ...<Widget>[
            const SizedBox(width: UiSpacing.sm),
            _chip(
              label: name,
              selected: filter == _CityFilter.group && group == name,
              onSelected: () => onSelectGroup(name),
            ),
          ],
          if (showUngrouped) ...<Widget>[
            const SizedBox(width: UiSpacing.sm),
            _chip(
              label: UiStrings.groupUngrouped,
              selected: filter == _CityFilter.ungrouped,
              onSelected: onSelectUngrouped,
            ),
          ],
          const SizedBox(width: UiSpacing.sm),
          // 文字按钮而不是纯图标：符号（齿轮）自己说不清「管理分组」是什么意思。
          TextButton.icon(
            onPressed: onManage,
            icon: const Icon(Icons.tune, size: 18),
            label: const Text(UiStrings.groupManage),
            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
          ),
        ],
      ),
    );
  }

  Widget _chip({
    required String label,
    required bool selected,
    required VoidCallback onSelected,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: UiSpacing.xs),
    child: ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onSelected(),
      visualDensity: VisualDensity.compact,
    ),
  );
}

/// 分组名输入框。
///
/// 控制器必须由对话框自己持有：在 `showDialog` 返回时立刻 dispose，
/// 会在退出动画期间被 TextField 继续使用（"used after being disposed"）。
class _GroupNameDialog extends StatefulWidget {
  const _GroupNameDialog({this.initial, this.title = UiStrings.newGroupTitle});

  final String? initial;
  final String title;

  @override
  State<_GroupNameDialog> createState() => _GroupNameDialogState();
}

class _GroupNameDialogState extends State<_GroupNameDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial ?? '',
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() => Navigator.of(context).pop(_controller.text);

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: _controller,
      autofocus: true,
      maxLength: kMaxGroupNameLength,
      textInputAction: TextInputAction.done,
      decoration: const InputDecoration(hintText: UiStrings.newGroupHint),
      onSubmitted: (_) => _submit(),
    ),
    actions: <Widget>[
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text(UiStrings.cancel),
      ),
      FilledButton(onPressed: _submit, child: const Text(UiStrings.groupSave)),
    ],
  );
}

class _ListFooter extends StatelessWidget {
  const _ListFooter({
    required this.hasMovable,
    required this.emptyText,
    required this.filter,
    required this.theme,
    required this.onAddCity,
  });

  final bool hasMovable;
  final String emptyText;
  final _CityFilter filter;
  final ThemeData theme;
  final VoidCallback onAddCity;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: UiSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (!hasMovable) ...<Widget>[
            Padding(
              padding: const EdgeInsets.only(top: UiSpacing.lg),
              child: Text(
                filter == _CityFilter.all ? UiStrings.noOtherCities : emptyText,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            // 空列表不能是死路：这里直接给一个添加城市入口，不必再找右上角的图标。
            if (filter == _CityFilter.all)
              Padding(
                padding: const EdgeInsets.only(top: UiSpacing.sm),
                child: TextButton.icon(
                  onPressed: onAddCity,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text(UiStrings.addCity),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: UiSpacing.sm,
                    ),
                  ),
                ),
              ),
          ],
          // 只有一个城市时没有可拖动的行，「长按拖动排序」是无用的提示。
          if (hasMovable && filter == _CityFilter.all)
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
