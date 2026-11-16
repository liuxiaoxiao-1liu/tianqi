import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/result.dart';
import '../core/startup_trace.dart';
import '../data/repository/swr.dart';
import '../domain/models/air_quality.dart';
import '../domain/models/forecast_data.dart';
import '../domain/models/life_index.dart';
import '../domain/models/location.dart';
import '../domain/models/minutely_point.dart';
import '../domain/models/page_state.dart';
import '../domain/models/settings.dart';
import '../domain/models/snapshot.dart';
import '../domain/models/weather_alert.dart';
import '../domain/merge/t04_partial.dart';
import '../domain/policy/c09_page_state.dart';
import '../domain/view/build_view_data.dart';
import '../domain/view/view_data.dart';
import 'city_notifier.dart';
import 'providers.dart';

/// 主屏状态：PageState（模式/降级）+ ViewData（渲染好的数值）。
class WeatherState {
  const WeatherState({
    this.location,
    this.page = const PageState(mode: PageMode.loading),
    this.view,
    this.error,
    this.isRefreshing = false,
  });

  final Location? location;
  final PageState page;
  final ViewData? view;

  /// 最近一次后台错误（C-08 角标文案来源）。
  final AppError? error;

  final bool isRefreshing;

  bool get hasData => view != null;
  bool get isFatal => page.mode == PageMode.fatal;
  bool get isLoading => page.mode == PageMode.loading;

  WeatherState copyWith({
    Location? location,
    PageState? page,
    ViewData? view,
    AppError? error,
    bool? isRefreshing,
  }) => WeatherState(
    location: location ?? this.location,
    page: page ?? this.page,
    view: view ?? this.view,
    error: error ?? this.error,
    isRefreshing: isRefreshing ?? this.isRefreshing,
  );
}

/// 合成 ViewData 所需的输入快照。
///
/// 设置变化（单位 / AQI 口径）时必须用同一份输入重算 ViewData，
/// 否则「改了单位要等下一次加载才生效」——见 06 §5 第 12 条。
class _ComposeArgs {
  const _ComposeArgs({
    required this.loc,
    required this.forecast,
    required this.forecastStatus,
    required this.aqi,
    required this.aqiStatus,
    required this.minutely,
    required this.minutelyStatus,
    required this.alerts,
    required this.alertsStatus,
    required this.indices,
    required this.indicesStatus,
    required this.aqiTrend,
    required this.aqiTrendStatus,
    required this.refreshing,
    required this.clockNow,
    this.error,
    this.snapshot,
  });

  final Location loc;
  final Section<ForecastData>? forecast;
  final SourceStatus forecastStatus;
  final Section<AirQuality>? aqi;
  final SourceStatus aqiStatus;
  final Section<List<MinutelyPoint>>? minutely;
  final SourceStatus minutelyStatus;
  final Section<List<WeatherAlert>>? alerts;
  final SourceStatus alertsStatus;
  final Section<List<LifeIndex>>? indices;
  final SourceStatus indicesStatus;
  final Section<List<AqiHourPoint>>? aqiTrend;
  final SourceStatus aqiTrendStatus;
  final bool refreshing;
  final AppError? error;
  final int clockNow;
  final Snapshot? snapshot;
}

/// 三源采集结果。
class _Collected<T> {
  const _Collected({this.section, required this.status, this.error});

  final Section<T>? section;
  final SourceStatus status;
  final AppError? error;
}

class WeatherNotifier extends Notifier<WeatherState> {
  int _loadToken = 0;
  String? _loadingId;

  /// P2-12 冷启动首帧埋点：只认第一次真正跑完缓存读取的那次 `_load`。
  ///
  /// 冷启动可能因「城市初始化 / 监听切城」连触发两次 `_load`，被后一次用
  /// token 作废的那次不能污染埋点；因此先用局部 trace 记录，token 仍有效时
  /// 才把它提交为 [_coldStartTrace]。
  StartupTrace? _coldStartTrace;
  bool _coldStartTraceClaimed = false;

  /// 冷启动埋点（测试读取；profile 日志在首帧时打印一次）。
  StartupTrace get startupTrace => _coldStartTrace ??= StartupTrace();

  /// 最近一次合成 ViewData 的输入（用于设置变化后重算）。
  _ComposeArgs? _lastArgs;

