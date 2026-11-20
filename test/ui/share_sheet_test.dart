// 分享面板（P2-6）——之前 0 覆盖。这里只测「面板打开后长什么样」和
// 「没有系统分享面板时不崩」；真机 ACTION_SEND 落地仍需设备验证。
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tianqi/core/units.dart';
import 'package:tianqi/domain/models/forecast_data.dart';
import 'package:tianqi/domain/models/location.dart';
import 'package:tianqi/domain/models/settings.dart';
import 'package:tianqi/domain/models/snapshot.dart';
import 'package:tianqi/domain/time/t01_time_base.dart';
import 'package:tianqi/domain/view/build_view_data.dart';
import 'package:tianqi/domain/view/view_data.dart';
import 'package:tianqi/ui/screens/share_sheet.dart';
import 'package:tianqi/ui/strings.dart';
import 'package:tianqi/ui/widgets/share_card.dart';

import '../fixtures/forecast_fixture.dart';

const int kNow = 1794671100;

const Location _location = Location(
  id: 'geo:30.294,120.164',
  name: '杭州',
  lat: 30.294,
  lon: 120.164,
  tz: 'Asia/Shanghai',
  admin1: '浙江',
  nameSource: LocationNameSource.geocode,
);

ViewData _view() => buildViewData(
  forecast: Section<ForecastData>(
    data: ForecastData.fromApiJson(
      validForecastJson(startTime: kNow - 7200, hours: 48, days: 10),
    ),
    fetchedAt: kNow,
  ),
  location: _location,
  settings: const AppSettings(units: UnitSet.metric),
  now: kNow,
  timeBase: TimeBase(),
);

Future<void> openSheet(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (BuildContext context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => showShareSheet(context, _view()),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('面板打开：预览卡片 + 分享按钮 + 隐私说明', (tester) async {
    await openSheet(tester);
    expect(tester.takeException(), isNull);

    expect(find.text(UiStrings.sharePreviewTitle), findsOneWidget);
    expect(find.byType(ShareCard), findsOneWidget);
    expect(
      find.widgetWithText(FilledButton, UiStrings.share),
      findsOneWidget,
    );
    // 隐私承诺要在用户点分享之前就写清楚（不含坐标、不上传）。
    expect(find.text(UiStrings.sharePrivacyNote), findsOneWidget);
  });

  testWidgets('点分享后按钮进入进行中状态（防连点重复分享）', (tester) async {
    await openSheet(tester);

    final button = find.widgetWithText(FilledButton, UiStrings.share);
    await tester.tap(button);
    // 只推进一帧：出图 + 调系统面板是真实异步，测试环境不会真的完成
    // （RenderRepaintBoundary.toImage 需要 runAsync），这里只验证同步状态。
    await tester.pump();
    expect(tester.takeException(), isNull);

    final sharing = tester.widget<FilledButton>(button);
    expect(
      sharing.onPressed,
      isNull,
      reason: '分享进行中必须禁用按钮，避免连点弹出两次分享面板',
    );

    // 卸载以丢弃未完成的出图任务。
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
