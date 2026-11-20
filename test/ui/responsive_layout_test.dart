// U-10 大屏响应式：单列/双列阈值是纯计算，主屏是否真的并排要看真实 Widget 树。
//
// 上半部分测策略本身（阈值、字号优先、超宽屏留白），
// 下半部分在两个窗口尺寸下跑真主屏：宽窗口「逐小时/7 天」在左、指标网格在右；
// 窄窗口一律单列，顺序与原来一致。
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/data/latest.dart' as tz_data;

import 'package:tianqi/app.dart';
import 'package:tianqi/core/clock.dart';
import 'package:tianqi/data/cache/cache_store.dart';
import 'package:tianqi/data/cache/key_value_store.dart';
import 'package:tianqi/data/health/request_budget.dart';
import 'package:tianqi/data/location/position_source.dart';
import 'package:tianqi/data/repository/weather_repository.dart';
import 'package:tianqi/domain/models/forecast_data.dart';
import 'package:tianqi/domain/models/geo_point.dart';
import 'package:tianqi/domain/models/legal_consent.dart';
import 'package:tianqi/state/providers.dart';
import 'package:tianqi/ui/layout/u10_responsive.dart';
import 'package:tianqi/ui/widgets/daily_list.dart';
import 'package:tianqi/ui/widgets/metrics_grid.dart';

import '../fixtures/consent_fixture.dart';
import '../fixtures/fake_provider.dart';
import '../fixtures/forecast_fixture.dart';

const int kNow = 1794671100;

class _Harness {
  _Harness() : store = MemoryKeyValueStore(), clock = FixedClock(kNow) {
    cache = KeyValueCacheStore(store: store, clock: clock);
    provider = FakeWeatherProvider(
      forecast: ForecastData.fromApiJson(
        validForecastJson(startTime: kNow - 2 * 3600, hours: 48, days: 10),
      ),
    );
    repo = WeatherRepository(
      provider: provider,
      cache: cache,
      clock: clock,
      sleeper: (_) async {},
      budget: RequestBudget(clock: clock),
    );
  }

  final MemoryKeyValueStore store;
  final FixedClock clock;
  late final KeyValueCacheStore cache;
  late final FakeWeatherProvider provider;
  late final WeatherRepository repo;

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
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
      ),
    );
    await tester.pump();
    await tester.pumpAndSettle(const Duration(milliseconds: 500));
  }

  Future<void> unmount(WidgetTester tester) =>
      tester.pumpWidget(const SizedBox.shrink());
}

void main() {
  setUpAll(tz_data.initializeTimeZones);

  group('ResponsivePolicy（纯计算）', () {
    test('窄窗口单列、够宽才双列', () {
      expect(
        ResponsivePolicy.from(width: 719, textScale: 1).columns,
        HomeColumns.single,
      );
      expect(
        ResponsivePolicy.from(width: 720, textScale: 1).columns,
        HomeColumns.two,
      );
      expect(
        ResponsivePolicy.from(width: 1024, textScale: 1).columns,
        HomeColumns.two,
      );
    });

    test('大字号优先单列：双列会把卡片压到读不清', () {
      expect(
        ResponsivePolicy.from(width: 1024, textScale: 1.30).isTwoColumn,
        isTrue,
        reason: '1.30 是 U-06 的 normal 上界，仍可双列',
      );
      expect(
        ResponsivePolicy.from(width: 1024, textScale: 1.31).isTwoColumn,
        isFalse,
      );
      expect(
        ResponsivePolicy.from(width: 1024, textScale: 2.0).isTwoColumn,
        isFalse,
      );
    });

    test('超宽屏留白：内容不超过上限，多余宽度两侧平分', () {
      final wide = ResponsivePolicy.from(width: 1600, textScale: 1);
      expect(wide.contentWidth, ResponsivePolicy.maxContentWidth);
      expect(wide.sidePadding(16), (1600 - ResponsivePolicy.maxContentWidth) / 2);

      final normal = ResponsivePolicy.from(width: 400, textScale: 1);
      expect(normal.contentWidth, 400);
      expect(normal.sidePadding(16), 16, reason: '窄屏只留基础边距');
    });
  });

  testWidgets('宽窗口（1000×2000）：主屏双列并排，无溢出', (tester) async {
    tester.view.physicalSize = const Size(1000, 2000);
    tester.view.devicePixelRatio = 1.0;
    final h = _Harness();
    await h.pumpApp(tester);

    expect(tester.takeException(), isNull);

    final daily = find.byType(DailyList);
    final metrics = find.byType(MetricsGrid);
    expect(daily, findsOneWidget);
    expect(metrics, findsOneWidget);

    // 左列起点在左半屏，右列起点在右半屏 → 确实是并排而不是上下堆叠。
    expect(tester.getTopLeft(daily).dx, lessThan(500));
    expect(tester.getTopLeft(metrics).dx, greaterThan(500));

    await h.unmount(tester);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('窄窗口（400×2000）：单列，指标网格在 7 天列表下方且左对齐', (tester) async {
    tester.view.physicalSize = const Size(400, 2000);
    tester.view.devicePixelRatio = 1.0;
    final h = _Harness();
    await h.pumpApp(tester);

    expect(tester.takeException(), isNull);

    final daily = find.byType(DailyList);
    final metrics = find.byType(MetricsGrid);
    expect(daily, findsOneWidget);
    expect(metrics, findsOneWidget);

    final dailyBox = tester.getRect(daily);
    final metricsBox = tester.getRect(metrics);
    expect(metricsBox.top, greaterThan(dailyBox.bottom), reason: '单列应上下堆叠');
    expect((metricsBox.left - dailyBox.left).abs(), lessThan(1), reason: '单列左对齐');

    await h.unmount(tester);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}
