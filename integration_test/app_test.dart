// P4-5 端到端验收 + P1-7 帧时采样（integration_test）。
//
// 现状：
// - **本机（开发机）连着真机，可以真跑**；CI（.github/workflows/ci.yml）**不跑**本文件
//   —— runner 上没有设备/模拟器，CI 侧只有 `dart analyze` 的静态检查兜底
//   （API 用错会在 analyze 阶段就暴露）。
// - 真机上的 debug/profile 包 applicationId 带 `.dev` 后缀
//   （见 android/app/build.gradle.kts 的 buildTypes），即 com.qinglan.weather.dev，
//   与已安装的正式包 com.qinglan.weather **并存**：不会覆盖正式包、不丢用户本地数据。
//
// 用法（先 `source scripts/env.sh` 拿到 flutter/PUB_CACHE/镜像变量）：
//
//   # debug 包跑 4 条用例（会装成 com.qinglan.weather.dev）
//   flutter test integration_test/app_test.dart -d 3B667U015TK00000
//
//   # profile 模式：帧率（P1-7）/冷启动（P2-12）的数字只有 profile 下才有意义 ——
//   # debug 有 assert/JIT，帧时天然虚高，不能作为发布依据。
//   flutter drive --profile -d 3B667U015TK00000 \
//     --driver=test_driver/integration_test.dart \
//     --target=integration_test/app_test.dart
//
//   帧时结论看 stdout 里的 `[frame-timing] n=... P50=... P90=... P99=... >32ms=...%` 一行。
//
// 覆盖三条端到端路径 + 一条帧时采样：
//   ① 冷启动 → 主屏渲染主温度；
//   ② 下拉刷新 → 主屏仍可用（不白屏、不抛异常）；
//   ③ 主屏 → 设置页 → 能看到「数据来源」区块 → 返回主屏；
//   ④ 「主屏 → 设置页 → 返回」期间收集 FrameTiming，汇总 P50/P90/P99 与 >32ms 帧占比
//      （只打印，不断言毫秒阈值，因此 debug 下也能跑通）。
//
// 注入原则：
// - 真实联网/定位不可控，所以用 ProviderScope.overrides 注入内存实现 + 假 Provider；
// - 不 import test/fixtures：integration_test 是独立的测试入口，不应依赖 test/ 的
//   私有辅助文件（否则单跑 integration_test 会因相对 import 而不稳），
//   因此把最小必要的 fake 内联在本文件里。
// - 断言只看「与数据源无关」的 UI 事实（温度带 °、设置分区标题），不依赖网络。

// ④ 帧时采样用到的 FrameTiming / TimingsCallback 由 scheduler.dart 重导出；
// kDebugMode / kProfileMode 用来在报告行里标注「这份数字是在哪种模式下采的」。
import 'package:flutter/foundation.dart' show kDebugMode, kProfileMode;
import 'package:flutter/scheduler.dart' show FrameTiming, SchedulerBinding;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/data/latest.dart' as tz_data;

import 'package:tianqi/app.dart';
import 'package:tianqi/core/clock.dart';
import 'package:tianqi/data/cache/cache_store.dart';
import 'package:tianqi/data/cache/key_value_store.dart';
import 'package:tianqi/data/health/request_budget.dart';
import 'package:tianqi/data/location/position_source.dart';
import 'package:tianqi/data/repository/weather_repository.dart';
import 'package:tianqi/domain/models/air_quality.dart';
import 'package:tianqi/domain/models/current_weather.dart';
import 'package:tianqi/domain/models/day_point.dart';
import 'package:tianqi/domain/models/forecast_data.dart';
import 'package:tianqi/domain/models/geo_point.dart';
import 'package:tianqi/domain/models/hour_point.dart';
import 'package:tianqi/domain/models/legal_consent.dart';
import 'package:tianqi/domain/models/life_index.dart';
import 'package:tianqi/domain/models/minutely_point.dart';
import 'package:tianqi/domain/models/weather_alert.dart';
import 'package:tianqi/domain/provider/capability.dart';
import 'package:tianqi/domain/provider/weather_provider.dart';
import 'package:tianqi/state/consent_notifier.dart';
import 'package:tianqi/state/providers.dart';
import 'package:tianqi/ui/screens/settings_screen.dart';
import 'package:tianqi/ui/strings.dart';

/// 固定「现在」，让小时窗口/日界可复现（不依赖设备真实时间）。
const int _kNow = 1794671100;

