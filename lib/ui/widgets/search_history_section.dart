// 搜索页「最近搜索」（P2-11）：按今天/昨天/更早分组，可一键清空。
import '../material.dart';
import '../strings.dart';
import '../theme/tokens.dart';
import '../../domain/search/history.dart';

class SearchHistorySection extends StatelessWidget {
  const SearchHistorySection({
    required this.groups,
    required this.onSelect,
    required this.onClear,
    super.key,
  });

  final List<SearchHistoryGroup> groups;
  final void Function(String query) onSelect;
  final VoidCallback onClear;

  static String labelOf(HistoryBucket bucket) => switch (bucket) {
    HistoryBucket.today => UiStrings.historyToday,
    HistoryBucket.yesterday => UiStrings.historyYesterday,
    HistoryBucket.earlier => UiStrings.historyEarlier,
  };

  @override
  Widget build(BuildContext context) {
    if (groups.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                UiStrings.recentSearches,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            TextButton(
              onPressed: onClear,
              style: TextButton.styleFrom(
                minimumSize: const Size(0, kMinTouchTarget),
                padding: const EdgeInsets.symmetric(horizontal: UiSpacing.sm),
              ),
              child: const Text(UiStrings.clearHistory),
            ),
          ],
        ),
        for (final group in groups) ...<Widget>[
          const SizedBox(height: UiSpacing.xs),
          Text(
            labelOf(group.bucket),
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: UiSpacing.xs),
          Wrap(
            spacing: UiSpacing.sm,
            runSpacing: UiSpacing.xs,
            children: <Widget>[
              for (final entry in group.entries)
                ActionChip(
                  avatar: const Icon(Icons.history, size: 16),
                  label: Text(entry.query),
                  onPressed: () => onSelect(entry.query),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
