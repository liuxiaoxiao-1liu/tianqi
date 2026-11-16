// 主屏状态编排（C-09 页面状态合成 / C-03 SWR / T-04 部分成功合并）在 WeatherNotifier 上的端到端测试。
//
// 不 mock 网络库内部：注入假 WeatherProvider + 内存缓存 + FixedClock，走真实编排路径。
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:tianqi/core/clock.dart';
import 'package:tianqi/core/result.dart';
import 'package:tianqi/data/cache/cache_store.dart';
import 'package:tianqi/data/cache/key_value_store.dart';
import 'package:tianqi/data/health/request_budget.dart';
import 'package:tianqi/data/location/position_source.dart';
import 'package:tianqi/data/repository/weather_repository.dart';
import 'package:tianqi/domain/models/air_quality.dart';
import 'package:tianqi/domain/cache_policy/c01_cache_key.dart';
import 'package:tianqi/domain/models/forecast_data.dart';
import 'package:tianqi/domain/models/geo_point.dart';
import 'package:tianqi/domain/models/location.dart';
import 'package:tianqi/domain/models/minutely_point.dart';
import 'package:tianqi/domain/models/page_state.dart';
import 'package:tianqi/domain/models/snapshot.dart';
import 'package:tianqi/domain/models/weather_alert.dart';
import 'package:tianqi/state/providers.dart';
import 'package:tianqi/state/weather_notifier.dart';

import '../fixtures/fake_provider.dart';
import '../fixtures/forecast_fixture.dart';

const int kNow = 1794671100;

ForecastData forecastData() {
  final json = validForecastJson(startTime: kNow - 2 * 3600, hours: 48, days: 10);
  return ForecastData.fromApiJson(json);
}

AirQuality aqiData({int eaqi = 73}) => AirQuality(
      time: kNow,
      eaqi: eaqi,
      pm25: 43.8,
      pm10: 44.1,
      o3: 0,
      no2: 85.4,
      so2: 8.7,
      co: 726,
      hourly: List<AqHourPoint>.generate(
        24,
        (i) => AqHourPoint(
          time: kNow - (23 - i) * 3600,
          pm25: 40 + i.toDouble(),
          pm10: 40,
          o3: 0,
          no2: 80,
          so2: 8,
          co: 700,
        ),
      ),
    );

class _Env {
  _Env({
    AppError? forecastError,
    AirQuality? aqi,
    ForecastData? cached,
    bool withAqi = true,
    List<WeatherAlert> alerts = const [],
    AppError? alertsError,
  })
      : store = MemoryKeyValueStore(),
        clock = FixedClock(kNow) {
    cache = KeyValueCacheStore(store: store, clock: clock);
    provider = FakeWeatherProvider(
      forecast: forecastData(),
      aqi: withAqi ? (aqi ?? aqiData()) : null,
      minutely: <MinutelyPoint>[],
      alerts: alerts,
      forecastError: forecastError,
      alertsError: alertsError,
    );
    repo = WeatherRepository(
      provider: provider,
      cache: cache,
      clock: clock,
      sleeper: (_) async {},
      budget: RequestBudget(clock: clock),
    );
    if (cached != null) {
      cache.write(Snapshot(
        schemaVersion: kCacheSchemaVersion,
        key: repo.cacheKeyFor(kCity),
        location: kCity,
        forecast: Section<ForecastData>(data: cached, fetchedAt: kNow - 3600),
      ));
    }
  }

  static const kCity = Location(
    id: 'geo:30.294,120.164',
    name: '杭州',
    lat: 30.294,
    lon: 120.164,
    tz: 'Asia/Shanghai',
    admin1: '浙江',
  );

  final MemoryKeyValueStore store;
  final FixedClock clock;
  late final KeyValueCacheStore cache;
  late final FakeWeatherProvider provider;
  late final WeatherRepository repo;

  ProviderContainer container() => ProviderContainer(overrides: [
        keyValueStoreProvider.overrideWithValue(store),
        clockProvider.overrideWithValue(clock),
        positionSourceProvider.overrideWithValue(
          FakePositionSource(position: const GeoPoint(30.294, 120.164)),
        ),
        weatherProviderProvider.overrideWithValue(provider),
        repositoryProvider.overrideWithValue(repo),
      ]);
}

