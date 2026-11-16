import 'dart:async';

import '../../core/clock.dart';
import '../../core/result.dart';
import '../../domain/cache_policy/c01_cache_key.dart';
import '../../domain/cache_policy/c02_ttl.dart';
import '../../domain/cache_policy/c06_lru.dart';
import '../../domain/models/air_quality.dart';
import '../../domain/models/forecast_data.dart';
import '../../domain/models/geo_point.dart';
import '../../domain/models/geocandidate.dart';
import '../../domain/models/life_index.dart';
import '../../domain/models/location.dart';
import '../../domain/models/minutely_point.dart';
import '../../domain/models/snapshot.dart';
import '../../domain/models/weather_alert.dart';
import '../../domain/policy/c05_retry.dart';
import '../../domain/policy/c08_error.dart';
import '../../domain/provider/capability.dart';
import '../../domain/provider/weather_provider.dart';
import '../../domain/search/l02_resolve_name.dart';
import '../../domain/search/l03_candidate_score.dart';
import '../../domain/search/l04_dedupe.dart';
import '../../domain/search/l06_normalize.dart';
import '../../domain/search/l07_search_cache.dart';
import '../api/qweather_api.dart';
import '../cache/cache_store.dart';
import '../health/provider_health.dart';
import '../health/request_budget.dart';
import 'single_flight.dart';
import 'swr.dart';

/// 仓库层：编排缓存（C-03）、去重（C-04）、重试（C-05）、健康度（E-07）。
///
/// 契约（设计文档 §2.3）：失败进 Result/流，**不抛异常**。
class WeatherRepository {
  WeatherRepository({
    required this.provider,
    required this.cache,
    required this.clock,
    RetryPolicy? retryPolicy,
    ProviderHealthTracker? health,
    SingleFlight? singleFlight,
    this.qweather,
    this.sleeper,
    RequestBudget? budget,
  }) : budget = budget ?? RequestBudget(clock: clock),
       retryPolicy = retryPolicy ?? RetryPolicy(),
       health = health ?? ProviderHealthTracker(),
       _singleFlight = singleFlight ?? SingleFlight();

  final WeatherProvider provider;
  final CacheStore cache;
  final Clock clock;
  final RetryPolicy retryPolicy;
  final ProviderHealthTracker health;
  final SingleFlight _singleFlight;

  /// 和风客户端（唯一数据源）：城市搜索与经纬度反查都走它。
  /// 未配置 Host/Key 时为 null（搜索返回空，不抛异常）。
  final QWeatherApi? qweather;

  /// 测试注入：避免真实 sleep。
  final Future<void> Function(int milliseconds)? sleeper;

  final SearchCachePolicy searchCache = SearchCachePolicy();

  /// E-04：单设备节流（日 ≤100、每分钟 ≤10、5 分钟同 key ≤3）。
  final RequestBudget budget;

  // ---------------- 键与快照 ----------------

  String cacheKeyFor(Location loc) => cacheKeyOf(
    lat: loc.lat,
    lon: loc.lon,
    tz: loc.tz,
    schemaVersion: kCacheSchemaVersion,
  );

  Future<Snapshot?> readSnapshot(Location loc) => cache.read(cacheKeyFor(loc));

  Future<bool> hasCachedForecast(Location loc) async =>
      (await readSnapshot(loc))?.forecast != null;

  Future<Section<ForecastData>?> cachedForecast(Location loc) async =>
      (await readSnapshot(loc))?.forecast;

  Future<Section<AirQuality>?> cachedAqi(Location loc) async =>
      (await readSnapshot(loc))?.aqi;

  Future<Section<List<MinutelyPoint>>?> cachedMinutely(Location loc) async =>
      (await readSnapshot(loc))?.minutely;

  // ---------------- SWR 流（C-03）----------------

  Stream<SwrEvent<ForecastData>> watchForecast(
    Location loc, {
    bool force = false,
  }) async* {
    final key = cacheKeyFor(loc);
    final snapshot = await cache.read(key);
    final cached = snapshot?.forecast;
    final now = clock.now();

    Future<Result<Section<ForecastData>>> fetch() =>
        _fetchForecastSection(loc, key: key);

    yield* swrStream<ForecastData>(
      cached: cached,
      kind: TtlKind.current,
      now: now,
      fetch: fetch,
      force: force,
    );
  }

