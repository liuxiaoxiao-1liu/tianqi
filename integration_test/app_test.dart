// P4-5 端到端验收骨架（integration_test）。
//
// ⚠️ 本机**没有连接 Android 设备**：这个文件目前只保证能编译，真正执行需要
// 真机/模拟器：
//     source scripts/env.sh
//     flutter test integration_test/app_test.dart
// CI（.github/workflows/ci.yml）**不跑**本文件 —— runner 上没有设备/模拟器。
//
// 覆盖三条端到端路径：
//   ① 冷启动 → 主屏渲染主温度；
//   ② 下拉刷新 → 主屏仍可用（不白屏、不抛异常）；
//   ③ 主屏 → 设置页 → 能看到「数据来源」区块 → 返回主屏。
//
// 注入原则：
// - 真实联网/定位不可控，所以用 ProviderScope.overrides 注入内存实现 + 假 Provider；
// - 不 import test/fixtures：integration_test 是独立的测试入口，不应依赖 test/ 的
//   私有辅助文件（否则单跑 integration_test 会因相对 import 而不稳），
//   因此把最小必要的 fake 内联在本文件里。
// - 断言只看「与数据源无关」的 UI 事实（温度带 °、设置分区标题），不依赖网络。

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
}
