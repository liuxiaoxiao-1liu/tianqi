// 发布待办清单的「验收口径」测试（P0-4 / P1-1 / P1-3 / P1-6 / P1-9）。
//
// 这些用例直接照抄 docs/07 每一项的「验收」列：清单说做到什么程度，
// 这里就用可执行的断言定义「做到」。清单改动时两边一起改。
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:tianqi/app.dart';
import 'package:tianqi/core/clock.dart';
import 'package:tianqi/data/api/qweather_api.dart';
import 'package:tianqi/data/cache/cache_store.dart';
import 'package:tianqi/data/cache/key_value_store.dart';
import 'package:tianqi/data/health/request_budget.dart';
import 'package:tianqi/data/http/json_http_client.dart';
import 'package:tianqi/data/location/position_source.dart';
import 'package:tianqi/data/repository/weather_repository.dart';
import 'package:tianqi/data/settings/settings_store.dart';
import 'package:tianqi/domain/models/air_quality.dart';
import 'package:tianqi/domain/models/forecast_data.dart';
import 'package:tianqi/domain/models/geo_point.dart';
import 'package:tianqi/domain/models/location.dart';
import 'package:tianqi/state/providers.dart';
import 'package:tianqi/ui/strings.dart';
import 'package:tianqi/ui/u05_budget.dart';

import '../fixtures/fake_provider.dart';
import '../fixtures/forecast_fixture.dart';

const int kNow = 1794671100;

Location city(String id, String name, double lat, double lon) => Location(
  id: id,
  name: name,
  lat: lat,
  lon: lon,
  tz: 'Asia/Shanghai',
  admin1: '浙江',
);

