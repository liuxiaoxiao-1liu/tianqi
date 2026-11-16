// 搜索页「附近城市」（P2-11）：横排胶囊，已添加的置灰不可点。
import '../material.dart';
import '../strings.dart';
import '../theme/tokens.dart';
import '../../domain/models/geocandidate.dart';
import '../../state/nearby_notifier.dart';

class NearbyCitiesSection extends StatelessWidget {
  const NearbyCitiesSection({
    required this.nearby,
    required this.onSelect,
    super.key,
  });

  final NearbyState nearby;
  final Future<void> Function(GeoCandidate candidate) onSelect;

  @override
  Widget build(BuildContext context) {
    // 自己守一道：没有数据就什么都不占（调用方可能忘了判断）。
    if (!nearby.hasData) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final cities = nearby.cities.take(6).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          UiStrings.nearbyTitle,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: UiSpacing.sm),
        Wrap(
          spacing: UiSpacing.sm,
          runSpacing: UiSpacing.xs,
          children: <Widget>[
            for (final item in cities)
              ActionChip(
                label: Text(
                  item.alreadyAdded
                      ? '${item.displayName} · ${UiStrings.nearbyAlreadyAdded}'
                      : item.displayName,
                ),
                onPressed: item.alreadyAdded
                    ? null
                    : () => onSelect(item.candidate),
              ),
          ],
        ),
      ],
    );
  }
}