/// 与 test/fixtures 同构的一份最小「全绿」预报：48 小时 + 10 天 + 实况。
ForecastData _buildForecast() {
  final start = _kNow - 2 * 3600;
  return ForecastData(
    current: const CurrentWeather(
      time: _kNow,
      tempC: 16.3,
      rhPct: 96,
      apparentC: 16.8,
      isDay: false,
      precipMm: 0,
      code: 3,
      cloudPct: 89,
      pressureHpa: 1017.2,
      windKmh: 9.8,
      windDirDeg: 355,
      gustKmh: 21.2,
    ),
    hourly: List<HourPoint>.generate(
      48,
      (int i) => HourPoint(
        time: start + i * 3600,
        tempC: 15.0 + (i % 10),
        code: const <int>[0, 1, 2, 3, 51, 61, 80][i % 7],
        probPct: i % 101,
        pressureHpa: 1010.0 + (i % 10),
        cloudPct: (i * 7) % 101,
        rhPct: 40 + (i % 50),
        windKmh: (i % 40).toDouble(),
      ),
    ),
    daily: List<DayPoint>.generate(
      10,
      (int i) => DayPoint(
        time: start + i * 86400,
        code: 80 - (i % 3),
        tMaxC: 20.0 + i,
        tMinC: 10.0 + i,
        sunrise: start + i * 86400 + 6 * 3600,
        sunset: start + i * 86400 + 18 * 3600,
        uvMax: 2.0 + (i % 8),
        probMaxPct: (i * 11) % 101,
        windMaxKmh: 10.0 + i,
        daylightSec: 12 * 3600,
      ),
    ),
    timezone: 'Asia/Shanghai',
    utcOffsetSeconds: 28800,
  );
}

/// 内存假 Provider：不发网络、不读定位，只回一份固定预报并计数。
class _FakeWeatherProvider implements WeatherProvider {
  _FakeWeatherProvider(this.forecast);

  final ForecastData forecast;

  /// 实际被拉取的次数：用于验证「下拉刷新确实又请求了一次」。
  int forecastCalls = 0;

  static const CapabilitySet _capabilities = CapabilitySet(<Capability>{
    Capability.forecast,
    Capability.hourly,
    Capability.daily,
    Capability.minutely,
    Capability.alert,
    Capability.aqiCn,
    Capability.geocode,
    Capability.indices,
  });

  static const ProviderDescriptor _descriptor = ProviderDescriptor(
    id: 'fake-e2e',
    label: 'Fake E2E',
    declared: _capabilities,
    verified: _capabilities,
    costPerCallYuan: 0,
    attribution: '端到端测试内存假数据源',
    implemented: true,
    priority: 0,
  );

  @override
  ProviderDescriptor get descriptor => _descriptor;

  @override
  CapabilitySet get capabilities => _capabilities;

  @override
  bool covers(GeoPoint p) => true;

  @override
  double get costPerCall => 0;

  @override
  String get attribution => '端到端测试内存假数据源';

  @override
  Future<ForecastData> fetchForecast(GeoPoint p, {required String tz}) async {
    forecastCalls++;
    return forecast;
  }

  @override
  Future<List<MinutelyPoint>> fetchMinutely(GeoPoint p) async =>
      const <MinutelyPoint>[];

  @override
  Future<AirQuality?> fetchAqi(GeoPoint p) async => null;

  @override
  Future<List<WeatherAlert>> fetchAlerts(GeoPoint p) async =>
      const <WeatherAlert>[];

  @override
  Future<List<LifeIndex>> fetchIndices(GeoPoint p) async => const <LifeIndex>[];

  @override
  Future<List<AqiHourPoint>> fetchAqiTrend(GeoPoint p) async =>
      const <AqiHourPoint>[];
}

/// 直接把隐私门判成「已选择」，让测试从主屏开始（否则先测同意页）。
class _DecidedConsentNotifier extends ConsentNotifier {
  @override
  LegalConsent build() =>
      const LegalConsent(status: ConsentStatus.full, isLoaded: true);
}

/// pumpAndSettle 的超时保护。
///
/// 真机上场景层/骨架屏可能有持续性动画，pumpAndSettle 有可能等不到「静止」，
/// 超时后不直接判失败，而是按固定节奏再推进几帧，让断言自己给出结论。
Future<void> _settle(WidgetTester tester) async {
  try {
    await tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 20),
    );
  } on FlutterError {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }
}

/// 按固定节奏推进 N 帧（每帧 16ms ≈ 60Hz 一帧）。
///
/// 帧时采样用例不用 pumpAndSettle：它一旦等到「静止」就停，样本太少；
/// 这里要的是**持续绘制**，所以手动一帧一帧推，让转场动画真的画出来。
Future<void> _pumpFrames(WidgetTester tester, int frames) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// nearest-rank 分位数；[sortedK] 必须已升序。
double _percentile(List<double> sortedK, double p) {
  final int last = sortedK.length - 1;
  return sortedK[(last * p).round().clamp(0, last)];
}