  /// 单独拉一次预报并落缓存（P1-5 城市列表批量补温度用）。
  ///
  /// 与 [watchForecast] 共用同一段抓取+落盘逻辑，因此节流、重试、健康度都一致；
  /// 节流键用 `prefetch:` 前缀，避免列表预取把主屏的 5 分钟配额吃掉。
  /// 失败只返回 false，不抛异常。
  Future<bool> prefetchForecast(Location loc) async {
    final key = cacheKeyFor(loc);
    final result = await _fetchForecastSection(
      loc,
      key: key,
      throttleKey: 'prefetch:$key',
    );
    return result.valueOrNull != null;
  }

  Future<Result<Section<ForecastData>>> _fetchForecastSection(
    Location loc, {
    required String key,
    String? throttleKey,
  }) {
    return _withRetry<Section<ForecastData>>(
      key: throttleKey ?? 'forecast:$key',
      capability: Capability.forecast,
      fetch: () async {
        final data = await provider.fetchForecast(
          GeoPoint(loc.lat, loc.lon),
          tz: loc.tz,
        );
        return Section<ForecastData>(data: data, fetchedAt: clock.now());
      },
      onSuccess: (section) async {
        final base =
            await cache.read(key) ??
            Snapshot(
              schemaVersion: kCacheSchemaVersion,
              key: key,
              location: loc,
            );
        await cache.write(base.copyWith(location: loc, forecast: section));
      },
    );
  }

  Stream<SwrEvent<AirQuality>> watchAqi(
    Location loc, {
    bool force = false,
  }) async* {
    final key = cacheKeyFor(loc);
    final snapshot = await cache.read(key);
    final cached = snapshot?.aqi;
    final now = clock.now();

    Future<Result<Section<AirQuality>>> fetch() =>
        _withRetry<Section<AirQuality>>(
          key: 'aqi:$key',
          // E-07 按 (providerId, capability) 隔离：AQI 用 AQI 能力位做端点维度计数，
          // 这样「预报连续失败」不会把 AQI 一起打进降级域。
          capability: Capability.aqiCn,
          fetch: () async {
            final data = await provider.fetchAqi(GeoPoint(loc.lat, loc.lon));
            if (data == null) {
              throw const ProviderFailure(
                AppError(kind: ErrorKind.decodeError, message: 'aqi_empty'),
              );
            }
            return Section<AirQuality>(data: data, fetchedAt: clock.now());
          },
          onSuccess: (section) async {
            final base =
                await cache.read(key) ??
                Snapshot(
                  schemaVersion: kCacheSchemaVersion,
                  key: key,
                  location: loc,
                );
            await cache.write(base.copyWith(aqi: section));
          },
        );

    yield* swrStream<AirQuality>(
      cached: cached,
      kind: TtlKind.aqi,
      now: now,
      fetch: fetch,
      force: force,
    );
  }

  /// 空气质量逐小时预报（P2-5）：独立分区，失败只隐藏趋势条。
  Stream<SwrEvent<List<AqiHourPoint>>> watchAqiTrend(
    Location loc, {
    bool force = false,
  }) async* {
    final key = cacheKeyFor(loc);
    final snapshot = await cache.read(key);
    final cached = snapshot?.aqiTrend;
    final now = clock.now();

    Future<Result<Section<List<AqiHourPoint>>>> fetch() =>
        _withRetry<Section<List<AqiHourPoint>>>(
          key: 'aqiTrend:$key',
          capability: Capability.aqiCn,
          fetch: () async {
            final data = await provider.fetchAqiTrend(
              GeoPoint(loc.lat, loc.lon),
            );
            return Section<List<AqiHourPoint>>(
              data: data,
              fetchedAt: clock.now(),
            );
          },
          onSuccess: (section) async {
            final base =
                await cache.read(key) ??
                Snapshot(
                  schemaVersion: kCacheSchemaVersion,
                  key: key,
                  location: loc,
                );
            await cache.write(base.copyWith(aqiTrend: section));
          },
        );

    yield* swrStream<List<AqiHourPoint>>(
      cached: cached,
      kind: TtlKind.aqiTrend,
      now: now,
      fetch: fetch,
      force: force,
    );
  }

