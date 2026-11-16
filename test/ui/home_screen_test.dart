// 主屏 Widget 冒烟测试：验证「冷启动 → 数据渲染」「无缓存失败 → 错误页」「有缓存失败 → 旧数据」三条路径
// 在真实 Widget 树里不抛异常（E-06 的 Widget 层，覆盖 C-09 主要组合）。
//
// 全部依赖用内存实现注入，不发网络、不读真实 SharedPreferences。
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:tianqi/app.dart';
import 'package:tianqi/core/clock.dart';
import 'package:tianqi/core/result.dart';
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

import 'package:tianqi/domain/models/legal_consent.dart';

import '../fixtures/consent_fixture.dart';
import '../fixtures/fake_provider.dart';
import '../fixtures/forecast_fixture.dart';

const int kNow = 1794671100;

ForecastData buildForecast({int prob = 0}) {
  final json = validForecastJson(startTime: kNow - 2 * 3600, hours: 48, days: 10);
  final probs = (json['hourly'] as Map)['precipitation_probability'] as List;
  for (var i = 0; i < probs.length; i++) {
    probs[i] = prob;
  }
  return ForecastData.fromApiJson(json);
}

class _Harness {
  _Harness({AppError? forecastError, ForecastData? cachedForecast, int prob = 0})
      : store = MemoryKeyValueStore(),
        clock = FixedClock(kNow) {
    cache = KeyValueCacheStore(store: store, clock: clock);
    provider = FakeWeatherProvider(
      forecast: buildForecast(prob: prob),
      forecastError: forecastError,
    );
    repo = WeatherRepository(
      provider: provider,
      cache: cache,
      clock: clock,
      sleeper: (_) async {},
      budget: RequestBudget(clock: clock),
    );
    if (cachedForecast != null) {
      // 预置一条过期缓存（C-03：先出屏，再后台刷新）
      cache.write(Snapshot(
        schemaVersion: kCacheSchemaVersion,
        key: repo.cacheKeyFor(location),
        location: location,
        forecast: Section<ForecastData>(data: cachedForecast, fetchedAt: kNow - 3600),
      ));
    }
  }

  static const Location location = Location(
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

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        keyValueStoreProvider.overrideWithValue(store),
        consentProvider.overrideWith(
          () => DecidedConsentNotifier(ConsentStatus.full),
        ),
        clockProvider.overrideWithValue(clock),
        positionSourceProvider.overrideWithValue(
          FakePositionSource(position: const GeoPoint(30.294, 120.164)),
        ),
        weatherProviderProvider.overrideWithValue(provider),
        repositoryProvider.overrideWithValue(repo),
      ],
      child: const WeatherApp(),
    ));
    await tester.pump();
    await tester.pumpAndSettle(const Duration(milliseconds: 500));
  }

  /// 卸载以触发 dispose（取消 C-11 定时器，避免测试结束时报 pending timer）。
  Future<void> unmount(WidgetTester tester) => tester.pumpWidget(const SizedBox.shrink());
}

void main() {
  setUpAll(tz_data.initializeTimeZones);

  testWidgets('冷启动（无缓存）：骨架 → 真实数据，无异常溢出', (tester) async {
    final h = _Harness();
    await h.pumpApp(tester);

    expect(tester.takeException(), isNull);
    expect(find.textContaining('°'), findsWidgets, reason: '主温度应已渲染');
    // GPS 命中时城市名走 L-02 的 coords 分支（Open-Meteo 无反向地理编码）→「当前位置」
    expect(find.textContaining('当前位置'), findsWidgets);
    expect(h.provider.forecastCalls, greaterThanOrEqualTo(1));

    await h.unmount(tester);
  });

  testWidgets('无缓存 + 预报失败 → 错误页（C-09 FATAL），不白屏', (tester) async {
    final h = _Harness(forecastError: const AppError(kind: ErrorKind.offline));
    await h.pumpApp(tester);

    expect(tester.takeException(), isNull);
    // 错误页必须有可点的重试入口（文案由 UiStrings 决定，这里只断言存在可点按钮）
    expect(find.byType(FilledButton), findsWidgets, reason: '错误页必须有重试按钮');
    await h.unmount(tester);
  });

  testWidgets('有过期缓存 + 预报失败 → 显示旧数据（stale），不整页报错', (tester) async {
    final h = _Harness(
      forecastError: const AppError(kind: ErrorKind.offline),
      cachedForecast: buildForecast(),
    );
    await h.pumpApp(tester);

    expect(tester.takeException(), isNull);
    expect(find.textContaining('°'), findsWidgets, reason: '有缓存时应展示旧数据');

    await h.unmount(tester);
  });

  testWidgets('大字号（textScale 2.0）：布局不崩、不溢出', (tester) async {
    final h = _Harness();
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;

    await h.pumpApp(tester);
    expect(tester.takeException(), isNull, reason: '大字号下不得有溢出/布局异常');

    tester.platformDispatcher.clearTextScaleFactorTestValue();
    await h.unmount(tester);
  });
}