/// 把采样到的帧时汇总成一行 `[frame-timing] ...`。
///
/// 只打印、不断言毫秒阈值：
/// - debug 模式下引擎带 assert / JIT / 无 AOT，帧时天生虚高，拿来卡阈值只会误报；
/// - P1-7 的验收数字必须来自 `flutter drive --profile ...`（mode=profile）。
/// 样本 < 10 帧时直接跳过统计并提示 —— 宁可没有数字，也不要用抖动的个位数样本
/// 造一份看起来很像结论的假数据。
void _reportFrameTimings(List<double> samplesMs) {
  const double budget32 = 32.0; // 60Hz 下 2 帧预算：超过即「掉到 <30fps」
  if (samplesMs.length < 10) {
    debugPrint(
      '[frame-timing] 样本仅 ${samplesMs.length} 帧（<10），跳过 P50/P90/P99 统计：'
      '数量太少没有统计意义（debug 模式的抖动数字不能当结论）。'
      '要正经数字请用 profile：'
      'flutter drive --profile -d <serial> '
      '--driver=test_driver/integration_test.dart '
      '--target=integration_test/app_test.dart',
    );
    return;
  }
  final List<double> sorted = List<double>.of(samplesMs)..sort();
  final int over32 = sorted.where((double v) => v > budget32).length;
  final double over32Pct = over32 * 100.0 / sorted.length;
  final String mode = kDebugMode
      ? 'debug'
      : (kProfileMode ? 'profile' : 'release');
  debugPrint(
    '[frame-timing] n=${sorted.length} '
    'P50=${_percentile(sorted, 0.50).toStringAsFixed(2)}ms '
    'P90=${_percentile(sorted, 0.90).toStringAsFixed(2)}ms '
    'P99=${_percentile(sorted, 0.99).toStringAsFixed(2)}ms '
    '>32ms=${over32Pct.toStringAsFixed(2)}% ($over32/${sorted.length} 帧) '
    'mode=$mode '
    '(sample=主屏↔设置页 往返)',
  );
}

/// 每个用例独立的一套内存依赖（不共享状态、不读真实 SharedPreferences）。
class _Harness {
  _Harness() : store = MemoryKeyValueStore(), clock = FixedClock(_kNow) {
    provider = _FakeWeatherProvider(_buildForecast());
    repo = WeatherRepository(
      provider: provider,
      cache: KeyValueCacheStore(store: store, clock: clock),
      clock: clock,
      sleeper: (_) async {},
      budget: RequestBudget(clock: clock),
    );
  }

