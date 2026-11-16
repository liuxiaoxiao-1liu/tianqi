// P2-12 冷启动首帧可测：
//
// 用真实的 WeatherNotifier 编排 + 内存缓存 + 假数据源，验证 StartupTrace 的顺序：
// - 有缓存：cache_read → first_frame → network_start（首帧数据来自缓存，不依赖网络）；
// - 无缓存：先出骨架（无 view），first_frame 只能发生在 network_start 之后。
//
// 测试只保证「顺序与来源」，不保证 ≤250ms（那必须真机测，见 docs/14）。
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:tianqi/core/clock.dart';
import 'package:tianqi/core/startup_trace.dart';
import 'package:tianqi/data/cache/cache_store.dart';
import 'package:tianqi/data/cache/key_value_store.dart';
import 'package:tianqi/data/health/request_budget.dart';
import 'package:tianqi/data/location/position_source.dart';
import 'package:tianqi/data/repository/weather_repository.dart';
import 'package:tianqi/domain/cache_policy/c01_cache_key.dart';
import 'package:tianqi/domain/models/forecast_data.dart';
import 'package:tianqi/domain/models/geo_point.dart';
import 'package:tianqi/domain/models/location.dart';
import 'package:tianqi/domain/models/snapshot.dart';
import 'package:tianqi/state/providers.dart';
import 'package:tianqi/state/weather_notifier.dart';

import '../fixtures/fake_provider.dart';
import '../fixtures/forecast_fixture.dart';

const int kNow = 1794671100;

ForecastData forecastData() {
  final json = validForecastJson(
    startTime: kNow - 2 * 3600,
    hours: 48,
    days: 10,
  );
  return ForecastData.fromApiJson(json);
}

/// 最小必要环境（复制自 `weather_notifier_test.dart`，不改那个文件）。
class _Env {
  _Env({ForecastData? cached})
    : store = MemoryKeyValueStore(),
      clock = FixedClock(kNow) {
    cache = KeyValueCacheStore(store: store, clock: clock);
    provider = FakeWeatherProvider(forecast: forecastData());
    repo = WeatherRepository(
      provider: provider,
      cache: cache,
      clock: clock,
      sleeper: (_) async {},
      budget: RequestBudget(clock: clock),
    );
    if (cached != null) {
      cache.write(
        Snapshot(
          schemaVersion: kCacheSchemaVersion,
          key: repo.cacheKeyFor(kCity),
          location: kCity,
          forecast: Section<ForecastData>(data: cached, fetchedAt: kNow - 3600),
        ),
      );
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

  ProviderContainer container() => ProviderContainer(
    overrides: [
      keyValueStoreProvider.overrideWithValue(store),
      clockProvider.overrideWithValue(clock),
      positionSourceProvider.overrideWithValue(
        FakePositionSource(position: const GeoPoint(30.294, 120.164)),
      ),
      weatherProviderProvider.overrideWithValue(provider),
      repositoryProvider.overrideWithValue(repo),
    ],
  );
}

/// 轮询等待异步编排落定（真实异步，不使用 mock 时间；与既有 state 测试一致）。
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

StartupTrace traceOf(ProviderContainer container) =>
    container.read(weatherNotifierProvider.notifier).startupTrace;

void main() {
  setUpAll(tz_data.initializeTimeZones);

  test('有缓存：first_frame 早于 network_start，且首帧已带 view', () async {
    final env = _Env(cached: forecastData());
    final container = env.container();
    addTearDown(container.dispose);

    final seen = <WeatherState>[];
    container.listen(weatherStateProvider, (_, next) => seen.add(next));

    final state = await waitState(container, (s) => s.view != null);
    final trace = traceOf(container);

    // 首帧（用户看到的第一个有数据的状态）已带 view。
    expect(state.view, isNotNull);
    final firstView = seen.firstWhere(
      (s) => s.view != null,
      orElse: () => state,
    );
    expect(firstView.view, isNotNull);

    // 三个 mark 都在，且顺序是：读缓存 → 首帧 → 才开始网络。
    expect(trace.markIndex(StartupMarks.cacheReadStart), isNotNull);
    expect(trace.markIndex(StartupMarks.cacheReadEnd), isNotNull);
    expect(trace.markIndex(StartupMarks.firstFrame), isNotNull);
    expect(trace.markIndex(StartupMarks.networkStart), isNotNull);

    expect(
      trace.markedBefore(
        StartupMarks.cacheReadStart,
        StartupMarks.cacheReadEnd,
      ),
      isTrue,
      reason: 'cache_read 开始必须早于结束',
    );
    expect(
      trace.markedBefore(StartupMarks.cacheReadEnd, StartupMarks.firstFrame),
      isTrue,
      reason: '首帧必须发生在缓存读取完成之后',
    );
    expect(
      trace.markedBefore(StartupMarks.firstFrame, StartupMarks.networkStart),
      isTrue,
      reason: '有缓存时首帧来自缓存，必须早于进入网络流',
    );

    // 缓存读取耗时可观测（≤60ms 的预算由真机验收，这里只要求能测到）。
    expect(
      trace.durationMs(StartupMarks.cacheReadStart, StartupMarks.cacheReadEnd),
      isNotNull,
    );
  });

  test('无缓存：先走骨架（首帧无 view），first_frame 晚于 network_start', () async {
    final env = _Env();
    final container = env.container();
    addTearDown(container.dispose);

    final seen = <WeatherState>[];
    container.listen(weatherStateProvider, (_, next) => seen.add(next));

    final state = await waitState(container, (s) => s.view != null);
    final trace = traceOf(container);

    expect(state.view, isNotNull);
    expect(seen, isNotEmpty);

    // 无缓存时先出的是骨架（loading、无 view），不是带数据首帧。
    expect(seen.first.view, isNull, reason: '无缓存必须先出骨架，而不是等网络后一次性出屏');

    expect(trace.markIndex(StartupMarks.firstFrame), isNotNull);
    expect(trace.markIndex(StartupMarks.networkStart), isNotNull);
    expect(
      trace.markedBefore(StartupMarks.networkStart, StartupMarks.firstFrame),
      isTrue,
      reason: '无缓存时首个带 view 的状态只能来自网络',
    );
    expect(
      trace.markedBefore(StartupMarks.cacheReadEnd, StartupMarks.firstFrame),
      isTrue,
    );
  });
}
