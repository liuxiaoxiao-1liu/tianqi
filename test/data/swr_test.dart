// C-03 stale-while-revalidate 状态机（04 §C-03）。
//
// 断言：冷启动；命中新鲜不发请求；刚过期先 stale 再 fresh；后台失败仍显示 stale；
// 无缓存失败 → ERROR；连续两次 refresh 只发一次请求（配合 C-04）。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/core/clock.dart';
import 'package:tianqi/core/result.dart';
import 'package:tianqi/data/cache/cache_store.dart';
import 'package:tianqi/data/cache/key_value_store.dart';
import 'package:tianqi/data/repository/swr.dart';
import 'package:tianqi/data/repository/weather_repository.dart';
import 'package:tianqi/domain/cache_policy/c01_cache_key.dart';
import 'package:tianqi/domain/cache_policy/c02_ttl.dart';
import 'package:tianqi/domain/models/forecast_data.dart';
import 'package:tianqi/domain/models/location.dart';
import 'package:tianqi/domain/models/snapshot.dart';

import '../fixtures/fake_provider.dart';
import '../fixtures/forecast_fixture.dart';

const int kNow = 1794671100;

Section<String> section(String s, int at) =>
    Section<String>(data: s, fetchedAt: at);

Location location() => const Location(
  id: 'geo:30.294,120.164',
  name: '杭州',
  lat: 30.294,
  lon: 120.164,
  tz: 'Asia/Shanghai',
);

