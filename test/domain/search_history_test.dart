// P2-11「最近搜索」：合并去重、按时间分组、持久化、UI。
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tianqi/data/cache/key_value_store.dart';
import 'package:tianqi/data/settings/search_history_store.dart';
import 'package:tianqi/domain/search/history.dart';
import 'package:tianqi/ui/strings.dart';
import 'package:tianqi/ui/widgets/search_history_section.dart';

const int kNow = 1794671100;

void main() {
  group('合并', () {
    test('同名（忽略大小写）去重并提到最前，保留先后', () {
      final first = mergeSearchHistory(const [], '杭州', now: kNow);
      final second = mergeSearchHistory(first, '上海', now: kNow + 10);
      final third = mergeSearchHistory(second, ' 杭州 ', now: kNow + 20);

      expect(third.map((e) => e.query).toList(), <String>['杭州', '上海']);
      expect(third.first.at, kNow + 20);
    });

    test('超过上限截断到 20 条', () {
      var entries = <SearchHistoryEntry>[];
      for (var i = 0; i < 30; i++) {
        entries = mergeSearchHistory(entries, '城市$i', now: kNow + i);
      }
      expect(entries, hasLength(kSearchHistoryCapacity));
      expect(entries.first.query, '城市29');
    });

    test('空输入不写历史', () {
      expect(mergeSearchHistory(const [], '   ', now: kNow), isEmpty);
    });
  });

  group('分组', () {
    test('按本机日界线分为今天 / 昨天 / 更早', () {
      final now = DateTime(2026, 11, 16, 12).millisecondsSinceEpoch ~/ 1000;
      DateTime at(int y, int m, int d, int h) =>
          DateTime(y, m, d, h);
      final entries = <SearchHistoryEntry>[
        SearchHistoryEntry(
          query: '今天',
          at: at(2026, 11, 16, 9).millisecondsSinceEpoch ~/ 1000,
        ),
        SearchHistoryEntry(
          query: '昨天',
          at: at(2026, 11, 15, 20).millisecondsSinceEpoch ~/ 1000,
        ),
        SearchHistoryEntry(
          query: '更早',
          at: at(2026, 10, 1, 8).millisecondsSinceEpoch ~/ 1000,
        ),
      ];

      final groups = groupSearchHistory(entries, now: now);
      expect(groups.map((g) => g.bucket).toList(), HistoryBucket.values);
      expect(groups[0].entries.single.query, '今天');
      expect(groups[1].entries.single.query, '昨天');
      expect(groups[2].entries.single.query, '更早');
    });

    test('空历史 → 空分组（不渲染标题）', () {
      expect(groupSearchHistory(const [], now: kNow), isEmpty);
    });
  });

  group('持久化', () {
    test('写入 → 读出 → 清空', () async {
      final store = MemoryKeyValueStore();
      final history = SearchHistoryStore(store);

      await history.write(<SearchHistoryEntry>[
        SearchHistoryEntry(query: '杭州', at: kNow),
      ]);
      final read = await history.read();
      expect(read.single.query, '杭州');

      await history.clear();
      expect(await history.read(), isEmpty);
    });

    test('损坏数据 → 空列表（不让历史把搜索页搞崩）', () async {
      final store = MemoryKeyValueStore(<String, String>{
        'search:history': 'not-json',
      });
      expect(await SearchHistoryStore(store).read(), isEmpty);
    });
  });

  group('UI', () {
    testWidgets('分组标题 + 胶囊 + 清空按钮', (tester) async {
      String? picked;
      var cleared = false;
      final groups = <SearchHistoryGroup>[
        SearchHistoryGroup(
          bucket: HistoryBucket.today,
          entries: const <SearchHistoryEntry>[
            SearchHistoryEntry(query: '杭州', at: kNow),
          ],
        ),
        SearchHistoryGroup(
          bucket: HistoryBucket.earlier,
          entries: const <SearchHistoryEntry>[
            SearchHistoryEntry(query: '成都', at: kNow - 30 * 86400),
          ],
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SearchHistorySection(
              groups: groups,
              onSelect: (String q) => picked = q,
              onClear: () => cleared = true,
            ),
          ),
        ),
      );

      expect(find.text(UiStrings.recentSearches), findsOneWidget);
      expect(find.text(UiStrings.historyToday), findsOneWidget);
      expect(find.text(UiStrings.historyEarlier), findsOneWidget);
      expect(find.text('杭州'), findsOneWidget);
      expect(find.text('成都'), findsOneWidget);

      await tester.tap(find.widgetWithText(ActionChip, '杭州'));
      expect(picked, '杭州');

      await tester.tap(find.text(UiStrings.clearHistory));
      expect(cleared, isTrue);
    });

    testWidgets('没有历史时不渲染', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SearchHistorySection(
              groups: const <SearchHistoryGroup>[],
              onSelect: (String q) {},
              onClear: () {},
            ),
          ),
        ),
      );
      expect(find.text(UiStrings.recentSearches), findsNothing);
    });
  });
}
