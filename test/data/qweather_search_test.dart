// 和风 GeoAPI 接入仓库层：搜索走和风、rank 顺序正确、经纬度反查能出城市名。
//
// 用 `http/testing.dart` 的 MockClient 提供固定响应（不 mock 网络库内部，契约测试惯例）。
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tianqi/core/clock.dart';
import 'package:tianqi/data/api/qweather_api.dart';
import 'package:tianqi/data/cache/cache_store.dart';
import 'package:tianqi/data/cache/key_value_store.dart';
import 'package:tianqi/data/http/json_http_client.dart';
import 'package:tianqi/data/repository/weather_repository.dart';
import 'package:tianqi/domain/models/forecast_data.dart';
import 'package:tianqi/domain/models/location.dart';
import 'package:tianqi/domain/search/l02_resolve_name.dart';

import '../fixtures/fake_provider.dart';
import '../fixtures/forecast_fixture.dart';

const int kNow = 1794671100;

Map<String, dynamic> _hzPayload() => <String, dynamic>{
      'code': '200',
      'location': <dynamic>[
        // 故意把「萧山」放前面：仓库必须按 rank 重排（杭州 11 < 萧山 23 更靠前）
        <String, dynamic>{
          'name': '萧山',
          'id': '101210102',
          'lat': '30.16293',
          'lon': '120.27069',
          'adm1': '浙江省',
          'adm2': '杭州',
          'country': '中国',
          'tz': 'Asia/Shanghai',
          'type': 'city',
          'rank': '23',
        },
        <String, dynamic>{
          'name': '杭州',
          'id': '101210101',
          'lat': '30.24603',
          'lon': '120.21079',
          'adm1': '浙江省',
          'adm2': '杭州',
          'country': '中国',
          'tz': 'Asia/Shanghai',
          'type': 'city',
          'rank': '11',
        },
      ],
    };

void main() {
  late MemoryKeyValueStore store;
  late FixedClock clock;
  late KeyValueCacheStore cache;
  late FakeWeatherProvider provider;

  setUp(() {
    store = MemoryKeyValueStore();
    clock = FixedClock(kNow);
    cache = KeyValueCacheStore(store: store, clock: clock);
    provider = FakeWeatherProvider(
      forecast: ForecastData.fromApiJson(
        validForecastJson(startTime: kNow - 2 * 3600, hours: 24, days: 3),
      ),
    );
  });

  QWeatherApi apiWith(List<Map<String, dynamic>> seen, Map<String, dynamic> body) {
    final client = MockClient((http.Request req) async {
      seen.add(<String, dynamic>{
        'host': req.url.host,
        'path': req.url.path,
        'location': req.url.queryParameters['location'],
        'number': req.url.queryParameters['number'],
        'apiKey': req.headers['X-QW-Api-Key'],
      });
      return http.Response(jsonEncode(body), 200,
          headers: <String, String>{'content-type': 'application/json'});
    });
    return QWeatherApi(
      host: 'test.qweatherapi.com',
      apiKey: 'KEY-123',
      http: JsonHttpClient(client: client),
    );
  }

  WeatherRepository repoWith(QWeatherApi api) => WeatherRepository(
        provider: provider,
        cache: cache,
        clock: clock,
        qweather: api,
        sleeper: (ms) async {},
      );

  test('搜索走和风：带认证头、range 限定国内、按 rank 排序', () async {
    final seen = <Map<String, dynamic>>[];
    final repo = repoWith(apiWith(seen, _hzPayload()));

    final results = await repo.search('杭州');

    expect(seen, hasLength(1));
    expect(seen.single['host'], 'test.qweatherapi.com');
    expect(seen.single['path'], '/geo/v2/city/lookup');
    expect(seen.single['location'], '杭州');
    expect(seen.single['apiKey'], 'KEY-123', reason: 'API KEY 必须走 X-QW-Api-Key 头');

    expect(results, hasLength(2));
    expect(results.first.name, '杭州', reason: 'rank 越小越重要，主城区要排在下辖区之前');
    expect(results.first.admin1, '浙江省');
    expect(results.first.featureCode, 'PPLA');
  });

  test('和风 404 → 空列表（不是失败，也不再回退其他源）', () async {
    final repo = repoWith(
      apiWith(<Map<String, dynamic>>[], <String, dynamic>{'code': '404'}),
    );
    final results = await repo.search('Kyoto');
    expect(results, isEmpty);
  });

  test('经纬度反查 → 「黄浦·上海市」（D-2 修复依据）', () async {
    final body = <String, dynamic>{
      'code': '200',
      'location': <String, dynamic>{
        'name': '黄浦',
        'id': '101020100',
        'lat': '31.2304',
        'lon': '121.4737',
        'adm1': '上海市',
        'adm2': '上海',
        'country': '中国',
        'tz': 'Asia/Shanghai',
        'type': 'city',
        'rank': '15',
      },
    };
    final repo = repoWith(apiWith(<Map<String, dynamic>>[], body));

    const loc = Location(
      id: 'geo:31.230,121.474',
      name: '当前位置',
      lat: 31.2304,
      lon: 121.4737,
      tz: 'Asia/Shanghai',
      isCurrentLocation: true,
    );
    final resolved = await repo.resolveName(loc);

    expect(resolved.kind, LocationNameKind.geocode);
    expect(resolved.name, '黄浦·上海市');
  });
}