  @override
  WeatherState build() {
    ref.listen<CityListState>(cityListProvider, (previous, next) {
      final target = next.current;
      if (target == null) return;
      if (next.isInitialized && _loadingId != target.id) {
        Future.microtask(() => loadCity(target));
      }
    });

    // 单位 / AQI 口径变化 → 只重算 ViewData，不发请求（T-05 不产生网络请求）。
    ref.listen<AppSettings>(settingsProvider, (
      AppSettings? previous,
      AppSettings next,
    ) {
      if (previous?.units == next.units &&
          previous?.showRealtimeAqi == next.showRealtimeAqi) {
        return;
      }
      _recompose();
    });

    final current = ref.read(cityListProvider).current;
    Future.microtask(() async {
      await ref.read(cityListProvider.notifier).init();
      final loc = ref.read(cityListProvider).current ?? current;
      if (loc != null && _loadingId == null) await loadCity(loc);
    });

    return const WeatherState();
  }

  /// 切换城市并立即加载（§3.4：有缓存立刻显示，再后台刷新）。
  ///
  /// 切城市是用户的显式动作，按「手动刷新」对待（预算耗尽时仍允许）。
  Future<void> loadCity(Location loc, {bool force = false}) async {
    _loadingId = loc.id;
    await _load(loc, force: force, manual: true);
  }

  /// 刷新。`manual: true` 表示用户显式触发（下拉/重试），预算耗尽时仍允许。
  Future<void> refresh({bool force = true, bool manual = false}) async {
    final loc = state.location ?? ref.read(cityListProvider).current;
    if (loc == null) return;
    await _load(loc, force: force, manual: manual);
  }

  Future<void> retry() => refresh(force: true, manual: true);

