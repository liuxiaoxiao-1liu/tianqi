// 预警条与预警详情页（S-07 / P3-7 / E-05）——这两块之前是 0 覆盖。
//
// 断言的重点不是「能不能渲染」，而是三件容易悄悄坏掉的事：
// ① 无预警不占位；② 超过 3 条要告诉用户还有几条；③ 严重级必须有**可见文字**
// （只靠底色区分红/橙/黄，红绿色盲看不出差别）；④ 点开能看到正文与官方发布信息。
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:tianqi/data/cache/key_value_store.dart';
import 'package:tianqi/domain/models/weather_alert.dart';
import 'package:tianqi/domain/view/view_data.dart';
import 'package:tianqi/state/providers.dart';
import 'package:tianqi/ui/screens/alert_detail_screen.dart';
import 'package:tianqi/ui/strings.dart';
import 'package:tianqi/ui/theme/tokens.dart';
import 'package:tianqi/ui/widgets/alert_banner.dart';

AlertView alert({
  String title = '杭州市气象台发布暴雨橙色预警',
  AlertSeverity severity = AlertSeverity.orange,
  String colorKey = 'alert.orange',
  String source = '杭州市气象台',
  String description = '预计未来 6 小时降雨量将达 50 毫米以上，请注意防范。',
  int endAt = 0,
  int? issuedAt,
  String eventCode = '1003',
}) => AlertView(
  title: title,
  severity: severity,
  colorKey: colorKey,
  source: source,
  description: description,
  endAt: endAt,
  issuedAt: issuedAt,
  eventCode: eventCode,
);

Future<void> pumpList(WidgetTester tester, List<AlertView> alerts) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        keyValueStoreProvider.overrideWithValue(MemoryKeyValueStore()),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: AlertList(
            alerts: alerts,
            foreground: UiForeground.fromGradient(kNeutralGradient),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('无预警：整条不渲染、不占位', (tester) async {
    await pumpList(tester, const <AlertView>[]);
    expect(find.byType(AlertBanner), findsNothing);
    // 也不能留「+N 条预警未显示」这类残留文案。
    expect(find.textContaining('未显示'), findsNothing);
  });

  testWidgets('多条预警：最多显示 3 条，并注明还有几条没显示', (tester) async {
    final alerts = <AlertView>[
      for (var i = 0; i < 5; i++)
        alert(title: '预警 $i', description: '正文 $i'),
    ];
    await pumpList(tester, alerts);

    expect(find.byType(AlertBanner), findsNWidgets(3));
    expect(find.text('+2 条预警未显示'), findsOneWidget);
  });

  testWidgets('严重级有可见文字（E-05：颜色不单独承载信息）', (tester) async {
    await pumpList(tester, <AlertView>[
      alert(severity: AlertSeverity.red, colorKey: 'alert.red', title: '暴雨红色预警'),
    ]);

    expect(find.text('红色预警'), findsOneWidget, reason: '色盲用户也要能看出严重级');
    expect(find.text('暴雨红色预警'), findsOneWidget);
    expect(find.textContaining('发布：杭州市气象台'), findsOneWidget);
  });

  testWidgets('点击预警条 → 详情页展示正文与官方发布信息', (tester) async {
    await pumpList(tester, <AlertView>[
      alert(
        description: '预计未来 6 小时降雨量将达 50 毫米以上，请注意防范。',
        issuedAt: 1794671100,
        endAt: 1794680000,
        eventCode: '1003',
      ),
    ]);

    await tester.tap(find.byType(AlertBanner));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDetailScreen), findsOneWidget);
    expect(find.text(UiStrings.alertDetailTitle), findsOneWidget);
    expect(find.text('预计未来 6 小时降雨量将达 50 毫米以上，请注意防范。'), findsOneWidget);
    expect(find.textContaining('发布：杭州市气象台'), findsOneWidget);
    expect(find.text('1003'), findsOneWidget, reason: '预警类型（事件码）要显示');
    expect(find.text(UiStrings.alertForwardNote), findsOneWidget);
  });

  testWidgets('详情页：无正文 / 无有效期时给出明确说明，不留空白', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          keyValueStoreProvider.overrideWithValue(MemoryKeyValueStore()),
        ],
        child: MaterialApp(
          home: AlertDetailScreen(
            alert: alert(description: '', endAt: 0, issuedAt: null),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(UiStrings.alertNoContent), findsOneWidget);
    // 发布时间与有效期都未知 → 两处都是占位符，而不是 1970 年。
    expect(find.text(UiStrings.dash), findsNWidgets(2));
  });
}
