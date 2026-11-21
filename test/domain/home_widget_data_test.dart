// P2-3：桌面小组件数据只含展示文案，不含坐标/城市 id。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/models/forecast_data.dart';
import 'package:tianqi/domain/models/location.dart';
import 'package:tianqi/domain/models/settings.dart';
import 'package:tianqi/domain/models/snapshot.dart';
import 'package:tianqi/domain/time/t01_time_base.dart';
import 'package:tianqi/domain/view/build_view_data.dart';
import 'package:tianqi/domain/view/view_data.dart';
import 'package:tianqi/domain/widgets/home_widget_data.dart';

import '../fixtures/forecast_fixture.dart';

const int kDayStart = 1794672000;
const int kNow = kDayStart + 10 * 3600;

const Location kHangzhou = Location(
  id: 'geo:30.294,120.164',
  name: '杭州',
  lat: 30.294,
  lon: 120.164,
  tz: 'Asia/Shanghai',
  admin1: '浙江',
);

ViewData fixtureView() => buildViewData(
  forecast: Section<ForecastData>(
    data: ForecastData.fromApiJson(validForecastJson(startTime: kDayStart)),
    fetchedAt: kNow,
  ),
  location: kHangzhou,
  settings: const AppSettings(),
  now: kNow,
  timeBase: TimeBase(),
);

void main() {
  test('从 ViewData 派生展示文案与 W-03 图标键', () {
    final ViewData view = fixtureView();
    final HomeWidgetData data = HomeWidgetData.fromView(view);

    expect(data.cityName, view.cityName);
    expect(data.tempLabel, view.tempLabel);
    expect(data.conditionLabel, view.conditionLabel);
    expect(data.highLowLabel, view.highLowLabel);
    expect(data.updatedLabel, view.updatedLabel);
    expect(data.iconKey, isNotEmpty);
    expect(data.isComplete, isTrue);
  });

  test('通道入参只有展示字段，绝不含坐标/城市 id', () {
    final Map<String, String> map = HomeWidgetData.fromView(fixtureView())
        .toChannelMap();

    expect(map.keys.toSet(), <String>{
      'city',
      'temp',
      'condition',
      'highLow',
      'updated',
      'icon',
      'isDay',
    });
    final String flattened = map.entries
        .map((MapEntry<String, String> e) => '${e.key}=${e.value}')
        .join('&');
    expect(flattened, isNot(contains('30.294')));
    expect(flattened, isNot(contains('120.164')));
    expect(flattened, isNot(contains('geo:')));
    expect(flattened, isNot(contains('lat')));
    expect(flattened, isNot(contains('lon')));
  });

  test('字段缺失时不完整，原生侧保留上一次内容', () {
    const HomeWidgetData empty = HomeWidgetData(
      cityName: '',
      tempLabel: '16°C',
      conditionLabel: '阴',
      highLowLabel: '',
      updatedLabel: '',
      iconKey: 'overcast',
      isDay: true,
    );
    const HomeWidgetData noTemp = HomeWidgetData(
      cityName: '杭州',
      tempLabel: '',
      conditionLabel: '阴',
      highLowLabel: '',
      updatedLabel: '',
      iconKey: 'overcast',
      isDay: true,
    );

    expect(empty.isComplete, isFalse);
    expect(noTemp.isComplete, isFalse);
  });
}