  Future<void> _load(
    Location loc, {
    required bool force,
    bool manual = false,
  }) async {
    // P1-2 / P4-7：S-04 真正接线——预算耗尽后只接受手动刷新，自动刷新直接跳过网络。
    final cost = ref.read(costProvider.notifier).evaluate(manual: manual);
    if (cost.blocksAutomatic && !manual) {
      state = state.copyWith(
        page: state.page,
        error: const AppError(
          kind: ErrorKind.rateLimited,
          message: 'cost_degrade_to_cache',
        ),
      );
      return;
    }

    final token = ++_loadToken;
    final repo = ref.read(repositoryProvider);
    final clock = ref.read(clockProvider);

    // P2-12：冷启动只埋一次；被 token 作废的那次不提交。
    final trace = _coldStartTraceClaimed ? null : StartupTrace();

    // ---- 阶段 1：缓存预热（有缓存先出屏，§3.1 首帧 ≤ 400ms）----
    trace?.mark(StartupMarks.cacheReadStart);
    final snapshot = await repo.readSnapshot(loc);
    if (token != _loadToken) return;
    if (trace != null) {
      _coldStartTraceClaimed = true;
      _coldStartTrace = trace;
      trace.mark(StartupMarks.cacheReadEnd);
    }

    final cachedForecast = snapshot?.forecast;
    final cachedAqi = snapshot?.aqi;
    final cachedMinutely = snapshot?.minutely;
    final cachedAlerts = snapshot?.alerts;
    final cachedIndices = snapshot?.indices;
    final cachedAqiTrend = snapshot?.aqiTrend;

    if (cachedForecast != null) {
      _emit(
        loc: loc,
        forecast: cachedForecast,
        forecastStatus: SourceStatus.stale,
        aqi: cachedAqi,
        aqiStatus: cachedAqi == null ? SourceStatus.absent : SourceStatus.stale,
        minutely: cachedMinutely,
        minutelyStatus: cachedMinutely == null
            ? SourceStatus.absent
            : SourceStatus.stale,
        alerts: cachedAlerts,
        alertsStatus: cachedAlerts == null
            ? SourceStatus.absent
            : SourceStatus.stale,
        indices: cachedIndices,
        indicesStatus: cachedIndices == null
            ? SourceStatus.absent
            : SourceStatus.stale,
        aqiTrend: cachedAqiTrend,
        aqiTrendStatus: cachedAqiTrend == null
            ? SourceStatus.absent
            : SourceStatus.stale,
        refreshing: true,
      );
    } else {
      state = WeatherState(
        location: loc,
        page: const PageState(mode: PageMode.loading),
        isRefreshing: true,
      );
    }
    // 有缓存时首帧就在这里出屏（无缓存时为 null，不会记 mark）。
    _markFirstFrame(trace);

    // ---- 阶段 2：预报（SWR 流）----
    Section<ForecastData>? forecast = cachedForecast;
    var forecastStatus = cachedForecast == null
        ? SourceStatus.loading
        : SourceStatus.stale;
    AppError? lastError;

    trace?.mark(StartupMarks.networkStart);
    await for (final event in repo.watchForecast(loc, force: force)) {
      if (token != _loadToken) return;
      switch (event) {
        case SwrFresh<ForecastData>(:final section):
          forecast = section;
          forecastStatus = SourceStatus.fresh;
          lastError = null;
        case SwrStale<ForecastData>(:final section):
          forecast = section;
          forecastStatus = SourceStatus.stale;
        case SwrLoading<ForecastData>():
          forecastStatus = SourceStatus.loading;
        case SwrBackgroundError<ForecastData>(:final error):
          lastError = error;
          forecastStatus = forecast == null
              ? SourceStatus.error
              : SourceStatus.stale;
        case SwrError<ForecastData>(:final error):
          lastError = error;
          forecastStatus = SourceStatus.error;
      }
      _emit(
        loc: loc,
        forecast: forecast,
        forecastStatus: forecastStatus,
        aqi: cachedAqi,
        aqiStatus: cachedAqi == null ? SourceStatus.absent : SourceStatus.stale,
        minutely: cachedMinutely,
        minutelyStatus: cachedMinutely == null
            ? SourceStatus.absent
            : SourceStatus.stale,
        alerts: cachedAlerts,
        alertsStatus: cachedAlerts == null
            ? SourceStatus.absent
            : SourceStatus.stale,
        indices: cachedIndices,
        indicesStatus: cachedIndices == null
            ? SourceStatus.absent
            : SourceStatus.stale,
        aqiTrend: cachedAqiTrend,
        aqiTrendStatus: cachedAqiTrend == null
            ? SourceStatus.absent
            : SourceStatus.stale,
        refreshing: true,
        error: lastError,
      );
      // 无缓存时首个带 view 的状态来自这里（网络事件），有缓存时这步是空操作。
      _markFirstFrame(trace);
    }

    // ---- 阶段 3：AQI + 分钟级（并行；首屏 HTTP 并发 ≤ 2）----
    final aqiFuture = _collect<AirQuality>(repo.watchAqi(loc, force: force));
    final minutelyFuture = _collect<List<MinutelyPoint>>(
      repo.watchMinutely(loc, forecast: forecast, force: force),
    );
    final results = await Future.wait<dynamic>([aqiFuture, minutelyFuture]);
    if (token != _loadToken) return;

    final aqiResult = results[0] as _Collected<AirQuality>;
    final minutelyResult = results[1] as _Collected<List<MinutelyPoint>>;

    // ---- 阶段 4：预警 + 生活指数（不阻塞首屏；两路并行，首屏并发仍 ≤ 2）----
    final tailResults = await Future.wait<dynamic>(<Future<dynamic>>[
      _collect<List<WeatherAlert>>(repo.watchAlerts(loc, force: force)),
      _collect<List<LifeIndex>>(repo.watchIndices(loc, force: force)),
      _collect<List<AqiHourPoint>>(repo.watchAqiTrend(loc, force: force)),
    ]);
    if (token != _loadToken) return;

    final alertsResult = tailResults[0] as _Collected<List<WeatherAlert>>;
    final indicesResult = tailResults[1] as _Collected<List<LifeIndex>>;
    final aqiTrendResult = tailResults[2] as _Collected<List<AqiHourPoint>>;

    state = _compose(
      loc: loc,
      forecast: forecast,
      forecastStatus: forecastStatus,
      aqi: aqiResult.section,
      aqiStatus: aqiResult.status,
      minutely: minutelyResult.section,
      minutelyStatus: minutelyResult.status,
      alerts: alertsResult.section ?? cachedAlerts,
      alertsStatus: alertsResult.section == null
          ? (cachedAlerts == null ? alertsResult.status : SourceStatus.stale)
          : alertsResult.status,
      indices: indicesResult.section,
      indicesStatus: indicesResult.status,
      aqiTrend: aqiTrendResult.section,
      aqiTrendStatus: aqiTrendResult.status,
      refreshing: false,
      error:
          lastError ??
          aqiResult.error ??
          minutelyResult.error ??
          alertsResult.error ??
          indicesResult.error ??
          aqiTrendResult.error,
      clockNow: clock.now(),
      snapshot: snapshot,
    );
    // 一轮请求结束：用最新计数重新评估成本（驱动调度器降频与提示）。
    ref.read(costProvider.notifier).evaluate();
  }

