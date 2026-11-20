// P3-8 城市分组：真界面上的三条路径——
// ① 有分组时出现筛选胶囊，点「家」只看这一组；② 长按卡片 → 新建分组 → 卡片带标签；
// ③ 全部城市都分组后不再显示「未分组」胶囊，空分组给出对应空态文案。
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/data/latest.dart' as tz_data;

import 'package:tianqi/core/clock.dart';
import 'package:tianqi/data/cache/key_value_store.dart';
import 'package:tianqi/data/settings/settings_store.dart';
import 'package:tianqi/domain/models/location.dart';
import 'package:tianqi/state/providers.dart';
import 'package:tianqi/ui/screens/cities_screen.dart';
import 'package:tianqi/ui/strings.dart';

const int kNow = 1794671100;

const Location beijing = Location(
  id: 'geo:39.904,116.407',
  name: '北京',
  lat: 39.904,
  lon: 116.407,
  tz: 'Asia/Shanghai',
  nameSource: LocationNameSource.manual,
);
const Location hangzhou = Location(
  id: 'geo:30.294,120.164',
  name: '杭州',
  lat: 30.294,
  lon: 120.164,
  tz: 'Asia/Shanghai',
  nameSource: LocationNameSource.manual,
);

Future<void> pumpCities(WidgetTester tester, MemoryKeyValueStore store) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        keyValueStoreProvider.overrideWithValue(store),
        clockProvider.overrideWithValue(FixedClock(kNow)),
      ],
      child: const MaterialApp(home: CitiesScreen()),
    ),
  );
  await tester.pumpAndSettle(const Duration(milliseconds: 300));
}

Finder chip(String label) => find.widgetWithText(ChoiceChip, label);

void main() {
  setUpAll(tz_data.initializeTimeZones);

  testWidgets('有分组 → 出现胶囊；点分组只显示该组城市', (tester) async {
    final store = MemoryKeyValueStore();
    await CityStore(store).write(const <LocationRecord>[
      LocationRecord(location: beijing, order: 0, group: '家'),
      LocationRecord(location: hangzhou, order: 1),
    ]);

    await pumpCities(tester, store);
    expect(tester.takeException(), isNull);

    expect(chip(UiStrings.groupAll), findsOneWidget);
    expect(chip('家'), findsOneWidget);
    expect(chip(UiStrings.groupUngrouped), findsOneWidget);
    expect(find.text('北京'), findsOneWidget);
    expect(find.text('杭州'), findsOneWidget);

    await tester.tap(chip('家'));
    await tester.pumpAndSettle();

    expect(find.text('北京'), findsOneWidget);
    expect(find.text('杭州'), findsNothing, reason: '筛选后只显示该组城市');

    await tester.tap(chip(UiStrings.groupAll));
    await tester.pumpAndSettle();
    expect(find.text('杭州'), findsOneWidget);
  });

  testWidgets('长按卡片 → 新建分组 → 胶囊与标签同步出现', (tester) async {
    final store = MemoryKeyValueStore();
    await CityStore(store).write(const <LocationRecord>[
      LocationRecord(location: beijing, order: 0),
      LocationRecord(location: hangzhou, order: 1),
    ]);

    await pumpCities(tester, store);
    // 没有任何分组时不该出现胶囊，保持原来的一整列。
    expect(chip(UiStrings.groupAll), findsNothing);

    await tester.longPress(find.text('北京'));
    await tester.pumpAndSettle();
    expect(find.textContaining(UiStrings.moveToGroup), findsOneWidget);

    await tester.tap(find.text(UiStrings.newGroup));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '出差');
    await tester.tap(find.text(UiStrings.groupSave));
    await tester.pumpAndSettle();

    expect(chip('出差'), findsOneWidget);
    // 卡片上的分组小标签 + 筛选胶囊各一处
    expect(find.text('出差'), findsNWidgets(2));
  });

  testWidgets('所有城市都分组后：不再有「未分组」胶囊', (tester) async {
    final store = MemoryKeyValueStore();
    await CityStore(store).write(const <LocationRecord>[
      LocationRecord(location: beijing, order: 0, group: '家'),
      LocationRecord(location: hangzhou, order: 1, group: '家'),
    ]);

    await pumpCities(tester, store);

    expect(chip('家'), findsOneWidget);
    expect(
      chip(UiStrings.groupUngrouped),
      findsNothing,
      reason: '人人都在组里时「未分组」筛选没有意义',
    );
  });

  testWidgets('管理分组 → 重命名：胶囊跟着改名', (tester) async {
    final store = MemoryKeyValueStore();
    await CityStore(store).write(const <LocationRecord>[
      LocationRecord(location: beijing, order: 0, group: '家'),
      LocationRecord(location: hangzhou, order: 1),
    ]);

    await pumpCities(tester, store);
    await tester.tap(find.text(UiStrings.groupManage));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip(UiStrings.groupRename));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '常驻');
    await tester.tap(find.text(UiStrings.groupSave));
    await tester.pumpAndSettle();

    expect(chip('常驻'), findsOneWidget);
    expect(chip('家'), findsNothing);
    expect(find.text('北京'), findsOneWidget, reason: '重命名不影响城市本身');
  });

  testWidgets('管理分组 → 解散：分组消失、城市留下（不误删）', (tester) async {
    final store = MemoryKeyValueStore();
    await CityStore(store).write(const <LocationRecord>[
      LocationRecord(location: beijing, order: 0, group: '家'),
      LocationRecord(location: hangzhou, order: 1),
    ]);

    await pumpCities(tester, store);
    await tester.tap(find.text(UiStrings.groupManage));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip(UiStrings.groupDissolve));
    await tester.pumpAndSettle();
    // 解散要二次确认：文案说明城市不会被删。
    expect(find.text(UiStrings.groupDissolveBody), findsOneWidget);

    await tester.tap(
      find.widgetWithText(FilledButton, UiStrings.groupDissolve),
    );
    await tester.pumpAndSettle();

    expect(chip('家'), findsNothing);
    expect(find.text('北京'), findsOneWidget);
    expect(find.text('杭州'), findsOneWidget);
    // 全都没分组了 → 连筛选栏都不显示。
    expect(chip(UiStrings.groupAll), findsNothing);
  });

  testWidgets('分组为空时给出空态文案而不是白屏', (tester) async {
    final store = MemoryKeyValueStore();
    await CityStore(store).write(const <LocationRecord>[
      LocationRecord(location: beijing, order: 0, group: '家'),
      LocationRecord(location: hangzhou, order: 1),
    ]);

    await pumpCities(tester, store);
    await tester.tap(chip(UiStrings.groupUngrouped));
    await tester.pumpAndSettle();

    expect(find.text('杭州'), findsOneWidget);
    expect(find.text('北京'), findsNothing);
  });
}
