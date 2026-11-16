// 主屏区块：生活指数（P2-4）。源缺失时整块不渲染（S-02 能力位缺失的约定）。
import '../material.dart';
import '../strings.dart';
import '../theme/tokens.dart';
import '../../domain/view/view_data.dart';
import 'glass_card.dart';
import 'section_title.dart';

/// 生活指数卡片：类型 + 等级文案 + 官方建议。
class LifeIndexCard extends StatelessWidget {
  const LifeIndexCard({
    required this.items,
    required this.foreground,
    super.key,
  });

  final List<LifeIndexView> items;
  final UiForeground foreground;

  /// 一屏最多展示多少个：和风一次给 8 类，全铺会把页面拉得很长。
  static const int maxVisible = 6;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final visible = items.take(maxVisible).toList();

    return GlassCard(
      foreground: foreground,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SectionTitle(title: UiStrings.lifeIndexTitle, foreground: foreground),
          const SizedBox(height: UiSpacing.md),
          // 两列：类型名在上、等级文案在下；正文只保留两行，避免一屏全是字。
          LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final columnWidth = (constraints.maxWidth - UiSpacing.md) / 2;
              return Wrap(
                spacing: UiSpacing.md,
                runSpacing: UiSpacing.md,
                children: <Widget>[
                  for (final item in visible)
                    SizedBox(
                      width: columnWidth,
                      child: Semantics(
                        excludeSemantics: true,
                        label: '${item.name}，${item.category}'
                            '${item.text.isEmpty ? '' : '，${item.text}'}',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              item.name,
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: foreground.secondary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: UiSpacing.xxs),
                            Text(
                              item.category,
                              style: theme.textTheme.titleSmall?.copyWith(
                                color: item.isStrong
                                    ? Theme.of(context).colorScheme.primary
                                    : foreground.primary,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (item.text.isNotEmpty) ...<Widget>[
                              const SizedBox(height: UiSpacing.xxs),
                              Text(
                                item.text,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: foreground.secondary,
                                  height: 1.4,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