  Future<_Collected<T>> _collect<T>(Stream<SwrEvent<T>> stream) async {
    Section<T>? section;
    var status = SourceStatus.loading;
    AppError? error;
    await for (final event in stream) {
      switch (event) {
        case SwrFresh<T>(section: final s):
          section = s;
          status = SourceStatus.fresh;
        case SwrStale<T>(section: final s):
          section = s;
          status = SourceStatus.stale;
        case SwrLoading<T>():
          status = section == null ? SourceStatus.loading : SourceStatus.stale;
        case SwrBackgroundError<T>(error: final e):
          error = e;
          status = section == null ? SourceStatus.error : SourceStatus.stale;
        case SwrError<T>(error: final e):
          error = e;
          if (section == null) status = SourceStatus.error;
      }
    }
    return _Collected<T>(section: section, status: status, error: error);
  }

  /// P2-12：第一次把带 `ViewData` 的状态推出去时记 `first_frame`。
  ///
  /// 有缓存时它发生在 `network_start` 之前（首帧来自缓存）；
  /// 无缓存时骨架没有 view，只能等网络事件，顺序自然反过来。
  void _markFirstFrame(StartupTrace? trace) {
    if (trace == null) return;
    if (state.view == null) return;
    if (trace.markIndex(StartupMarks.firstFrame) != null) return;
    trace.mark(StartupMarks.firstFrame);
    if (kDebugMode || kProfileMode) {
      // profile 日志即可看到阶段耗时；release 不打印。
      final parts = trace
          .summary()
          .entries
          .map((e) => '${e.key}=${e.value}ms')
          .join(' ');
      debugPrint('[startup] first_frame  $parts');
    }
  }

  void _emit({
    required Location loc,
    required Section<ForecastData>? forecast,
    required SourceStatus forecastStatus,
    required Section<AirQuality>? aqi,
    required SourceStatus aqiStatus,
    required Section<List<MinutelyPoint>>? minutely,
    required SourceStatus minutelyStatus,
    required Section<List<WeatherAlert>>? alerts,
    required SourceStatus alertsStatus,
    required Section<List<LifeIndex>>? indices,
    required SourceStatus indicesStatus,
    required Section<List<AqiHourPoint>>? aqiTrend,
    required SourceStatus aqiTrendStatus,
    required bool refreshing,
    AppError? error,
  }) {
    state = _compose(
      loc: loc,
      forecast: forecast,
      forecastStatus: forecastStatus,
      aqi: aqi,
      aqiStatus: aqiStatus,
      minutely: minutely,
      minutelyStatus: minutelyStatus,
      alerts: alerts,
      alertsStatus: alertsStatus,
      indices: indices,
      indicesStatus: indicesStatus,
      aqiTrend: aqiTrend,
      aqiTrendStatus: aqiTrendStatus,
      refreshing: refreshing,
      error: error,
      clockNow: ref.read(clockProvider).now(),
    );
  }

  /// 用最近一次输入重算 ViewData（设置变化时调用；clockNow 取当前时间，
  /// 让「x 分钟前」跟着走）。
  void _recompose() {
    final args = _lastArgs;
    if (args == null) return;
    state = _compose(
      loc: args.loc,
      forecast: args.forecast,
      forecastStatus: args.forecastStatus,
      aqi: args.aqi,
      aqiStatus: args.aqiStatus,
      minutely: args.minutely,
      minutelyStatus: args.minutelyStatus,
      alerts: args.alerts,
      alertsStatus: args.alertsStatus,
      indices: args.indices,
      indicesStatus: args.indicesStatus,
      aqiTrend: args.aqiTrend,
      aqiTrendStatus: args.aqiTrendStatus,
      refreshing: args.refreshing,
      error: args.error,
      clockNow: ref.read(clockProvider).now(),
      snapshot: args.snapshot,
    );
  }

