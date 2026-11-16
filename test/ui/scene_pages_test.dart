// 二级页面统一壳：设置/搜索/城市页可进入、无布局异常（ScenePageScaffold）。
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
import 'package:tianqi/state/providers.dart';
import 'package:tianqi/ui/strings.dart';

import 'package:tianqi/domain/models/legal_consent.dart';

import '../fixtures/consent_fixture.dart';
import '../fixtures/fake_provider.dart';
import '../fixtures/forecast_fixture.dart';

const int _kNow = 1794671100;

ForecastData _forecast() => ForecastData.fromApiJson(
  validForecastJson(startTime: _kNow - 2 * 3600, hours: 48, days: 10),
);

class _Harness {
  _Harness() : store = MemoryKeyValueStore(), clock = FixedClock(_kNow) {
    final cache = KeyValueCacheStore(store: store, clock: clock);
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
}

void main() {
  setUpAll(tz_data.initializeTimeZones);

  testWidgets('设置/搜索/城市页统一壳：可进入、无异常', (tester) async {
    final h = _Harness();
    await h.pumpApp(tester);

    await tester.tap(find.byTooltip(UiStrings.settingsTitle));
    await tester.pumpAndSettle();
    expect(find.text(UiStrings.unitsSection), findsWidgets);
    expect(tester.takeException(), isNull);

    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip(UiStrings.searchTitle));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.location_on).first);
    await tester.pumpAndSettle();
    expect(find.text(UiStrings.citiesTitle), findsWidgets);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('二级页面大字号：不溢出', (tester) async {
    final h = _Harness();
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;

    await h.pumpApp(tester);
    await tester.tap(find.byTooltip(UiStrings.settingsTitle));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(UiStrings.searchTitle));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    tester.platformDispatcher.clearTextScaleFactorTestValue();
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