/// 轮询等待异步编排落定（真实异步，不用 mock 时间）。
Future<WeatherState> waitState(
  ProviderContainer container,
  bool Function(WeatherState s) predicate, {
  Duration timeout = const Duration(seconds: 2),
}) async {
  final sw = Stopwatch()..start();
  while (sw.elapsed < timeout) {
    final s = container.read(weatherStateProvider);
    if (predicate(s)) return s;
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  return container.read(weatherStateProvider);
}

void main() {
  setUpAll(tz_data.initializeTimeZones);

  test('冷启动（无缓存）→ READY，ViewData 已算好', () async {
    final env = _Env();
    final container = env.container();
    addTearDown(container.dispose);
    container.listen(weatherStateProvider, (_, _) {});

    final state = await waitState(container, (s) => s.view != null && !s.isRefreshing);
    expect(state.page.mode, PageMode.ready);
    expect(state.view, isNotNull);
    expect(state.view!.tempLabel, contains('°'));
    expect(state.view!.hours, isNotEmpty);
    expect(state.view!.days, isNotEmpty);
    expect(state.view!.aqi, isNotNull, reason: 'AQI 成功时应渲染卡片');
    expect(env.provider.forecastCalls, greaterThanOrEqualTo(1));
  });

  test('无缓存 + 预报失败 → FATAL 且给出重试', () async {
    final env = _Env(forecastError: const AppError(kind: ErrorKind.offline));
    final container = env.container();
    addTearDown(container.dispose);
    container.listen(weatherStateProvider, (_, _) {});

    final state = await waitState(container, (s) => s.isFatal);
    expect(state.page.mode, PageMode.fatal);
    expect(state.page.showRetry, isTrue);
    expect(state.view, isNull);
  });

  test('有缓存 + 预报失败 → READY + stale 降级，不整页报错', () async {
    final env = _Env(forecastError: const AppError(kind: ErrorKind.offline), cached: forecastData());
    final container = env.container();
    addTearDown(container.dispose);
    container.listen(weatherStateProvider, (_, _) {});

    final state = await waitState(container, (s) => s.page.showRetry && !s.isRefreshing);
    expect(state.page.mode, PageMode.ready);
    expect(state.page.degraded.contains(DegradedFlag.stale), isTrue);
    expect(state.view, isNotNull, reason: '旧数据必须继续显示（C-03）');
  });

  test('预警成功 → 首页 ViewData 带预警条', () async {
    final env = _Env(alerts: <WeatherAlert>[
      WeatherAlert(
        id: 'a1',
        title: '暴雨橙色预警',
        severity: AlertSeverity.orange,
        startAt: kNow - 3600,
        endAt: kNow + 3600,
        source: '杭州市气象台',
      ),
    ]);
    final container = env.container();
    addTearDown(container.dispose);
    container.listen(weatherStateProvider, (_, _) {});

    final state = await waitState(
      container,
      (s) => s.view?.alerts.isNotEmpty ?? false,
    );
    expect(state.view, isNotNull);
    expect(state.view!.alerts, hasLength(1));
    expect(state.view!.alerts.first.title, contains('暴雨'));
    expect(state.view!.alerts.first.source, '杭州市气象台');
    expect(env.provider.alertCalls, greaterThanOrEqualTo(1));
  });

  test('预警失败 → 不致命，标注「预警信息暂不可用」（R-S8）', () async {
    final env = _Env(
      alertsError: const AppError(kind: ErrorKind.serverError),
    );
    final container = env.container();
    addTearDown(container.dispose);
    container.listen(weatherStateProvider, (_, _) {});

    final state = await waitState(
      container,
      (s) => s.page.degraded.contains(DegradedFlag.alerts),
    );
    expect(state.page.mode, PageMode.ready, reason: '预警失败不能整页报错');
    expect(state.view, isNotNull);
    expect(state.view!.degradedNotes, contains('预警信息暂不可用'));
  });

  test('AQI 失败 → 仍 READY，只是卡片隐藏（T-04 局部降级）', () async {
    final env = _Env(withAqi: false);
    env.provider.aqiError = const AppError(kind: ErrorKind.serverError);
    final container = env.container();
    addTearDown(container.dispose);
    container.listen(weatherStateProvider, (_, _) {});

    final state = await waitState(container, (s) => s.view != null && !s.isRefreshing);
    expect(state.page.mode, PageMode.ready);
    expect(state.view, isNotNull);
    expect(state.view!.aqi, isNull);
    expect(state.page.degraded.contains(DegradedFlag.aqi), isTrue);
  });
}