void main() {
  group('C-03 冷启动', () {
    test('无缓存 → LOADING → FRESH，fetch 只调一次', () async {
      var calls = 0;
      final events = await swrStream<String>(
        cached: null,
        kind: TtlKind.current,
        now: kNow,
        fetch: () async {
          calls++;
          return Ok(section('新数据', kNow));
        },
      ).toList();

      expect(events, hasLength(2));
      expect(events[0], isA<SwrLoading<String>>());
      expect(events[1], isA<SwrFresh<String>>());
      expect((events[1] as SwrFresh<String>).section.data, '新数据');
      expect(calls, 1);
    });

    test('无缓存且失败 → LOADING → ERROR（页面级错误）', () async {
      final events = await swrStream<String>(
        cached: null,
        kind: TtlKind.current,
        now: kNow,
        fetch: () async => const Err(AppError(kind: ErrorKind.offline)),
      ).toList();

      expect(events[0], isA<SwrLoading<String>>());
      expect(events[1], isA<SwrError<String>>());
      expect((events[1] as SwrError<String>).error.kind, ErrorKind.offline);
    });
  });

  group('C-03 命中新鲜', () {
    test('缓存新鲜 → 只 emit FRESH，不发请求', () async {
      var calls = 0;
      final events = await swrStream<String>(
        cached: section('旧但新鲜', kNow - 10),
        kind: TtlKind.current,
        now: kNow,
        fetch: () async {
          calls++;
          return Ok(section('新', kNow));
        },
      ).toList();

      expect(events, hasLength(1));
      expect(events.single, isA<SwrFresh<String>>());
      expect((events.single as SwrFresh<String>).section.data, '旧但新鲜');
      expect(calls, 0);
    });

    test('TTL 边界：正好 TTL 仍算新鲜', () async {
      var calls = 0;
      final events = await swrStream<String>(
        cached: section('边界', kNow - 600),
        kind: TtlKind.current,
        now: kNow,
        fetch: () async {
          calls++;
          return Ok(section('新', kNow));
        },
      ).toList();
      expect(events.single, isA<SwrFresh<String>>());
      expect(calls, 0);
    });
  });

  group('C-03 刚过期', () {
    test('过期 1 秒 → STALE 先出屏，再 FRESH', () async {
      final events = await swrStream<String>(
        cached: section('旧', kNow - 601),
        kind: TtlKind.current,
        now: kNow,
        fetch: () async => Ok(section('新', kNow)),
      ).toList();

      expect(events, hasLength(2));
      expect(events[0], isA<SwrStale<String>>());
      expect((events[0] as SwrStale<String>).section.data, '旧');
      expect(events[1], isA<SwrFresh<String>>());
      expect((events[1] as SwrFresh<String>).section.data, '新');
    });
  });

  group('C-03 后台失败', () {
    test('有旧数据 + 后台失败 → STALE 后 ERROR_BG，且 stale 数据不被清空', () async {
      final events = await swrStream<String>(
        cached: section('旧', kNow - 601),
        kind: TtlKind.current,
        now: kNow,
        fetch: () async => const Err(AppError(kind: ErrorKind.serverError)),
      ).toList();

      expect(events, hasLength(2));
      expect(events[0], isA<SwrStale<String>>());
      expect(events[1], isA<SwrBackgroundError<String>>());
      // 事件序列里 stale 之后没有新的 FRESH/LOADING —— 已展示数据不变
      expect(events.whereType<SwrFresh<String>>(), isEmpty);
      expect(events.whereType<SwrLoading<String>>(), isEmpty);
    });
  });

  group('C-03 + C-04：连续两次 refresh 只发一次请求', () {
    test('第一次冷启动写缓存，第二次直接命中新鲜 → 底层只请求 1 次', () async {
      final clock = FixedClock(kNow);
      final store = MemoryKeyValueStore();
      final cache = KeyValueCacheStore(store: store, clock: clock);
      final provider = FakeWeatherProvider(
        forecast: ForecastData.fromApiJson(
          validForecastJson(startTime: kNow - 2 * 3600, hours: 24, days: 3),
        ),
      );
      final repo = WeatherRepository(
        provider: provider,
        cache: cache,
        clock: clock,
        sleeper: (ms) async {},
      );

      final first = await repo.watchForecast(location()).toList();
      expect(first.whereType<SwrFresh<ForecastData>>(), isNotEmpty);
      expect(first.whereType<SwrLoading<ForecastData>>(), hasLength(1));
      expect(provider.forecastCalls, 1);

      final second = await repo.watchForecast(location()).toList();
      expect(second, hasLength(1));
      expect(second.single, isA<SwrFresh<ForecastData>>());
      expect(provider.forecastCalls, 1, reason: '第二次必须命中缓存，不再发请求');
    });

    test('缓存写入的 key 等于 C-01 的 cacheKey', () async {
      final clock = FixedClock(kNow);
      final cache = KeyValueCacheStore(
        store: MemoryKeyValueStore(),
        clock: clock,
      );
      final provider = FakeWeatherProvider(
        forecast: ForecastData.fromApiJson(
          validForecastJson(startTime: kNow - 2 * 3600, hours: 24, days: 3),
        ),
      );
      final repo = WeatherRepository(
        provider: provider,
        cache: cache,
        clock: clock,
        sleeper: (ms) async {},
      );

      await repo.watchForecast(location()).toList();
      final expectedKey = cacheKeyOf(
        lat: 30.294,
        lon: 120.164,
        tz: 'Asia/Shanghai',
        schemaVersion: kCacheSchemaVersion,
      );
      expect(await cache.cachedKeys(), contains(expectedKey));
      expect(repo.cacheKeyFor(location()), expectedKey);
    });
  });

  group('C-03 显式刷新', () {
    test('force=true 时缓存新鲜也要重新请求', () async {
      var calls = 0;
      final events = await swrStream<String>(
        cached: section('旧但新鲜', kNow - 10),
        kind: TtlKind.current,
        now: kNow,
        force: true,
        fetch: () async {
          calls++;
          return Ok(section('强制新数据', kNow));
        },
      ).toList();

      expect(calls, 1, reason: '缓存仍在 TTL 内时，用户显式刷新必须发请求');
      expect(events.first, isA<SwrStale<String>>());
      expect(events.last, isA<SwrFresh<String>>());
      expect((events.last as SwrFresh<String>).section.data, '强制新数据');
    });

    test('force=true 且无缓存 → LOADING → FRESH', () async {
      var calls = 0;
      final events = await swrStream<String>(
        cached: null,
        kind: TtlKind.current,
        now: kNow,
        force: true,
        fetch: () async {
          calls++;
          return Ok(section('新数据', kNow));
        },
      ).toList();

      expect(calls, 1);
      expect(events.first, isA<SwrLoading<String>>());
      expect(events.last, isA<SwrFresh<String>>());
    });
  });
}
