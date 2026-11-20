// P2-3：天气刷新后把展示文案同步到桌面小组件；设置页可请求添加 4×2 / 2×2。
import 'package:flutter_test/flutter_test.dart';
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
import 'package:tianqi/domain/models/forecast_data.dart';
import 'package:tianqi/domain/models/geo_point.dart';
import 'package:tianqi/domain/models/legal_consent.dart';
import 'package:tianqi/state/providers.dart';
import 'package:tianqi/ui/strings.dart';

import '../fixtures/consent_fixture.dart';
import '../fixtures/fake_home_widget.dart';
import '../fixtures/fake_provider.dart';
import '../fixtures/forecast_fixture.dart';

const int _kNow = 1794671100;

ForecastData _forecast() => ForecastData.fromApiJson(
  validForecastJson(startTime: _kNow - 2 * 3600, hours: 48, days: 10),
);

class _Harness {
  _Harness() : store = MemoryKeyValueStore(), clock = FixedClock(_kNow) {
    final KeyValueCacheStore cache = KeyValueCacheStore(
      store: store,
      clock: clock,
    );
    provider = FakeWeatherProvider(forecast: _forecast());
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
  final FakeHomeWidgetService widget = FakeHomeWidgetService();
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
          homeWidgetServiceProvider.overrideWithValue(widget),
        ],
        child: const WeatherApp(),
      ),
    );
    await tester.pump();
    await tester.pumpAndSettle(const Duration(milliseconds: 500));
  }
}

void main() {
  setUpAll(tz_data.initializeTimeZones);

  testWidgets('天气出首屏后同步到小组件（不含坐标）', (tester) async {
    final _Harness h = _Harness();
    await h.pumpApp(tester);

    expect(h.widget.updates, isNotEmpty);
    final update = h.widget.last!;
    expect(update.cityName, isNotEmpty);
    expect(update.tempLabel, isNotEmpty);
    expect(update.conditionLabel, isNotEmpty);
    expect(update.toChannelMap().toString(), isNot(contains('30.294')));
    expect(update.toChannelMap().toString(), isNot(contains('120.164')));

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('设置页「添加 4×2 / 2×2」走平台请求', (tester) async {
    final _Harness h = _Harness();
    await h.pumpApp(tester);

    await tester.tap(find.byTooltip(UiStrings.settingsTitle));
    await tester.pumpAndSettle();

    final Finder wide = find.text(UiStrings.widgetAddWide);
    await tester.dragUntilVisible(
      wide,
      find.byType(ListView).last,
      const Offset(0, -250),
    );
    await tester.pumpAndSettle();
    await tester.tap(wide);
    await tester.pump();
    expect(h.widget.pinRequests, <bool>[true]);

    final Finder small = find.text(UiStrings.widgetAddSmall);
    await tester.tap(small);
    await tester.pump();
    expect(h.widget.pinRequests, <bool>[true, false]);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
