// 搜索页（§4.3）：输入框 + IME composing 防抖（L-05）、候选列表（L-03/L-04）、
// 空态/负缓存（L-06/L-07）、下拉重试、键盘态滚动。
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../material.dart';
import '../strings.dart';
import '../theme/tokens.dart';
import '../../domain/models/geocandidate.dart';
import '../../domain/models/location.dart';
import '../../domain/search/history.dart';
import '../../state/nearby_notifier.dart';
import '../../state/providers.dart';
import '../../state/search_notifier.dart';
import '../widgets/nearby_cities_section.dart';
import '../widgets/search_history_section.dart';
import '../widgets/page_card.dart';
import '../widgets/scene_page_scaffold.dart';

/// 城市搜索页。
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController()..addListener(_handleTextChanged);
    // 不要带着上一次的查询结果进来（post-frame：避免在构建期改 Provider）。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(searchProvider.notifier).clear();
      // P2-11：附近城市用「已有的定位坐标」取，不在这里再弹权限。
      ref.read(nearbyProvider.notifier).load();
    });
  }

  @override
  void dispose() {
    _controller.removeListener(_handleTextChanged);
    _controller.dispose();
    super.dispose();
  }

  /// 监听 controller（而不是 onChanged），才能拿到 IME composing 区间。
  void _handleTextChanged() {
    final value = _controller.value;
    ref
        .read(searchProvider.notifier)
        .onChanged(value.text, composing: _composingText(value));
  }

  String? _composingText(TextEditingValue value) {
    final composing = value.composing;
    if (!composing.isValid || composing.isCollapsed) return null;
    final start = composing.start < 0
        ? 0
        : (composing.start > value.text.length
              ? value.text.length
              : composing.start);
    final end = composing.end < 0
        ? 0
        : (composing.end > value.text.length
              ? value.text.length
              : composing.end);
    if (start >= end) return null;
    return value.text.substring(start, end);
  }

  Future<void> _selectCandidate(GeoCandidate candidate) async {
    final location = _toLocation(candidate);
    final notifier = ref.read(cityListProvider.notifier);
    final added = await notifier.add(location);
    if (!mounted) return;
    if (!added) {
      final message =
          ref.read(cityListProvider).lastMessage ??
          UiStrings.searchAlreadyAdded;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
      ref.read(cityListProvider.notifier).clearMessage();
      return;
    }
    await notifier.select(location.id);
    notifier.dismissAddCityHint();
    // P2-11：记的是「选中过的城市名」，不是输入过程。
    await ref.read(searchHistoryProvider.notifier).add(candidate.name);
    if (!mounted) return;
    // 搜索可能从主屏或城市页进入：pop 到主屏（根路由）。
    Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
  }

  /// 搜索候选 → Location（UI 层的唯一转换点）。
  Location _toLocation(GeoCandidate candidate) => Location(
    id: '${candidate.id}',
    name: candidate.name,
    lat: candidate.lat,
    lon: candidate.lon,
    tz: candidate.timezone ?? 'Asia/Shanghai',
    admin1: candidate.admin1,
    country: candidate.country,
    countryCode: candidate.countryCode,
    nameSource: LocationNameSource.manual,
  );

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(searchProvider);
    final history = ref.watch(searchHistoryProvider);
    final theme = Theme.of(context);
    final historyGroups = groupSearchHistory(
      history,
      now: ref.read(clockProvider).now(),
    );

    return ScenePageScaffold(
      title: UiStrings.searchTitle,
      resizeToAvoidBottomInset: true,
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              UiSpacing.lg,
              UiSpacing.sm,
              UiSpacing.lg,
              UiSpacing.sm,
            ),
            child: TextField(
              controller: _controller,
              autofocus: true,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: UiStrings.searchPlaceholder,
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _controller.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: UiStrings.close,
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          _controller.clear();
                          ref.read(searchProvider.notifier).clear();
                        },
                      ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(UiRadius.lg),
                  borderSide: BorderSide(color: pageCardBorderOf(context)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(UiRadius.lg),
                  borderSide: BorderSide(color: pageCardBorderOf(context)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(UiRadius.lg),
                  borderSide: BorderSide(
                    color: theme.colorScheme.primary.withValues(alpha: 0.55),
                    width: 1.5,
                  ),
                ),
                filled: true,
                fillColor: pageFieldColorOf(context),
              ),
            ),
          ),
          if (state.isSearching) const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: _SearchBody(
              state: state,
              nearby: ref.watch(nearbyProvider),
              historyGroups: historyGroups,
              onSelect: _selectCandidate,
              onRetry: () => ref.read(searchProvider.notifier).retry(),
              onPickHistory: (String query) {
                _controller.text = query;
                _controller.selection = TextSelection.collapsed(
                  offset: query.length,
                );
              },
              onClearHistory: () async {
                // 先取 messenger，避免 await 之后再用 context。
                final messenger = ScaffoldMessenger.of(context);
                await ref.read(searchHistoryProvider.notifier).clear();
                messenger.showSnackBar(
                  const SnackBar(content: Text(UiStrings.historyCleared)),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _SearchBody extends StatelessWidget {
  const _SearchBody({
    required this.state,
    required this.nearby,
    required this.historyGroups,
    required this.onSelect,
    required this.onRetry,
    required this.onPickHistory,
    required this.onClearHistory,
  });

  final SearchState state;
  final NearbyState nearby;
  final List<SearchHistoryGroup> historyGroups;
  final Future<void> Function(GeoCandidate candidate) onSelect;
  final Future<void> Function() onRetry;
  final void Function(String query) onPickHistory;
  final VoidCallback onClearHistory;

  @override
  Widget build(BuildContext context) {
    if (state.results.isNotEmpty) {
      return RefreshIndicator(
        onRefresh: onRetry,
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(
            UiSpacing.lg,
            UiSpacing.sm,
            UiSpacing.lg,
            UiSpacing.xxl,
          ),
          physics: const AlwaysScrollableScrollPhysics(),
          itemCount: state.results.length,
          itemBuilder: (BuildContext context, int index) {
            final candidate = state.results[index];
            return Padding(
              padding: const EdgeInsets.only(bottom: UiSpacing.sm),
              child: _CandidateTile(
                candidate: candidate,
                onTap: () => onSelect(candidate),
              ),
            );
          },
        ),
      );
    }

    final showIdle = state.query.trim().isEmpty;
    return RefreshIndicator(
      onRefresh: onRetry,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          UiSpacing.lg,
          UiSpacing.sm,
          UiSpacing.lg,
          UiSpacing.xxl,
        ),
        children: <Widget>[
          // P2-11：输入框为空时，先给「附近城市」——比让用户想一个城市名更常用。
          if (showIdle && nearby.hasData) ...<Widget>[
            NearbyCitiesSection(nearby: nearby, onSelect: onSelect),
            const SizedBox(height: UiSpacing.lg),
          ],
          if (showIdle && historyGroups.isNotEmpty) ...<Widget>[
            SearchHistorySection(
              groups: historyGroups,
              onSelect: onPickHistory,
              onClear: onClearHistory,
            ),
            const SizedBox(height: UiSpacing.lg),
          ],
          SizedBox(
            height: MediaQuery.sizeOf(context).height * (showIdle ? 0.3 : 0.45),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(UiSpacing.xl),
                child: _SearchEmpty(state: state),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SearchEmpty extends StatelessWidget {
  const _SearchEmpty({required this.state});

  final SearchState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (state.hint != null && !state.isNegative) {
      return Text(
        state.hint!,
        style: theme.textTheme.bodyLarge?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
        textAlign: TextAlign.center,
      );
    }
    if (state.isNegative) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            Icons.search_off,
            size: 40,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: UiSpacing.md),
          Text(
            UiStrings.searchEmptyHint,
            style: theme.textTheme.bodyLarge,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: UiSpacing.xs),
          Text(
            UiStrings.searchPullRetry,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      );
    }
    return Text(
      state.query.isEmpty
          ? UiStrings.searchPlaceholder
          : UiStrings.searchEmptyHint,
      style: theme.textTheme.bodyLarge?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
      textAlign: TextAlign.center,
    );
  }
}

class _CandidateTile extends StatelessWidget {
  const _CandidateTile({required this.candidate, required this.onTap});

  final GeoCandidate candidate;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final population = _populationLabel(candidate.population);
    return PageCard(
      padding: EdgeInsets.zero,
      child: Semantics(
        button: true,
        label:
            '${candidate.name}，${candidate.subtitle}'
            '${population == null ? '' : '，$population'}',
        excludeSemantics: true,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: kMinTouchTarget),
            padding: const EdgeInsets.symmetric(
              horizontal: UiSpacing.md,
              vertical: UiSpacing.sm,
            ),
            child: Row(
              children: <Widget>[
                Icon(
                  Icons.location_city,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: UiSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        candidate.name,
                        style: theme.textTheme.titleMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (candidate.subtitle.isNotEmpty)
                        Text(
                          candidate.subtitle,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      if (population != null)
                        Text(
                          population,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          maxLines: 1,
                        ),
                    ],
                  ),
                ),
                const Icon(Icons.add),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String? _populationLabel(int? population) {
    if (population == null || population <= 0) return null;
    if (population >= 10000) {
      return '${UiStrings.searchPopulationPrefix}${(population / 10000).round()} 万';
    }
    return '${UiStrings.searchPopulationPrefix}$population';
  }
}