  /// 生活指数（P2-4）：独立分区，失败只隐藏卡片，不影响主屏。
  Stream<SwrEvent<List<LifeIndex>>> watchIndices(
    Location loc, {
    bool force = false,
  }) async* {
    final key = cacheKeyFor(loc);
    final snapshot = await cache.read(key);
    final cached = snapshot?.indices;
    final now = clock.now();

    Future<Result<Section<List<LifeIndex>>>> fetch() =>
        _withRetry<Section<List<LifeIndex>>>(
          key: 'indices:$key',
          capability: Capability.indices,
          fetch: () async {
            final data = await provider.fetchIndices(
              GeoPoint(loc.lat, loc.lon),
            );
            return Section<List<LifeIndex>>(
              data: data,
              fetchedAt: clock.now(),
            );
          },
          onSuccess: (section) async {
            final base =
                await cache.read(key) ??
                Snapshot(
                  schemaVersion: kCacheSchemaVersion,
                  key: key,
                  location: loc,
                );
            await cache.write(base.copyWith(indices: section));
          },
        );

    yield* swrStream<List<LifeIndex>>(
      cached: cached,
      kind: TtlKind.indices,
      now: now,
      fetch: fetch,
      force: force,
    );
  }

  /// 请求 B 的触发条件（02 §3.2）。
  bool shouldRequestMinutely({
    required Section<ForecastData>? forecast,
    required Section<List<MinutelyPoint>>? cachedMinutely,
    required int now,
  }) {
    if (cachedMinutely != null &&
        isFresh(
          fetchedAt: cachedMinutely.fetchedAt,
          kind: TtlKind.minutely,
          now: now,
        )) {
      return false;
    }
    if (forecast == null) return false;
    final current = forecast.data.current;
    if (current.precipMm > 0) return true;
    for (final h in forecast.data.hourly) {
      if (h.time < now || h.time > now + 6 * 3600) continue;
      final prob = h.probPct;
      if (prob != null && prob >= 30) return true;
    }
    return false;
  }

  Stream<SwrEvent<List<MinutelyPoint>>> watchMinutely(
    Location loc, {
    Section<ForecastData>? forecast,
    bool force = false,
  }) async* {
    if (!provider.capabilities.has(Capability.minutely)) {
      // S-02：源无分钟级能力 → 该区块整块不出现（不是灰显），也不发请求。
      return;
    }

    final key = cacheKeyFor(loc);
    final snapshot = await cache.read(key);
    final cached = snapshot?.minutely;
    final now = clock.now();

    if (force == false &&
        forecast != null &&
        !shouldRequestMinutely(
          forecast: forecast,
          cachedMinutely: cached,
          now: now,
        )) {
      // 条件不满足：不出请求，也不显示降水提示（W-14 none 分支）。
      if (cached != null &&
          isFresh(
            fetchedAt: cached.fetchedAt,
            kind: TtlKind.minutely,
            now: now,
          )) {
        yield SwrFresh<List<MinutelyPoint>>(cached);
      } else {
        yield const SwrLoading<List<MinutelyPoint>>();
      }
      return;
    }

    Future<Result<Section<List<MinutelyPoint>>>> fetch() =>
        _withRetry<Section<List<MinutelyPoint>>>(
          key: 'minutely:$key',
          capability: Capability.minutely,
          fetch: () async {
            final data = await provider.fetchMinutely(
              GeoPoint(loc.lat, loc.lon),
            );
            return Section<List<MinutelyPoint>>(
              data: data,
              fetchedAt: clock.now(),
            );
          },
          onSuccess: (section) async {
            final base =
                await cache.read(key) ??
                Snapshot(
                  schemaVersion: kCacheSchemaVersion,
                  key: key,
                  location: loc,
                );
            await cache.write(base.copyWith(minutely: section));
          },
        );

    yield* swrStream<List<MinutelyPoint>>(
      cached: cached,
      kind: TtlKind.minutely,
      now: now,
      fetch: fetch,
      force: force,
    );
  }

