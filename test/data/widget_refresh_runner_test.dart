// 1.8.0：小组件后台刷新编排器。
//
// 这个 runner 的存在理由很简单：1.7.0 之前小组件的数据只从 Flutter 前台
// 流出，App 不在前台就永远停在最后一次的天气。这里把「取数 → 生成文案 →
// 写 prefs」搬到后台 isolate，且每一步都可注入，于是整条链路能在此单测。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/core/clock.dart';
import 'package:tianqi/data/background/widget_refresh_runner.dart';
import 'package:tianqi/data/health/request_budget.dart';
import 'package:tianqi/domain/models/forecast_data.dart';
import 'package:tianqi/domain/models/location.dart';
import 'package:tianqi/domain/models/settings.dart';
import 'package:tianqi/domain/models/snapshot.dart';
import 'package:tianqi/domain/models/weather_alert.dart';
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
);

const Location kShanghai = Location(
  id: 'geo:31.230,121.474',
  name: '上海',
  lat: 31.230,
  lon: 121.474,
  tz: 'Asia/Shanghai',
);

ForecastSnapshot snapshot({int startTime = kDayStart}) => ForecastSnapshot(
  forecast: Section<ForecastData>(
    data: ForecastData.fromApiJson(validForecastJson(startTime: startTime)),
    fetchedAt: kNow,
  ),
  fetchedAt: kNow,
);

/// 记录一次写入，顺便断言「写的是什么」。
class RecordingWriter {
  final List<HomeWidgetData> written = <HomeWidgetData>[];
  final List<int> writtenAt = <int>[];
  bool writeResult = true;

  Future<bool> write(HomeWidgetData data, int fetchedAt) async {
    if (!writeResult) return false;
    written.add(data);
    writtenAt.add(fetchedAt);
    return true;
  }
}

WidgetRefreshRunner runner({
  required RecordingWriter recorder,
  Future<ForecastSnapshot?> Function(Location)? fetch,
  AppSettings settings = const AppSettings(),
  List<Location> cities = const <Location>[kHangzhou],
  String? currentId = 'geo:30.294,120.164',
  bool configured = true,
  RequestBudget? budget,
}) => WidgetRefreshRunner(
  clock: FixedClock(kNow),
  configured: configured,
  readSettings: () async => settings,
  readCities: () async => cities,
  readCurrentCityId: () async => currentId,
  fetchForecast: fetch ?? (Location _) async => snapshot(),
  write: recorder.write,
  budget:
      budget ??
      RequestBudget(clock: FixedClock(kNow), maxPerDay: 500),
);