  final MemoryKeyValueStore store;
  final FixedClock clock;
  late final _FakeWeatherProvider provider;
  late final WeatherRepository repo;

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          keyValueStoreProvider.overrideWithValue(store),
          consentProvider.overrideWith(_DecidedConsentNotifier.new),
          clockProvider.overrideWithValue(clock),
          positionSourceProvider.overrideWithValue(
            FakePositionSource(position: const GeoPoint(30.294, 120.164)),
          ),
          weatherProviderProvider.overrideWithValue(provider),
          repositoryProvider.overrideWithValue(repo),
        ],
        child: const WeatherApp(),
      ),
    );
    await tester.pump();
    await _settle(tester);
  }

  /// 卸载以触发 dispose（取消 C-11 定时器，避免测试结束后还有后台定时器）。
  Future<void> unmount(WidgetTester tester) =>
      tester.pumpWidget(const SizedBox.shrink());
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(tz_data.initializeTimeZones);

  testWidgets('① 冷启动：主屏渲染主温度（不依赖网络）', (WidgetTester tester) async {
    final h = _Harness();
    await h.pumpApp(tester);

    expect(
      find.textContaining('°'),
      findsWidgets,
      reason: '主温度（带 °）应已渲染，不能停在骨架屏',
    );
    // 头部按钮存在，说明首屏结构已完整挂载。
    expect(find.byIcon(Icons.settings), findsOneWidget);
    expect(
      h.provider.forecastCalls,
      greaterThanOrEqualTo(1),
      reason: '冷启动应拉取至少一次预报',
    );
    expect(tester.takeException(), isNull);

    await h.unmount(tester);
  });

  testWidgets('② 下拉刷新后主屏仍可用', (WidgetTester tester) async {
    final h = _Harness();
    await h.pumpApp(tester);
    final before = h.provider.forecastCalls;

    // 下拉触发 RefreshIndicator（阈值 80dp，这里给足距离与速度）。
    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(0, 360),
      1200,
    );
    // 分几拍推进：滚动动画 → 刷新 → 指示器收起。
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await _settle(tester);

    expect(
      h.provider.forecastCalls,
      greaterThan(before),
      reason: '下拉应触发一次重新拉取',
    );
    expect(find.textContaining('°'), findsWidgets, reason: '刷新后主温度仍应展示');
    expect(tester.takeException(), isNull);

    await h.unmount(tester);
  });

  testWidgets('③ 设置页展示「数据来源」区块并可返回主屏', (WidgetTester tester) async {
    final h = _Harness();
    await h.pumpApp(tester);

    await tester.tap(find.byIcon(Icons.settings));
    await _settle(tester);
    expect(
      find.text(UiStrings.settingsTitle),
      findsOneWidget,
      reason: '应进入设置页',
    );

    // 「数据来源」是设置页最后一张卡片，需要滚动才会构建。
    // 明确限定在设置页自己的 Scrollable 里，避免被下层的首页滚动视图干扰。
    await tester.scrollUntilVisible(
      find.text(UiStrings.dataSourceSection),
      280,
      scrollable: find.descendant(
        of: find.byType(SettingsScreen),
        matching: find.byType(Scrollable),
      ),
      maxScrolls: 30,
    );
    await _settle(tester);
    expect(
      find.text(UiStrings.dataSourceSection),
      findsOneWidget,
      reason: '设置页应能看到「数据来源」区块',
    );

    // 返回主屏：BackButton 由 ScenePageScaffold 提供。
    await tester.tap(find.byType(BackButton));
    await _settle(tester);

    expect(find.byIcon(Icons.settings), findsOneWidget);
    expect(find.textContaining('°'), findsWidgets, reason: '返回后主屏数据应还在');
    expect(tester.takeException(), isNull);

    await h.unmount(tester);
  });

  // ④ P1-7 帧时采样：只打印结论，不设毫秒阈值。
  //
  // 为什么单独一条用例：需要「主屏 ↔ 设置页」这种真实路由转场（多个 BackdropFilter
  // 叠加的区间正是 P1-7 要看的），而且采样期间要持续出帧；混进 ①②③ 会互相干扰
  // （pumpAndSettle 等到静止就停，样本反而更少）。
  //
  // 为什么在 debug 下也能跑：样本 <10 帧只打印提示、n≥10 才统计；断言只落在
  // 「路由确实切换成功」这种与性能无关的事实上，所以 debug 不会因帧慢而红。
  testWidgets('④ 帧时采样：主屏 ↔ 设置页 往返（只打印 P50/P90/P99）', (
    WidgetTester tester,
  ) async {
    final h = _Harness();
    await h.pumpApp(tester);

    // 单位：毫秒，取 FrameTiming.totalSpan（build + raster + 排队，这才是用户感知的帧时）。
    final List<double> samplesMs = <double>[];
    void collectTimings(List<FrameTiming> timings) {
      for (final FrameTiming t in timings) {
        samplesMs.add(t.totalSpan.inMicroseconds / 1000.0);
      }
    }

    final SchedulerBinding binding = SchedulerBinding.instance;
    binding.addTimingsCallback(collectTimings);

    var enteredSettings = false;
    var returnedHome = false;
    try {
      // 主屏 → 设置页：推帧而不是 pumpAndSettle，让转场动画持续出帧。
      await tester.tap(find.byIcon(Icons.settings));
      await _pumpFrames(tester, 30); // ≈480ms，覆盖 ~300ms 的路由转场
      enteredSettings =
          find.text(UiStrings.settingsTitle).evaluate().isNotEmpty;

      // 设置页 → 主屏。
      final Finder back = find.byType(BackButton);
      if (back.evaluate().isNotEmpty) {
        await tester.tap(back);
        await _pumpFrames(tester, 30);
      }
      returnedHome = find.byIcon(Icons.settings).evaluate().isNotEmpty;

      // 再推几帧：FrameTiming 是引擎异步批量回报的，多推几帧把最后一批冲出来。
      await _pumpFrames(tester, 10);
    } finally {
      // 无论断言成败都要摘掉回调，否则跨用例泄漏采样（这个 binding 是全局单例）。
      binding.removeTimingsCallback(collectTimings);
    }

    _reportFrameTimings(samplesMs);

    expect(enteredSettings, isTrue, reason: '应能进入设置页，否则采样区间无效（空跑）');
    expect(returnedHome, isTrue, reason: '应能返回主屏，否则采样区间无效（空跑）');
    expect(tester.takeException(), isNull);

    await h.unmount(tester);
  });
}