  /// 预警（和风 weatheralert v1）：失败不致命，T-04 记 `DegradedFlag.alerts`。
  ///
  /// 预警是「官方信息的转发」，必须原样保留发布机构与发布时间（05 §9）。
  Stream<SwrEvent<List<WeatherAlert>>> watchAlerts(
    Location loc, {
    bool force = false,
  }) async* {
    if (!provider.capabilities.has(Capability.alert)) {
      // S-02：源无预警能力 → 不发请求，区块整块不出现。
      return;
    }

    final key = cacheKeyFor(loc);
    final snapshot = await cache.read(key);
    final cached = snapshot?.alerts;
    final now = clock.now();

    Future<Result<Section<List<WeatherAlert>>>> fetch() =>
        _withRetry<Section<List<WeatherAlert>>>(
          key: 'alerts:$key',
          capability: Capability.alert,
          fetch: () async {
            final data = await provider.fetchAlerts(GeoPoint(loc.lat, loc.lon));
            return Section<List<WeatherAlert>>(
              data: data,
              fetchedAt: clock.now(),
            );
          },
          onSuccess: (section) async {
            final base =
                await cache.read(key) ??
                Snapshot(
                  schemaVersion: kCacheSchemaVersion,
                  key: key,
                  location: loc,
                );
            await cache.write(base.copyWith(location: loc, alerts: section));
          },
        );

    yield* swrStream<List<WeatherAlert>>(
      cached: cached,
      kind: TtlKind.alerts,
      now: now,
      fetch: fetch,
      force: force,
    );
  }

  // ---------------- 地理编码（L-03/L-04/L-06/L-07）----------------

  /// `Future<List<GeoCandidate>>`：空列表而不是异常（§2.3 契约）。
  Future<List<GeoCandidate>> search(
    String query, {
    String? currentCountry,
  }) async {
    final hit = searchCache.lookup(query, now: clock.now());
    if (hit != null) return hit.entry.results;

    final raw = await _searchCandidates(query);
    final ranked = CandidateScorer(currentCountry: currentCountry).rank(raw);
    final deduped = dedupeCandidates(ranked);
    if (deduped.isNotEmpty) {
      searchCache.store(query, deduped, now: clock.now());
    }
    return deduped;
  }

  /// 候选来源：和风 GeoAPI（中文覆盖好、有行政区与 rank）。
  ///
  /// 项目只有一个数据源：未配置或返回空都按「空结果」处理（L-05 的提示逻辑负责）。
  Future<List<GeoCandidate>> _searchCandidates(String query) async {
    final qw = qweather;
    if (qw == null) return const [];
    final local = await qw.cityLookup(query, number: 20);
    return local.valueOrNull ?? const [];
  }

  /// 完整 L-06 流程（含后缀剥离重试）。
  Future<SearchResolution> searchResolved(
    String query, {
    String? currentCountry,
  }) async {
    if (qweather == null) {
      return SearchResolution(
        results: const [],
        attempts: const [],
        usedQuery: query,
        isNegative: true,
      );
    }
    // 顺序尝试（L-06）：首次查询结果为空 → 剥离后缀重试一次。
    // （和风一般直接支持「成都市」这类带后缀查询，这层是对极端输入的兜底）
    var attempts = <String>[];
    for (final candidateQuery in searchAttempts(query)) {
      attempts.add(candidateQuery);
      final raw = await _searchCandidates(candidateQuery);
      final ranked = CandidateScorer(currentCountry: currentCountry).rank(raw);
      if (ranked.isEmpty) continue;
      final deduped = dedupeCandidates(ranked);
      if (deduped.isNotEmpty) {
        searchCache.store(query, deduped, now: clock.now());
        return SearchResolution(
          results: deduped,
          attempts: attempts,
          usedQuery: candidateQuery,
          isNegative: false,
        );
      }
    }
    return SearchResolution(
      results: const [],
      attempts: attempts.isEmpty ? [normalizeQuery(query)] : attempts,
      usedQuery: attempts.isEmpty ? query : attempts.last,
      isNegative: true,
    );
  }