void main() {
  setUpAll(tz_data.initializeTimeZones);

  group('P1-1 15 分钟档连续挂 24h 不被本地节流', () {
    test('日上限随刷新间隔推导，96 轮 × 5 分区不触发 local_throttle', () {
      final clock = FixedClock(kNow);
      final budget = RequestBudget(clock: clock)..configureForInterval(15);

      // 24h / 15min = 96 轮；每轮 5 个分区（forecast/aqi/minutely/alerts/aqiTrend）。
      expect(budget.maxPerDay, 96 * 5 + 40);

      for (var cycle = 0; cycle < 96; cycle++) {
        for (final key in <String>[
          'forecast',
          'aqi',
          'minutely',
          'alerts',
          'aqiTrend',
        ]) {
          expect(
            budget.shouldThrottle('$key:geo'),
            isFalse,
            reason: '第 ${cycle + 1} 轮 $key 被本地节流了',
          );
          budget.record('$key:geo');
        }
        clock.advance(15 * 60);
      }
      expect(budget.todayCount, lessThan(budget.maxPerDay));
    });

    test('60 分钟档上限更小（更省），且不会低于经济下界 100', () {
      final hourly = RequestBudget(clock: FixedClock(kNow))
        ..configureForInterval(60);
      final quarter = RequestBudget(clock: FixedClock(kNow))
        ..configureForInterval(15);
      expect(hourly.maxPerDay, greaterThanOrEqualTo(100));
      expect(hourly.maxPerDay, lessThan(quarter.maxPerDay));
    });
  });

  group('P1-3 AQI 口径', () {
    test('24h 国标优先，缺 24h 时回落到 1h（不空着）', () {
      final both = QWeatherApi.decodeAir(<String, dynamic>{
        'indexes': <Map<String, dynamic>>[
          {'code': 'cn-mee', 'aqi': 82},
          {'code': 'cn-mee-1h', 'aqi': 95},
        ],
        'pollutants': const <Map<String, dynamic>>[],
      }, now: kNow);
      expect(both?.cnAqi, 82);

      final only1h = QWeatherApi.decodeAir(<String, dynamic>{
        'indexes': <Map<String, dynamic>>[
          {'code': 'cn-mee-1h', 'aqi': 61},
        ],
        'pollutants': const <Map<String, dynamic>>[],
      }, now: kNow);
      expect(only1h?.cnAqi, 61);
    });

    test('国标 AQI 随缓存快照往返不丢', () {
      const aq = AirQuality(time: kNow, cnAqi: 82);
      final restored = AirQuality.fromApiJson(aq.toApiJson());
      expect(restored.cnAqi, 82);
    });
  });

  group('P0-7 API Key 不外泄（转发层）', () {
    test('走代理时 URL 指向代理、请求头不带 API KEY', () async {
      Map<String, String>? seenHeaders;
      Uri? seenUri;
      final client = MockClient((http.Request request) async {
        seenHeaders = request.headers;
        seenUri = request.url;
        return http.Response(
          '{"metadata":{"zeroResult":true}}',
          200,
          headers: <String, String>{'content-type': 'application/json'},
        );
      });
      final api = QWeatherApi(
        host: 'abcxyz.qweatherapi.com',
        apiKey: 'SUPER-SECRET-KEY',
        proxyBase: 'https://proxy.example.com',
        http: JsonHttpClient(client: client),
      );

      final result = await api.fetchAlerts(const GeoPoint(30.294, 120.164));

      expect(result.valueOrNull, isNotNull);
      expect(seenUri!.host, 'proxy.example.com');
      expect(seenUri!.path, startsWith('/weatheralert/v1/current/'));
      expect(
        seenHeaders!.keys.map((k) => k.toLowerCase()),
        isNot(contains('x-qw-api-key')),
        reason: '走转发层时 Key 只在服务端，APK 内不能出现',
      );
    });

    test('直连模式仍然带 Key（行为未被改坏）', () async {
      Map<String, String>? seenHeaders;
      final client = MockClient((http.Request request) async {
        seenHeaders = request.headers;
        return http.Response(
          '{"metadata":{"zeroResult":true}}',
          200,
          headers: <String, String>{'content-type': 'application/json'},
        );
      });
      final api = QWeatherApi(
        host: 'abcxyz.qweatherapi.com',
        apiKey: 'K',
        http: JsonHttpClient(client: client),
      );

      await api.fetchAlerts(const GeoPoint(30.294, 120.164));
      expect(seenHeaders!['X-QW-Api-Key'], 'K');
    });
  });

  group('P1-9 预报天数固定 7 天', () {
    test('接口参数与列表上限都是 7', () {
      expect(QWeatherApi.forecastDays, 7);
      expect(kMaxForecastDays, 7);
      final api = QWeatherApi(host: 'h.qweatherapi.com', apiKey: 'k');
      expect(
        api.dailyUri(const GeoPoint(30.294, 120.164)).queryParameters['days'],
        '7',
      );
    });

    test('标题跟着数据走，不写死「7 天」', () {
      expect(UiStrings.dailyTitle(7), '未来 7 天');
      expect(UiStrings.dailyTitle(10), '未来 10 天');
    });
  });

  group('P1-6 快速删除不丢数据', () {
    test('连续删除 100 次后数量与顺序稳定，且重复删除幂等', () async {
      final store = MemoryKeyValueStore();
      final clock = FixedClock(kNow);
      final container = ProviderContainer(
        overrides: [
          keyValueStoreProvider.overrideWithValue(store),
          clockProvider.overrideWithValue(clock),
          positionSourceProvider.overrideWithValue(
            FakePositionSource(position: const GeoPoint(30.294, 120.164)),
          ),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(cityListProvider.notifier);
      await notifier.init();

      // 建 6 个可删城市。
      final targets = <Location>[
        city('geo:1', '北京', 39.904, 116.407),
        city('geo:2', '广州', 23.129, 113.264),
        city('geo:3', '成都', 30.572, 104.066),
        city('geo:4', '西安', 34.341, 108.939),
        city('geo:5', '武汉', 30.592, 114.305),
      ];
      for (final c in targets) {
        await notifier.add(c);
      }
      expect(container.read(cityListProvider).records, hasLength(6));

      // 100 次快速删除：前几次重复删同一个 id，其余并发乱序。
      final ids = <String>[...targets.map((c) => c.id), 'geo:2', 'geo:2'];
      final futures = <Future<bool>>[];
      for (var i = 0; i < 100; i++) {
        futures.add(notifier.remove(ids[i % ids.length]));
      }
      final results = await Future.wait(futures);

      expect(results.every((ok) => ok), isTrue, reason: '重复删除必须幂等成功');
      final state = container.read(cityListProvider);
      expect(state.records, hasLength(1), reason: '5 个城市删完只剩当前位置');
      expect(state.records.single.location.isCurrentLocation, isTrue);

      // 持久化与内存一致（不是只改了内存）。
      final persisted = await CityStore(store).read();
      expect(persisted, hasLength(1));
      final log = await CityStore(store).readChangeLog();
      expect(log, isNotEmpty, reason: '变更日志用于事后定位丢数据');
    });
  });

  group('P0-4 首启隐私同意门', () {
    testWidgets('未同意前不构建主屏，也不申请定位、不发请求', (tester) async {
      final store = MemoryKeyValueStore();
      final clock = FixedClock(kNow);
      final source = FakePositionSource(
        position: const GeoPoint(30.294, 120.164),
      );
      final cache = KeyValueCacheStore(store: store, clock: clock);
      final provider = FakeWeatherProvider(forecast: _forecast());
      final repo = WeatherRepository(
        provider: provider,
        cache: cache,
        clock: clock,
        sleeper: (_) async {},
        budget: RequestBudget(clock: clock),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            keyValueStoreProvider.overrideWithValue(store),
            clockProvider.overrideWithValue(clock),
            positionSourceProvider.overrideWithValue(source),
            weatherProviderProvider.overrideWithValue(provider),
            repositoryProvider.overrideWithValue(repo),
          ],
          child: const WeatherApp(),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text(UiStrings.consentTitle), findsWidgets);
      expect(find.text(UiStrings.consentAgree), findsOneWidget);
      expect(provider.forecastCalls, 0, reason: '同意前不能发天气请求');
      expect(source.positionCalls, 0, reason: '同意前不能申请定位');

      // 同意页里点「阅读完整隐私政策」：隐私页也不能触发天气/定位
      // （ScenePageScaffold 默认会 watch 天气状态，这里必须不读）。
      await tester.tap(find.text(UiStrings.consentMore));
      await tester.pumpAndSettle();
      expect(find.text(UiStrings.privacyPolicyTitle), findsWidgets);
      expect(provider.forecastCalls, 0, reason: '隐私页不能先发天气请求');
      expect(source.positionCalls, 0, reason: '隐私页不能先申请定位');
      await tester.pageBack();
      await tester.pumpAndSettle();

      // 选「仅浏览」：可进主屏，但始终不申请定位。
      await tester.tap(find.text(UiStrings.consentBrowseOnly));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text(UiStrings.consentTitle), findsNothing);
      expect(source.positionCalls, 0, reason: '仅浏览 → 连权限都不申请');

      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('「同意并继续」之后才申请定位', (tester) async {
      final store = MemoryKeyValueStore();
      final clock = FixedClock(kNow);
      final source = FakePositionSource(
        position: const GeoPoint(30.294, 120.164),
      );
      final cache = KeyValueCacheStore(store: store, clock: clock);
      final provider = FakeWeatherProvider(forecast: _forecast());
      final repo = WeatherRepository(
        provider: provider,
        cache: cache,
        clock: clock,
        sleeper: (_) async {},
        budget: RequestBudget(clock: clock),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            keyValueStoreProvider.overrideWithValue(store),
            clockProvider.overrideWithValue(clock),
            positionSourceProvider.overrideWithValue(source),
            weatherProviderProvider.overrideWithValue(provider),
            repositoryProvider.overrideWithValue(repo),
          ],
          child: const WeatherApp(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // 1.6.0 起「同意」之后多了一页权限引导：定位申请发生在那一页
      // （`ensurePermission`，不是 `currentPosition`）。因此这里检查
      // 「引导页出现」→「跑完后确实申请了权限」→「进主屏」。
      await tester.tap(find.text(UiStrings.consentAgree));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.text(UiStrings.permissionIntroTitle),
        findsOneWidget,
        reason: '同意后应先进入权限引导页',
      );

      // 推完引导页的逐项申请（每项之间有 350ms 缓冲）。
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 400));
      }

      expect(
        source.permissionCalls,
        greaterThan(0),
        reason: '同意后应申请定位（在权限引导页里）',
      );

      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}

ForecastData _forecast() =>
    ForecastData.fromApiJson(validForecastJson(startTime: kNow - 7200, hours: 48, days: 10));
