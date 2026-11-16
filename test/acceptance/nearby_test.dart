// P2-11「附近城市」：仓库、状态、UI 三段验收。
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tianqi/core/clock.dart';
import 'package:tianqi/data/api/qweather_api.dart';
import 'package:tianqi/data/cache/cache_store.dart';
import 'package:tianqi/data/cache/key_value_store.dart';
import 'package:tianqi/data/health/request_budget.dart';
import 'package:tianqi/data/http/json_http_client.dart';
import 'package:tianqi/data/repository/weather_repository.dart';
import 'package:tianqi/domain/models/forecast_data.dart';
import 'package:tianqi/domain/models/geo_point.dart';
import 'package:tianqi/domain/models/geocandidate.dart';
import 'package:tianqi/domain/models/legal_consent.dart';
import 'package:tianqi/state/nearby_notifier.dart';
import 'package:tianqi/state/providers.dart';
import 'package:tianqi/ui/strings.dart';
import 'package:tianqi/ui/widgets/nearby_cities_section.dart';

import '../fixtures/consent_fixture.dart';
import '../fixtures/fake_provider.dart';
import '../fixtures/forecast_fixture.dart';

const int kNow = 1794671100;

WeatherRepository _repoWith(http.Client client) {
  final store = MemoryKeyValueStore();
  final clock = FixedClock(kNow);
  return WeatherRepository(
    provider: FakeWeatherProvider(
      forecast: ForecastData.fromApiJson(validForecastJson(startTime: kNow - 7200)),
    ),
    cache: KeyValueCacheStore(store: store, clock: clock),
    clock: clock,
    sleeper: (_) async {},
    budget: RequestBudget(clock: clock),
    qweather: QWeatherApi(
      host: 'h.qweatherapi.com',
      apiKey: 'k',
      http: JsonHttpClient(client: client),
    ),
  );
}

String _geoJson() => '''
{"code":"200","location":[
  {"id":"101210101","name":"杭州","lat":"30.29","lon":"120.16","adm1":"浙江省","country":"中国","tz":"Asia/Shanghai","type":"city","rank":"15"},
  {"id":"101210501","name":"绍兴","lat":"30.00","lon":"120.58","adm1":"浙江省","country":"中国","tz":"Asia/Shanghai","type":"city","rank":"30"}
]}
''';

GeoCandidate _candidate(int id, String name) => GeoCandidate(
  id: id,
  name: name,
  lat: 30.29,
  lon: 120.16,
  admin1: '浙江省',
  timezone: 'Asia/Shanghai',
);

void main() {
  group('仓库', () {
    test('按坐标查附近城市，location 参数是经度在前', () async {
      String? seenQuery;
      final repo = _repoWith(
        MockClient((http.Request request) async {
          seenQuery = request.url.toString();
          return http.Response(
            _geoJson(),
            200,
            headers: <String, String>{'content-type': 'application/json'},
          );
        }),
      );

      final cities = await repo.nearbyCities(const GeoPoint(30.294, 120.164));

      expect(cities, hasLength(2));
      expect(cities.first.name, '杭州');
      expect(cities.first.admin1, '浙江省');
      expect(seenQuery, contains('/geo/v2/city/lookup'));
      expect(seenQuery, contains('location=120.1640%2C30.2940'));
    });

    test('未配置数据源 → 空列表（不抛异常），UI 据此隐藏区块', () async {
      final clock = FixedClock(kNow);
      final repo = WeatherRepository(
        provider: FakeWeatherProvider(
          forecast: ForecastData.fromApiJson(
            validForecastJson(startTime: kNow - 7200),
          ),
        ),
        cache: KeyValueCacheStore(store: MemoryKeyValueStore(), clock: clock),
        clock: clock,
        sleeper: (_) async {},
        budget: RequestBudget(clock: clock),
      );
      expect(await repo.nearbyCities(const GeoPoint(30.294, 120.164)), isEmpty);
    });
  });

  group('状态', () {
    test('「仅浏览」不展示附近城市，也不申请定位', () async {
      final store = MemoryKeyValueStore();
      final clock = FixedClock(kNow);
      final container = ProviderContainer(
        overrides: [
          keyValueStoreProvider.overrideWithValue(store),
          clockProvider.overrideWithValue(clock),
          consentProvider.overrideWith(
            () => DecidedConsentNotifier(ConsentStatus.browseOnly),
          ),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(nearbyProvider.notifier);
      await notifier.load();

      final state = container.read(nearbyProvider);
      expect(state.isHidden, isTrue);
      expect(state.reason, 'consent_browse_only');
    });
  });

  group('UI', () {
    testWidgets('附近城市胶囊：已添加置灰不可点，未添加可点', (tester) async {
      GeoCandidate? tapped;
      final nearby = NearbyState(
        cities: <GeoCandidateView>[
          GeoCandidateView(candidate: _candidate(1, '杭州'), alreadyAdded: true),
          GeoCandidateView(candidate: _candidate(2, '绍兴'), alreadyAdded: false),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NearbyCitiesSection(
              nearby: nearby,
              onSelect: (GeoCandidate c) async => tapped = c,
            ),
          ),
        ),
      );

      expect(find.text(UiStrings.nearbyTitle), findsOneWidget);
      expect(find.textContaining('杭州'), findsOneWidget);
      expect(find.textContaining(UiStrings.nearbyAlreadyAdded), findsOneWidget);

      final chips = tester.widgetList<ActionChip>(find.byType(ActionChip)).toList();
      expect(chips, hasLength(2));
      expect(chips.first.onPressed, isNull, reason: '已添加的城市不能再点');
      expect(chips.last.onPressed, isNotNull);

      await tester.tap(find.byType(ActionChip).last);
      await tester.pump();
      expect(tapped?.name, '绍兴');
    });

    testWidgets('没有附近城市时不渲染任何东西', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NearbyCitiesSection(
              nearby: const NearbyState(),
              onSelect: (GeoCandidate c) async {},
            ),
          ),
        ),
      );
      expect(find.text(UiStrings.nearbyTitle), findsNothing);
    });
  });
}