  WeatherState _compose({
    required Location loc,
    required Section<ForecastData>? forecast,
    required SourceStatus forecastStatus,
    required Section<AirQuality>? aqi,
    required SourceStatus aqiStatus,
    required Section<List<MinutelyPoint>>? minutely,
    required SourceStatus minutelyStatus,
    required Section<List<WeatherAlert>>? alerts,
    required SourceStatus alertsStatus,
    required Section<List<LifeIndex>>? indices,
    required SourceStatus indicesStatus,
    required Section<List<AqiHourPoint>>? aqiTrend,
    required SourceStatus aqiTrendStatus,
    required bool refreshing,
    AppError? error,
    required int clockNow,
    Snapshot? snapshot,
  }) {
    _lastArgs = _ComposeArgs(
      loc: loc,
      forecast: forecast,
      forecastStatus: forecastStatus,
      aqi: aqi,
      aqiStatus: aqiStatus,
      minutely: minutely,
      minutelyStatus: minutelyStatus,
      alerts: alerts,
      alertsStatus: alertsStatus,
      indices: indices,
      indicesStatus: indicesStatus,
      aqiTrend: aqiTrend,
      aqiTrendStatus: aqiTrendStatus,
      refreshing: refreshing,
      error: error,
      clockNow: clockNow,
      snapshot: snapshot,
    );

    final statuses = <SourceKind, SourceStatus>{
      SourceKind.forecast: forecastStatus,
      SourceKind.aqi: aqiStatus,
      SourceKind.minutely: minutelyStatus,
      SourceKind.alerts: alertsStatus,
      SourceKind.indices: indicesStatus,
      SourceKind.aqiTrend: aqiTrendStatus,
    };

    // T-04 部分成功合并：只有 forecast 是致命项。
    final pageData = mergePartial(
      PartialMergeInput(
        forecast: forecast == null
            ? Err<Section<ForecastData>>(
                error ?? const AppError(kind: ErrorKind.unknown),
              )
            : Ok<Section<ForecastData>>(forecast),
        cachedForecast: forecastStatus == SourceStatus.stale ? forecast : null,
        aqi: aqi == null
            ? Err<Section<AirQuality>>(
                error ?? const AppError(kind: ErrorKind.unknown),
              )
            : Ok<Section<AirQuality>>(aqi),
        minutely: switch (minutelyStatus) {
          SourceStatus.error => Err<Section<List<MinutelyPoint>>>(
            error ?? const AppError(kind: ErrorKind.unknown),
          ),
          SourceStatus.fresh || SourceStatus.stale =>
            minutely == null
                ? null
                : Ok<Section<List<MinutelyPoint>>>(minutely),
          _ => null,
        },
        alerts: switch (alertsStatus) {
          SourceStatus.error => Err<Section<List<WeatherAlert>>>(
            error ?? const AppError(kind: ErrorKind.unknown),
          ),
          SourceStatus.fresh || SourceStatus.stale =>
            alerts == null ? null : Ok<Section<List<WeatherAlert>>>(alerts),
          _ => null,
        },
        cachedAlerts: alertsStatus == SourceStatus.stale ? alerts : null,
        indices: switch (indicesStatus) {
          SourceStatus.error => Err<Section<List<LifeIndex>>>(
            error ?? const AppError(kind: ErrorKind.unknown),
          ),
          SourceStatus.fresh || SourceStatus.stale =>
            indices == null ? null : Ok<Section<List<LifeIndex>>>(indices),
          _ => null,
        },
        aqiTrend: switch (aqiTrendStatus) {
          SourceStatus.error => Err<Section<List<AqiHourPoint>>>(
            error ?? const AppError(kind: ErrorKind.unknown),
          ),
          SourceStatus.fresh || SourceStatus.stale =>
            aqiTrend == null ? null : Ok<Section<List<AqiHourPoint>>>(aqiTrend),
          _ => null,
        },
      ),
    );

    final hasCache = snapshot?.forecast != null || forecast != null;
    final page = composePageState(
      statuses: statuses,
      hasForecastCache: hasCache,
      data: pageData,
    );

    // C-09 可能补上降级标记（如 forecast error + 有缓存）。
    final mergedData = PageData(
      forecast: pageData.forecast,
      aqi: pageData.aqi,
      minutely: pageData.minutely,
      alerts: pageData.alerts,
      indices: pageData.indices,
      aqiTrend: pageData.aqiTrend,
      degraded: pageData.degraded.addAll(page.degraded.values),
    );

    ViewData? view;
    final section = mergedData.forecast;
    if (section != null) {
      view = buildViewData(
        forecast: section,
        location: loc,
        settings: ref.read(settingsProvider),
        now: clockNow,
        timeBase: ref.read(timeBaseProvider),
        aqi: mergedData.aqi,
        minutely: mergedData.minutely,
        alerts: mergedData.alerts?.data ?? const [],
        indices: mergedData.indices,
        aqiTrend: mergedData.aqiTrend,
        degraded: mergedData.degraded,
        capabilities: null,
      );
    }

    return WeatherState(
      location: loc,
      page: page.copyWith(data: mergedData),
      view: view,
      error: error,
      isRefreshing: refreshing,
    );
  }
}