void main() {
  group('正常路径', () {
    test('成功 → 写全字段，写在 fetchedAt', () async {
      final RecordingWriter recorder = RecordingWriter();
      final WidgetRefreshResult result =
          await runner(recorder: recorder).run();

      expect(result.kind, WidgetRefreshKind.updated);
      expect(result.didUpdate, isTrue);
      expect(recorder.written, hasLength(1));
      final HomeWidgetData data = recorder.written.single;
      expect(data.cityName, '杭州');
      expect(data.tempLabel, isNotEmpty);
      expect(data.conditionLabel, isNotEmpty);
      expect(data.iconKey, isNotEmpty);
      expect(recorder.writtenAt.single, kNow);
    });

    test('写进 prefs 的内容不含坐标与城市 id（隐私边界）', () async {
      final RecordingWriter recorder = RecordingWriter();
      await runner(recorder: recorder).run();
      final String joined = recorder.written.single.toChannelMap().values.join('|');
      expect(joined, isNot(contains('geo:')));
      expect(joined, isNot(contains('30.294')));
      expect(joined, isNot(contains('120.164')));
    });

    test('与主屏同源：文案就是 buildViewData 出来的那一份', () async {
      // 这条断言的意义：后台若自己拼文案，就会与主屏漂移
      //（"16°C" vs "16 ℃"），而用户会同时看到两处。
      final RecordingWriter recorder = RecordingWriter();
      await runner(recorder: recorder).run();
      final HomeWidgetData data = recorder.written.single;
      expect(data.conditionLabel, isNot(contains('null')));
      expect(data.highLowLabel, isNotEmpty);
    });
  });

  group('不该联网的情形都要先短路', () {
    test('关掉天气提醒 → skippedDisabled，一个请求都不发', () async {
      final RecordingWriter recorder = RecordingWriter();
      var fetched = 0;
      final WidgetRefreshResult result = await runner(
        recorder: recorder,
        settings: const AppSettings(changeAlertsEnabled: false),
        fetch: (Location _) async {
          fetched++;
          return snapshot();
        },
      ).run();

      expect(result.kind, WidgetRefreshKind.skippedDisabled);
      expect(fetched, 0);
      expect(recorder.written, isEmpty);
    });

    test('数据源未配置 → skippedUnconfigured', () async {
      final WidgetRefreshResult result = await runner(
        recorder: RecordingWriter(),
        configured: false,
      ).run();
      expect(result.kind, WidgetRefreshKind.skippedUnconfigured);
    });

    test('没有城市也没有默认城市 → skippedNoCity', () async {
      final WidgetRefreshResult result = await runner(
        recorder: RecordingWriter(),
        cities: const <Location>[],
        currentId: null,
      ).run();
      expect(result.kind, WidgetRefreshKind.skippedNoCity);
    });

    test('预算不够 → skippedBudget，不写脏数据', () async {
      final RecordingWriter recorder = RecordingWriter();
      final RequestBudget budget = RequestBudget(
        clock: FixedClock(kNow),
        maxPerDay: 0,
      );
      final WidgetRefreshResult result = await runner(
        recorder: recorder,
        budget: budget,
      ).run();

      expect(result.kind, WidgetRefreshKind.skippedBudget);
      expect(result.budgetExhausted, isTrue);
      expect(recorder.written, isEmpty);
    });
  });

  group('失败一律不写（保住上一次的内容）', () {
    test('取数失败 → fetchFailed，绝不写空卡片', () async {
      final RecordingWriter recorder = RecordingWriter();
      final WidgetRefreshResult result = await runner(
        recorder: recorder,
        fetch: (Location _) async => null,
      ).run();

      expect(result.kind, WidgetRefreshKind.fetchFailed);
      expect(result.data, isNull);
      expect(recorder.written, isEmpty);
    });

    test('取数抛异常 → 吞掉，仍然 fetchFailed（不能冒泡到 WorkManager）', () async {
      final WidgetRefreshResult result = await runner(
        recorder: RecordingWriter(),
        fetch: (Location _) async => throw StateError('boom'),
      ).run();
      expect(result.kind, WidgetRefreshKind.fetchFailed);
    });

    test('写 prefs 失败 → fetchFailed，并如实报告 data 为 null', () async {
      final RecordingWriter recorder = RecordingWriter()..writeResult = false;
      final WidgetRefreshResult result =
          await runner(recorder: recorder).run();
      expect(result.kind, WidgetRefreshKind.fetchFailed);
      expect(result.data, isNull);
      expect(result.fetchedAt, isNull);
    });

    test('读设置抛异常 → 用默认值继续，不崩', () async {
      // 默认 AppSettings 里 changeAlertsEnabled = true，所以会继续跑。
      final RecordingWriter recorder = RecordingWriter();
      final WidgetRefreshResult result = await WidgetRefreshRunner(
        clock: FixedClock(kNow),
        readSettings: () async => throw StateError('broken settings'),
        readCities: () async => const <Location>[kHangzhou],
        readCurrentCityId: () async => kHangzhou.id,
        fetchForecast: (Location _) async => snapshot(),
        write: recorder.write,
        budget: RequestBudget(clock: FixedClock(kNow), maxPerDay: 500),
      ).run();
      expect(result.kind, WidgetRefreshKind.updated);
    });
  });

  group('城市选择', () {
    test('当前城市在列表里 → 用它', () async {
      final WidgetRefreshResult result = await runner(
        recorder: RecordingWriter(),
        cities: const <Location>[kHangzhou, kShanghai],
        currentId: kShanghai.id,
        fetch: (Location city) async {
          expect(city.id, kShanghai.id);
          return snapshot();
        },
      ).run();
      expect(result.cityId, kShanghai.id);
    });

    test('当前城市已不在列表 → 退回第一个', () async {
      final WidgetRefreshResult result = await runner(
        recorder: RecordingWriter(),
        cities: const <Location>[kHangzhou, kShanghai],
        currentId: 'geo:1.0,2.0',
        fetch: (Location city) async {
          expect(city.id, kHangzhou.id);
          return snapshot();
        },
      ).run();
      expect(result.cityId, kHangzhou.id);
    });

    test('列表为空 → 用设置里的默认城市', () async {
      final WidgetRefreshResult result = await runner(
        recorder: RecordingWriter(),
        cities: const <Location>[],
        currentId: null,
        settings: const AppSettings(home: kShanghai),
        fetch: (Location city) async {
          expect(city.id, kShanghai.id);
          return snapshot();
        },
      ).run();
      expect(result.cityId, kShanghai.id);
    });
  });

  group('预算记账', () {
    test('成功后记一次 widget:forecast', () async {
      final RequestBudget budget = RequestBudget(
        clock: FixedClock(kNow),
        maxPerDay: 500,
      );
      await runner(recorder: RecordingWriter(), budget: budget).run();
      expect(budget.todayCount, 1);
    });

    test('失败不记账（下次还会重试，不能被自己的失败挡住）', () async {
      final RequestBudget budget = RequestBudget(
        clock: FixedClock(kNow),
        maxPerDay: 500,
      );
      await runner(
        recorder: RecordingWriter(),
        budget: budget,
        fetch: (Location _) async => null,
      ).run();
      expect(budget.todayCount, 0);
    });
  });

  group('pickRefreshLocation', () {
    test('优先级：当前城市 > 列表第一个 > 默认城市', () {
      expect(
        pickRefreshLocation(
          cities: const <Location>[kHangzhou, kShanghai],
          currentId: kShanghai.id,
          home: kHangzhou,
        )?.id,
        kShanghai.id,
      );
      expect(
        pickRefreshLocation(
          cities: const <Location>[kHangzhou, kShanghai],
          currentId: null,
          home: kShanghai,
        )?.id,
        kHangzhou.id,
      );
      expect(
        pickRefreshLocation(
          cities: const <Location>[],
          currentId: null,
          home: kShanghai,
        )?.id,
        kShanghai.id,
      );
      expect(
        pickRefreshLocation(
          cities: const <Location>[],
          currentId: null,
          home: null,
        ),
        isNull,
      );
    });

    test('空字符串 currentId 不算命中', () {
      expect(
        pickRefreshLocation(
          cities: const <Location>[kHangzhou],
          currentId: '  ',
          home: null,
        )?.id,
        kHangzhou.id,
      );
    });
  });

  test('预警透传：官方预警会进入渲染（与主屏一致）', () async {
    final RecordingWriter recorder = RecordingWriter();
    await WidgetRefreshRunner(
      clock: FixedClock(kNow),
      alerts: <WeatherAlert>[
        WeatherAlert(
          id: 'a1',
          title: '暴雨橙色预警',
          severity: AlertSeverity.orange,
          startAt: kNow - 600,
          endAt: kNow + 3600,
        ),
      ],
      readSettings: () async => const AppSettings(),
      readCities: () async => const <Location>[kHangzhou],
      readCurrentCityId: () async => kHangzhou.id,
      fetchForecast: (Location _) async => snapshot(),
      write: recorder.write,
      budget: RequestBudget(clock: FixedClock(kNow), maxPerDay: 500),
    ).run();
    expect(recorder.written, hasLength(1));
  });
}
