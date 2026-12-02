// C-03/C-05/E-07 仓库层编排（C-05 重试见 docs/03-算法.md，条件请求见 docs/05-接口与数据契约.md，E-07 健康度）。
//
// 断言：成功写缓存；失败不覆盖缓存；T-03 反例不写缓存；
// minutely 条件请求不满足时不发请求；健康度降级后不再请求；分区独立写入。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/core/clock.dart';
import 'package:tianqi/core/result.dart';
import 'package:tianqi/data/cache/cache_store.dart';
import 'package:tianqi/data/cache/key_value_store.dart';
import 'package:tianqi/data/repository/swr.dart';
import 'package:tianqi/data/repository/weather_repository.dart';
import 'package:tianqi/domain/models/air_quality.dart';
import 'package:tianqi/domain/cache_policy/c01_cache_key.dart';
import 'package:tianqi/domain/models/forecast_data.dart';
import 'package:tianqi/domain/models/location.dart';
import 'package:tianqi/domain/models/minutely_point.dart';
import 'package:tianqi/domain/models/snapshot.dart';
import 'package:tianqi/domain/provider/capability.dart';

import '../fixtures/fake_provider.dart';
import '../fixtures/forecast_fixture.dart';

const int kNow = 1794671100;

Location location() => const Location(
  id: 'geo:30.294,120.164',
  name: '杭州',
  lat: 30.294,
  lon: 120.164,
  tz: 'Asia/Shanghai',
);

ForecastData forecastData({int hours = 24, int days = 3, int prob = 0}) {
  final json = validForecastJson(
    startTime: kNow - 2 * 3600,
    hours: hours,
    days: days,
  );
  final probs = (json['hourly'] as Map)['precipitation_probability'] as List;
  for (var i = 0; i < probs.length; i++) {
    probs[i] = prob;
  }
  return ForecastData.fromApiJson(json);
}

AirQuality aqiData() =>
    AirQuality.fromApiJson(validAqiJson(startTime: kNow - 47 * 3600));

List<MinutelyPoint> minutelyData() => MinutelyPoint.listFromApiJson(
  validMinutelyJson(startTime: kNow)['minutely_15'] as Map<String, dynamic>,
);