  /// P2-11：坐标 → 附近城市（搜索页「附近城市」用）。
  ///
  /// 不额外申请定位权限：只用调用方给的坐标（当前定位城市或上次定位坐标）。
  /// 失败/未配置一律返回空列表，搜索页据此隐藏该区块，不显示空壳。
  Future<List<GeoCandidate>> nearbyCities(
    GeoPoint p, {
    int number = 6,
  }) async {
    final qw = qweather;
    if (qw == null) return const [];
    final result = await qw.cityLookup(
      '${p.lon.toStringAsFixed(4)},${p.lat.toStringAsFixed(4)}',
      number: number,
      range: QWeatherApi.defaultRange,
    );
    return result.valueOrNull ?? const [];
  }

  /// L-02：坐标 → 城市名（允许后到）。
  Future<ResolvedLocationName> resolveName(
    Location loc, {
    String? currentCountry,
  }) async {
    // 和风 GeoAPI 支持经纬度反查 → 能给出「浙江·杭州」而不是「当前位置」（D-2）。
    final qw = qweather;
    if (qw == null) {
      return const ResolvedLocationName(
        name: '当前位置',
        kind: LocationNameKind.coords,
      );
    }
    final rev = await qw.reverseLookup(GeoPoint(loc.lat, loc.lon));
    final best = rev.valueOrNull;
    if (best == null) {
      return const ResolvedLocationName(
        name: '当前位置',
        kind: LocationNameKind.coords,
      );
    }
    return resolveLocationName(
      lat: loc.lat,
      lon: loc.lon,
      candidates: <GeoCandidate>[best],
    );
  }

  // ---------------- 重试 + 健康度（C-05 + E-07）----------------

  Future<Result<T>> _withRetry<T>({
    required String key,
    required Capability capability,
    required Future<T> Function() fetch,
    Future<void> Function(T value)? onSuccess,
  }) async {
    if (health.isDegraded(provider.descriptor.id, capability, clock.now())) {
      return Err<T>(
        const AppError(
          kind: ErrorKind.serverError,
          message: 'provider_degraded',
        ),
      );
    }

    return _singleFlight
        .run<Result<T>>(key, () async {
          if (budget.shouldThrottle(key)) {
            return Err<T>(
              const AppError(
                kind: ErrorKind.rateLimited,
                message: 'local_throttle',
              ),
            );
          }
          var attempt = 0;
          while (true) {
            attempt++;
            try {
              budget.record(key);
              final value = await fetch();
              health.recordSuccess(provider.descriptor.id, capability);
              if (onSuccess != null) await onSuccess(value);
              return Ok<T>(value);
            } catch (e) {
              final error = e is ProviderFailure ? e.error : mapUnknown(e);
              health.recordFailure(
                provider.descriptor.id,
                capability,
                clock.now(),
                error,
              );
              final decision = retryPolicy.decide(error, attempt: attempt);
              if (!decision.shouldRetry) {
                return Err<T>(
                  error.copyWith(
                    message: decision.giveUpReason ?? error.message,
                  ),
                );
              }
              if (sleeper != null) {
                await sleeper!(decision.delayMs);
              } else {
                await Future<void>.delayed(
                  Duration(milliseconds: decision.delayMs),
                );
              }
            }
          }
        })
        .then((r) => r);
  }

  static AppError mapUnknown(Object e) =>
      AppError(kind: ErrorKind.unknown, message: e.toString(), cause: e);

  /// S-01：按能力位挑选可用源（当前只有和风天气）。
  ProviderDescriptor pickProvider(Capability capability, GeoPoint coords) =>
      provider.descriptor;

  /// 错误分类的对外入口（C-08）。
  ErrorClassification classify(AppError error) => classifyError(error);

  /// 删除某城市的缓存（隐私承诺：删城市 = 删该城市缓存与坐标）。
  Future<void> purgeCache(Location loc) => cache.remove(cacheKeyFor(loc));

  /// 当前缓存条目数（诊断包用）。
  Future<int> cachedEntryCount() async => (await cache.cachedKeys()).length;

  /// 缓存预算提示（C-06）。
  Future<bool> cacheWithinBudget() async =>
      (await cache.cachedKeys()).length <= kMainCacheCapacity;
}
