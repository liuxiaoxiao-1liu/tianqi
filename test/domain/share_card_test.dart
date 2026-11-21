// P2-6 分享卡片：内容正确、且**不含坐标**（隐私承诺不能靠分享图破功）。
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
import 'package:tianqi/ui/strings.dart';
import 'package:tianqi/ui/widgets/share_card.dart';

import '../fixtures/forecast_fixture.dart';

const int kNow = 1794671100;
const double kLat = 30.294;
const double kLon = 120.164;

const Location _location = Location(
  id: 'geo:30.294,120.164',
  name: '杭州',
  lat: kLat,
  lon: kLon,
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

void main() {
  test('分享文字含城市/温度/天气/体感/建议/更新时间，但不含坐标', () {
    final view = _view();
    final text = shareTextFor(view);

    expect(text, contains('浙江·杭州'));
    expect(text, contains('°C'));
    expect(text, contains(UiStrings.appTitle));
    expect(text, contains(view.feelsLabel));
    expect(text, contains(view.updatedLabel));
    if (view.advice.isNotEmpty) {
      expect(text, contains(view.advice.first));
    }
    // 硬约束：坐标不出现在分享文本里（任一常见格式）。
    expect(text, isNot(contains('30.29')));
    expect(text, isNot(contains('120.16')));
    expect(text, isNot(contains('$kLat')));
    expect(text, isNot(contains('$kLon')));
    expect(text, isNot(contains('geo:')));
  });

  testWidgets('卡片渲染城市、温度、高低温与署名，且不含坐标', (tester) async {
    final view = _view();
    final RegExpMatch temp = RegExp(r'^(-?\d+(?:\.\d+)?)(.*)$')
        .firstMatch(view.tempLabel)!;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: ShareCard(
              view: view,
              colors: const <Color>[Color(0xFF3A7BD5), Color(0xFF6AA6E8)],
            ),
          ),
        ),
      ),
    );

    expect(find.text('浙江·杭州'), findsOneWidget);
    // 温度按主屏的排版拆成「数字 + 单位」两段。
    expect(find.text(temp.group(1)!), findsOneWidget);
    expect(find.text(temp.group(2)!), findsOneWidget);
    expect(find.text(view.conditionLabel), findsOneWidget);
    expect(find.text(view.highLowLabel), findsOneWidget);
    expect(find.text(UiStrings.appTitle), findsOneWidget);
    expect(find.text(UiStrings.shareCardFooter), findsOneWidget);

    // 卡片上不能出现任何坐标片段。
    expect(find.textContaining('30.29'), findsNothing);
    expect(find.textContaining('120.16'), findsNothing);
  });
}