void main() {
  late MemoryKeyValueStore store;
  late FixedClock clock;
  late KeyValueCacheStore cache;
  late FakeWeatherProvider provider;
  late WeatherRepository repo;

  setUp(() {
    store = MemoryKeyValueStore();
    clock = FixedClock(kNow);
    cache = KeyValueCacheStore(store: store, clock: clock);
    provider = FakeWeatherProvider(
      forecast: forecastData(),
      aqi: aqiData(),
      minutely: minutelyData(),
    );
    repo = WeatherRepository(
      provider: provider,
      cache: cache,
      clock: clock,
      sleeper: (ms) async {}, // 不 sleep 真实时间
    );
  });

  group('C-03 成功写缓存', () {
    test('预报成功 → 写入缓存（含 fetchedAt = clock.now()）', () async {
      final events = await repo.watchForecast(location()).toList();
      expect(events.whereType<SwrFresh<ForecastData>>(), hasLength(1));

      final cached = await cache.read(repo.cacheKeyFor(location()));
      expect(cached, isNotNull);
      expect(cached!.forecast, isNotNull);
      expect(cached.forecast!.fetchedAt, kNow);
      expect(cached.forecast!.data.current.code, 3);
    });

    test('AQI 成功 → 只写 aqi 分区，不动 forecast', () async {
      await repo.watchForecast(location()).toList();
      await repo.watchAqi(location()).toList();

      final cached = await cache.read(repo.cacheKeyFor(location()));
      expect(cached!.forecast, isNotNull);
      expect(cached.aqi, isNotNull);
      expect(cached.minutely, isNull);
    });

    test('minutely 成功 → 只写 minutely 分区', () async {
      await repo.watchForecast(location()).toList();
      // 条件请求（见 docs/05-接口与数据契约.md）默认不触发；这里显式 force 只为验证「只写 minutely 分区」。
      await repo
          .watchMinutely(
            location(),
            forecast: (await cache.read(repo.cacheKeyFor(location())))!
                .forecast,
            force: true,
          )
          .toList();
      final cached = await cache.read(repo.cacheKeyFor(location()));
      expect(cached!.minutely, isNotNull);
      expect(cached.aqi, isNull);
    });
  });

  group('C-03 失败不覆盖缓存', () {
    test('已有旧缓存 + 网络失败 → 保留旧数据（stale）', () async {
      // 先写一条过期缓存
      final key = repo.cacheKeyFor(location());
      await cache.write(
        Snapshot(
          schemaVersion: kCacheSchemaVersion,
          key: key,
          location: location(),
          forecast: Section<ForecastData>(
            data: forecastData(hours: 6, days: 1),
            fetchedAt: kNow - 601, // 过期
          ),
        ),
      );

      provider.forecastError = const AppError(
        kind: ErrorKind.unknown,
        message: 'network',
      );

      final events = await repo.watchForecast(location()).toList();
      expect(events.whereType<SwrStale<ForecastData>>(), hasLength(1));
      expect(
        events.whereType<SwrBackgroundError<ForecastData>>(),
        hasLength(1),
      );

      final cached = await cache.read(key);
      expect(cached!.forecast!.fetchedAt, kNow - 601, reason: '失败不得覆盖缓存');
      expect(cached.forecast!.data.hourly, hasLength(6));
      expect(provider.forecastCalls, 1, reason: 'unknown 错误不重试');
    });

    test('T-03 反例（decodeError）→ 不写缓存', () async {
      provider.forecastError = const AppError(
        kind: ErrorKind.decodeError,
        message: 'T03:shape_mismatch',
      );
      final events = await repo.watchForecast(location()).toList();
      expect(events.whereType<SwrLoading<ForecastData>>(), hasLength(1));
      expect(events.whereType<SwrError<ForecastData>>(), hasLength(1));
      expect(await repo.hasCachedForecast(location()), isFalse);
      expect(await cache.read(repo.cacheKeyFor(location())), isNull);
    });
  });

  group('minutely 条件请求', () {
    test('降水概率未来 6h 全低且当前无降水 → 不发请求', () async {
      final forecast = Section<ForecastData>(
        data: forecastData(prob: 10),
        fetchedAt: kNow,
      );
      final eligible = repo.shouldRequestMinutely(
        forecast: forecast,
        cachedMinutely: null,
        now: kNow,
      );
      expect(eligible, isFalse);

      final events = await repo
          .watchMinutely(location(), forecast: forecast)
          .toList();
      expect(provider.minutelyCalls, 0, reason: '条件不满足不得打网络');
      expect(events.single, isA<SwrLoading<List<MinutelyPoint>>>());
    });

    test('概率 >= 30（未来 6h 内）→ 发请求', () async {
      final forecast = Section<ForecastData>(
        data: forecastData(prob: 40),
        fetchedAt: kNow,
      );
      expect(
        repo.shouldRequestMinutely(
          forecast: forecast,
          cachedMinutely: null,
          now: kNow,
        ),
        isTrue,
      );
      final events = await repo
          .watchMinutely(location(), forecast: forecast)
          .toList();
      expect(provider.minutelyCalls, 1);
      expect(events.whereType<SwrFresh<List<MinutelyPoint>>>(), hasLength(1));
    });

    test('缓存中已有新鲜 minutely → 复用，不重复请求', () async {
      final forecast = Section<ForecastData>(
        data: forecastData(prob: 40),
        fetchedAt: kNow,
      );
      final cachedMinutely = Section<List<MinutelyPoint>>(
        data: minutelyData(),
        fetchedAt: kNow,
      );
      expect(
        repo.shouldRequestMinutely(
          forecast: forecast,
          cachedMinutely: cachedMinutely,
          now: kNow,
        ),
        isFalse,
      );
    });

    test('forecast 为 null → 不请求（无法判定）', () async {
      expect(
        repo.shouldRequestMinutely(
          forecast: null,
          cachedMinutely: null,
          now: kNow,
        ),
        isFalse,
      );
    });
  });

  group('E-07 健康度降级', () {
    test('连续 3 次失败 → 进入降级域，之后不再请求', () async {
      provider.forecastError = const AppError(kind: ErrorKind.unknown);

      for (var i = 0; i < 3; i++) {
        await repo.watchForecast(location()).toList();
      }
      expect(provider.forecastCalls, 3);
      expect(repo.health.isDegraded('fake', Capability.forecast, kNow), isTrue);

      final events = await repo.watchForecast(location()).toList();
      expect(provider.forecastCalls, 3, reason: '降级后不得再打网络');
      expect(events.whereType<SwrError<ForecastData>>(), hasLength(1));

      // 冷却到期后恢复请求
      clock.advance(301);
      await repo.watchForecast(location()).toList();
      expect(provider.forecastCalls, 4);
    });

    test('失败按 (provider, capability) 隔离：预报降级不影响 AQI', () async {
      provider.forecastError = const AppError(kind: ErrorKind.unknown);
      for (var i = 0; i < 3; i++) {
        await repo.watchForecast(location()).toList();
      }
      final aqiEvents = await repo.watchAqi(location()).toList();
      expect(provider.aqiCalls, 1);
      expect(aqiEvents.whereType<SwrFresh<AirQuality>>(), hasLength(1));
    });
  });

  group('C-08 错误分类入口', () {
    test('classify 走 C-08 矩阵', () {
      final c = repo.classify(const AppError(kind: ErrorKind.offline));
      expect(c.action.name, 'autoRefresh');
    });
  });

  group('C-03 显式刷新（下拉刷新 / 重试）', () {
    test('缓存仍在 TTL 内，force=true 也必须重新请求预报与 AQI', () async {
      // 第一次：无缓存 → 各请求一次并写缓存。
      await repo.watchForecast(location()).toList();
      await repo.watchAqi(location()).toList();
      expect(provider.forecastCalls, 1);
      expect(provider.aqiCalls, 1);

      // 第二次：缓存新鲜，不带 force → 命中缓存，不发请求。
      await repo.watchForecast(location()).toList();
      await repo.watchAqi(location()).toList();
      expect(provider.forecastCalls, 1, reason: '非强制刷新应命中新鲜缓存');
      expect(provider.aqiCalls, 1);

      // 第三次：用户下拉刷新（force=true）→ 即使缓存新鲜也要重取。
      final forced = await repo.watchForecast(location(), force: true).toList();
      await repo.watchAqi(location(), force: true).toList();
      expect(provider.forecastCalls, 2, reason: '下拉刷新不能因缓存未过期而跳过请求');
      expect(provider.aqiCalls, 2);
      expect(forced.last, isA<SwrFresh<ForecastData>>());
    });
  });
}
