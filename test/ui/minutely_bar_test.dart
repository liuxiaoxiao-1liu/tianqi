// 分钟级降水条（W-14）——之前 0 覆盖。
// 重点：文案要读得懂（「未来 1 小时 · 25 分钟后停」）、读屏标签完整、
// 窄屏长文案不溢出（它是主屏最窄的一条，最容易挤出边界）。
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tianqi/ui/strings.dart';
import 'package:tianqi/ui/theme/tokens.dart';
import 'package:tianqi/ui/widgets/minutely_bar.dart';

Future<void> pumpBar(WidgetTester tester, String label, {double width = 360}) async {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: width,
            child: MinutelyBar(
              label: label,
              foreground: UiForeground.fromGradient(kNeutralGradient),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('文案：标题与结论同时出现', (tester) async {
    await pumpBar(tester, '25 分钟后雨停');
    expect(tester.takeException(), isNull);
    expect(find.textContaining(UiStrings.minutelyTitle), findsOneWidget);
    expect(find.textContaining('25 分钟后雨停'), findsOneWidget);
  });

  testWidgets('读屏标签包含标题与结论（不是只读「未来 1 小时」）', (tester) async {
    await pumpBar(tester, '持续 40 分钟');
    expect(
      find.bySemanticsLabel('${UiStrings.minutelyTitle}，持续 40 分钟'),
      findsOneWidget,
    );
  });

  testWidgets('窄屏 + 长文案：不溢出、最多两行', (tester) async {
    await pumpBar(
      tester,
      '未来 50 分钟有中雨，之后转小雨并在 1 小时内逐渐停止',
      width: 320,
    );
    expect(tester.takeException(), isNull, reason: '320dp 下不得溢出');

    final text = tester.widget<Text>(
      find.byWidgetPredicate((Widget w) => w is Text && w.maxLines == 2),
    );
    expect(text.overflow, TextOverflow.ellipsis);
  });
}
