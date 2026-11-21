// 和风 v1 天气接口：URI 形状、字段/单位映射（S-06/S-09）、模型级 T-03 校验。
//
// 响应样例取自和风官方文档（2026-11 核实的 v1 结构），用 MockClient 注入。
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tianqi/core/result.dart';
import 'package:tianqi/data/api/qweather_api.dart';
import 'package:tianqi/data/http/json_http_client.dart';
import 'package:tianqi/data/provider/qweather_provider.dart';
import 'package:tianqi/domain/models/geo_point.dart';
import 'package:tianqi/domain/provider/capability.dart';
import 'package:tianqi/domain/provider/weather_provider.dart';

const int kNow = 1794671100; // 2026-11-15 07:45 UTC 左右
const GeoPoint kPoint = GeoPoint(30.25, 120.21);

String _isoUtc(int epoch) =>
    DateTime.fromMillisecondsSinceEpoch(epoch * 1000, isUtc: true)
        .toIso8601String();

Map<String, dynamic> _current({double temp = 31.71}) => <String, dynamic>{
      'condition': <String, dynamic>{'text': '少云', 'code': '102'},
      'temperature': <String, dynamic>{'value': temp, 'unit': '°C'},
      'feelsLike': <String, dynamic>{'value': 33.64, 'unit': '°C'},
      'humidity': 0.69,
      'wind': <String, dynamic>{
        'direction': <String, dynamic>{'degree': 226, 'compass': 'sw'},
        'speed': <String, dynamic>{'value': 4.74, 'unit': 'm/s'},
        'scale': 3,
      },
      'windGust': <String, dynamic>{'value': 7.07, 'unit': 'm/s'},
      'precipitation': <String, dynamic>{
        'amount': <String, dynamic>{'value': 0, 'unit': 'mm'},
        'type': 'none',
      },
      'pressure': <String, dynamic>{'value': 1001.5, 'unit': 'hPa'},
      'cloudCover': 0.05,
    };

Map<String, dynamic> _hourly({int hours = 24}) => <String, dynamic>{
      'hours': List<Map<String, dynamic>>.generate(hours, (i) {
        return <String, dynamic>{
          'forecastTime': _isoUtc(kNow + i * 3600),
          'condition': <String, dynamic>{'text': '多云', 'code': '101'},
          'temperature': <String, dynamic>{'value': 20.5 + i * 0.1, 'unit': '°C'},
          'humidity': 0.76,
          'wind': <String, dynamic>{
            'direction': <String, dynamic>{'degree': 215, 'compass': 'sw'},
            'speed': <String, dynamic>{'value': 3.42, 'unit': 'm/s'},
            'scale': 3,
          },
          'windGust': <String, dynamic>{'value': 8.16, 'unit': 'm/s'},
          'precipitation': <String, dynamic>{
            'amount': <String, dynamic>{'value': 0.09, 'unit': 'mm'},
            'probability': 0.31,
            'type': 'rain',
          },
          'pressure': <String, dynamic>{'value': 1001.5, 'unit': 'hPa'},
          'cloudCover': 0.92,
        };
      }),
    };

Map<String, dynamic> _daily({int days = 7}) => <String, dynamic>{
      'days': List<Map<String, dynamic>>.generate(days, (i) {
        final start = kNow - 8 * 3600 + i * 86400;
        return <String, dynamic>{
          'forecastStartTime': _isoUtc(start),
          'forecastEndTime': _isoUtc(start + 86400),
          'astro': <String, dynamic>{
            'sunrise': _isoUtc(start + 6 * 3600),
            'sunset': _isoUtc(start + 18 * 3600),
          },
          'temperatureMax': <String, dynamic>{'value': 29.94, 'unit': '°C'},
          'temperatureMin': <String, dynamic>{'value': 20.93, 'unit': '°C'},
          'uvIndexMax': 6,
          'daytime': <String, dynamic>{
            'condition': <String, dynamic>{'text': '小雨', 'code': '305'},
            'precipitation': <String, dynamic>{
              'amount': <String, dynamic>{'value': 0.75, 'unit': 'mm'},
              'probability': 0.64,
              'type': 'rain',
            },
            'windGustMax': <String, dynamic>{'value': 6.64, 'unit': 'm/s'},
          },
          'nighttime': <String, dynamic>{
            'condition': <String, dynamic>{'text': '晴间多云', 'code': '103'},
            'precipitation': <String, dynamic>{
              'amount': <String, dynamic>{'value': 0, 'unit': 'mm'},
              'probability': 0.2,
              'type': 'none',
            },
            'windGustMax': <String, dynamic>{'value': 7.16, 'unit': 'm/s'},
          },
        };
      }),
    };

Map<String, dynamic> _air() => <String, dynamic>{
      'indexes': <dynamic>[
        <String, dynamic>{'code': 'us-epa', 'aqi': 46},
        <String, dynamic>{'code': 'cn-mee', 'aqi': 42},
      ],
      'pollutants': <dynamic>[
        <String, dynamic>{
          'code': 'pm2p5',
          'concentration': <String, dynamic>{'value': 11.0, 'unit': 'μg/m3'},
        },
        <String, dynamic>{
          'code': 'pm10',
          'concentration': <String, dynamic>{'value': 12.0, 'unit': 'μg/m3'},
        },
        <String, dynamic>{
          'code': 'no2',
          'concentration': <String, dynamic>{'value': 6.77, 'unit': 'ppb'},
        },
        <String, dynamic>{
          'code': 'o3',
          'concentration': <String, dynamic>{'value': 0.02, 'unit': 'ppm'},
        },
        <String, dynamic>{
          'code': 'co',
          'concentration': <String, dynamic>{'value': 0.25, 'unit': 'ppm'},
        },
      ],
    };

Map<String, dynamic> _alerts() => <String, dynamic>{
      'metadata': <String, dynamic>{'zeroResult': false},
      'alerts': <dynamic>[
        <String, dynamic>{
          'id': '202510241119105837988676',
          'senderName': '临桂区气象台',
          'issuedTime': '2025-10-24T11:19+08:00',
          'eventType': <String, dynamic>{'name': '大风', 'code': '1006'},
          'severity': 'minor',
          'color': <String, dynamic>{'code': 'blue'},
          'onsetTime': '2025-10-24T11:19+08:00',
          'effectiveTime': '2025-10-24T11:19+08:00',
          'expireTime': '2025-10-25T11:19+08:00',
          'headline': '临桂区气象台更新大风蓝色预警信号',
          'description': '预计未来24小时内临桂将出现6级以上大风。',
        },
      ],
    };

Map<String, dynamic> _minutely() => <String, dynamic>{
      'code': '200',
      'minutely': <dynamic>[
        for (var i = 0; i < 6; i++)
          <String, dynamic>{
            'fxTime': _isoUtc(kNow + i * 300),
            'precip': const <String>['0.15', '0.23', '0.21', '0.0', '0.0', '0.0'][i],
            'type': 'rain',
          },
      ],
    };

QWeatherApi _apiReturning(Map<String, Map<String, dynamic>> byPath) {
  final client = MockClient((http.Request req) async {
    final path = req.url.path;
    final body = byPath[path];
    if (body == null) {
      return http.Response('{"error":"unexpected path $path"}', 404);
    }
    return http.Response(jsonEncode(body), 200,
        headers: <String, String>{'content-type': 'application/json'});
  });
  return QWeatherApi(
    host: 'test.qweatherapi.com',
    apiKey: 'KEY-123',
    http: JsonHttpClient(client: client),
  );
}

void main() {
  group('v1 URI 形状', () {
    final api = QWeatherApi(host: 'test.qweatherapi.com', apiKey: 'KEY-123');

    test('current/hourly/daily/空气/预警 都是纬度在前', () {
      expect(api.currentUri(kPoint).path, '/weather/v1/current/30.25/120.21');
      expect(api.hourlyUri(kPoint).path, '/weather/v1/hourly/30.25/120.21');
      expect(api.dailyUri(kPoint).path, '/weather/v1/daily/30.25/120.21');
      expect(api.airUri(kPoint).path, '/airquality/v1/current/30.25/120.21');
      expect(api.alertUri(kPoint).path, '/weatheralert/v1/current/30.25/120.21');
    });

    test('小时/天数参数', () {
      expect(api.hourlyUri(kPoint).queryParameters['hours'], '24');
      expect(api.dailyUri(kPoint).queryParameters['days'], '7');
    });

    test('分钟级只有 v7，且 location 是 经度,纬度', () {
      final uri = api.minutelyUri(kPoint);
      expect(uri.path, '/v7/minutely/5m');
      expect(uri.queryParameters['location'], '120.21,30.25');
    });
  });

  group('S-06 字段与单位映射', () {
    test('实况：m/s→km/h、0–1 比例→百分比、icon→WMO', () {
      final c = QWeatherApi.decodeCurrent(_current(), now: kNow);
      expect(c.tempC, closeTo(31.71, 1e-9));
      expect(c.apparentC, closeTo(33.64, 1e-9));
      expect(c.rhPct, 69, reason: 'humidity 0.69 → 69%');
      expect(c.cloudPct, 5, reason: 'cloudCover 0.05 → 5%');
      expect(c.windKmh, closeTo(4.74 * 3.6, 1e-9));
      expect(c.gustKmh, closeTo(7.07 * 3.6, 1e-9));
      expect(c.pressureHpa, closeTo(1001.5, 1e-9));
      expect(c.code, 1, reason: 'icon 102（少云）→ WMO 1');
      expect(c.time, kNow);
    });

    test('逐小时：pop 0.31 → 31%，时间按 ISO 解析', () {
      final hours = QWeatherApi.decodeHourly(_hourly(hours: 3));
      expect(hours, hasLength(3));
      expect(hours.first.time, kNow);
      expect(hours.first.probPct, 31);
      expect(hours.first.cloudPct, 92);
      expect(hours.first.rhPct, 76);
      expect(hours.first.windKmh, closeTo(3.42 * 3.6, 1e-9));
      expect(hours.first.code, 2, reason: 'icon 101（多云）→ WMO 2');
    });

    test('逐日：白天条件、昼夜概率取大、日照时长', () {
      final days = QWeatherApi.decodeDaily(_daily(days: 2));
      expect(days, hasLength(2));
      final d = days.first;
      expect(d.time, kNow - 8 * 3600);
      expect(d.tMaxC, closeTo(29.94, 1e-9));
      expect(d.tMinC, closeTo(20.93, 1e-9));
      expect(d.uvMax, 6);
      expect(d.probMaxPct, 64, reason: 'max(白天 64%, 夜间 20%)');
      expect(d.code, 61, reason: 'icon 305（小雨）→ WMO 61');
      expect(d.sunrise, kNow - 8 * 3600 + 6 * 3600);
      expect(d.sunset, kNow - 8 * 3600 + 18 * 3600);
      expect(d.daylightSec, 12 * 3600);
      expect(d.windMaxKmh, closeTo(7.16 * 3.6, 1e-9));
    });

    test('空气：官方 cn-mee、ppb/ppm → μg/m³', () {
      final aq = QWeatherApi.decodeAir(_air(), now: kNow)!;
      expect(aq.cnAqi, 42);
      expect(aq.usAqi, 46);
      expect(aq.pm25, closeTo(11, 1e-9));
      expect(aq.pm10, closeTo(12, 1e-9));
      expect(aq.no2, closeTo(6.77 / 1000 * 1.88 * 1000, 1e-9));
      expect(aq.o3, closeTo(0.02 * 1.96 * 1000, 1e-9));
      expect(aq.co, closeTo(0.25 * 1.145 * 1000, 1e-9));
    });

    test('空气：真实单位 μg/m³ 与 mg/m³（上标 ³）→ 正确换算', () {
      final aq = QWeatherApi.decodeAir(<String, dynamic>{
        'indexes': <dynamic>[
          <String, dynamic>{'code': 'cn-mee', 'aqi': 40},
        ],
        'pollutants': <dynamic>[
          <String, dynamic>{
            'code': 'pm2p5',
            'concentration': <String, dynamic>{'value': 28.0, 'unit': 'μg/m³'},
          },
          <String, dynamic>{
            'code': 'pm10',
            'concentration': <String, dynamic>{'value': 37.0, 'unit': 'μg/m³'},
          },
          <String, dynamic>{
            'code': 'no2',
            'concentration': <String, dynamic>{'value': 23.0, 'unit': 'μg/m³'},
          },
          <String, dynamic>{
            'code': 'co',
            'concentration': <String, dynamic>{'value': 0.6, 'unit': 'mg/m³'},
          },
        ],
      }, now: kNow)!;
      expect(aq.cnAqi, 40);
      expect(aq.pm25, closeTo(28, 1e-9));
      expect(aq.pm10, closeTo(37, 1e-9));
      expect(aq.no2, closeTo(23, 1e-9));
      expect(aq.co, closeTo(600, 1e-9), reason: '0.6 mg/m³ = 600 μg/m³');
    });

    test('空气：无 index 无污染物 → null（整卡隐藏）', () {
      expect(QWeatherApi.decodeAir(<String, dynamic>{}, now: kNow), isNull);
    });

    test('预警：保留发布机构、颜色码定级、ISO→epoch', () {
      final alerts = QWeatherApi.decodeAlerts(_alerts());
      expect(alerts, hasLength(1));
      final a = alerts.single;
      expect(a.title, contains('大风蓝色预警'));
      expect(a.source, '临桂区气象台');
      expect(a.eventCode, '1006');
      expect(a.severity.name, 'blue');
      expect(a.startAt, DateTime.parse('2025-10-24T11:19+08:00').millisecondsSinceEpoch ~/ 1000);
    });

    test('预警：zeroResult → 空列表', () {
      expect(
        QWeatherApi.decodeAlerts(<String, dynamic>{
          'metadata': <String, dynamic>{'zeroResult': true},
        }),
        isEmpty,
      );
    });

    test('分钟级：5 分钟粒度聚合成 15 分钟（W-14 步长）', () {
      final points = QWeatherApi.decodeMinutely(_minutely());
      expect(points, hasLength(2));
      expect(points.first.time, kNow);
      expect(points.first.precipMm, closeTo(0.15 + 0.23 + 0.21, 1e-9));
      expect(points[1].time, kNow + 3 * 300);
      expect(points[1].precipMm, 0);
      expect(points.every((p) => p.probPct == 0), isTrue);
    });
  });

  group('HTTP 错误与脏数据', () {
    test('429 → rateLimited（C-08 走退避）', () async {
      final client = MockClient((http.Request req) async =>
          http.Response('{"error":"too many"}', 429));
      final api = QWeatherApi(
        host: 'test.qweatherapi.com',
        apiKey: 'KEY-123',
        http: JsonHttpClient(client: client),
      );
      final result = await api.fetchForecast(
        kPoint,
        tz: 'Asia/Shanghai',
        now: kNow,
        utcOffsetSeconds: 8 * 3600,
      );
      expect(result.isErr, isTrue);
      expect(result.errorOrNull!.kind, ErrorKind.rateLimited);
    });

    test('缺 hours 数组 → T-03 拒绝（不写缓存）', () async {
      final client = MockClient((http.Request req) async {
        final path = req.url.path;
        final body = switch (path) {
          '/weather/v1/current/30.25/120.21' => _current(),
          '/weather/v1/hourly/30.25/120.21' => <String, dynamic>{},
          '/weather/v1/daily/30.25/120.21' => _daily(),
          _ => <String, dynamic>{'error': 'unexpected'},
        };
        return http.Response(jsonEncode(body), 200,
            headers: <String, String>{'content-type': 'application/json'});
      });
      final api = QWeatherApi(
        host: 'test.qweatherapi.com',
        apiKey: 'KEY-123',
        http: JsonHttpClient(client: client),
      );
      final result = await api.fetchForecast(
        kPoint,
        tz: 'Asia/Shanghai',
        now: kNow,
        utcOffsetSeconds: 8 * 3600,
      );
      expect(result.isErr, isTrue);
      expect(result.errorOrNull!.message, contains('hourly_too_short'));
    });
  });

  group('未配置凭证（fail-fast，不伪装网络错误）', () {
    test('api 为 null → ProviderFailure(configMissing)', () async {
      final provider = QWeatherProvider(api: null);
      await expectLater(
        () => provider.fetchForecast(kPoint, tz: 'Asia/Shanghai'),
        throwsA(
          isA<ProviderFailure>().having(
            (ProviderFailure f) => f.error.kind,
            'kind',
            ErrorKind.configMissing,
          ),
        ),
      );
      await expectLater(
        () => provider.fetchAqi(kPoint),
        throwsA(isA<ProviderFailure>()),
      );
      await expectLater(
        () => provider.fetchAlerts(kPoint),
        throwsA(isA<ProviderFailure>()),
      );
    });

    test('能力位齐全（S-02 verified 与声明一致）', () {
      final provider = QWeatherProvider(api: null);
      expect(provider.capabilities.has(Capability.alert), isTrue);
      expect(provider.capabilities.has(Capability.aqiCn), isTrue);
      expect(provider.capabilities.has(Capability.minutely), isTrue);
      expect(provider.descriptor.verified.has(Capability.aqiCn), isTrue);
    });
  });

  group('抓取 + 模型级 T-03', () {
    Map<String, Map<String, dynamic>> payloads({double temp = 31.71}) =>
        <String, Map<String, dynamic>>{
          '/weather/v1/current/30.25/120.21': _current(temp: temp),
          '/weather/v1/hourly/30.25/120.21': _hourly(),
          '/weather/v1/daily/30.25/120.21': _daily(),
          '/airquality/v1/current/30.25/120.21': _air(),
          '/weatheralert/v1/current/30.25/120.21': _alerts(),
          '/v7/minutely/5m': _minutely(),
        };

    test('fetchForecast 组合三次请求并校验通过', () async {
      final api = _apiReturning(payloads());
      final result = await api.fetchForecast(
        kPoint,
        tz: 'Asia/Shanghai',
        now: kNow,
        utcOffsetSeconds: 8 * 3600,
      );
      expect(result.isErr, isFalse, reason: '${result.errorOrNull}');
      final data = result.valueOrNull!;
      expect(data.timezone, 'Asia/Shanghai');
      expect(data.utcOffsetSeconds, 8 * 3600);
      expect(data.hourly, hasLength(24));
      expect(data.daily, hasLength(7));
      expect(data.current.code, 1);
    });

    test('温度越界 → T-03 拒绝（不写缓存）', () async {
      final api = _apiReturning(payloads(temp: 999));
      final result = await api.fetchForecast(
        kPoint,
        tz: 'Asia/Shanghai',
        now: kNow,
        utcOffsetSeconds: 8 * 3600,
      );
      expect(result.isErr, isTrue);
      expect(result.errorOrNull!.message, contains('T03'));
    });

    test('fetchAqi 返回官方中国国标', () async {
      final api = _apiReturning(payloads());
      final result = await api.fetchAqi(kPoint, now: kNow);
      expect(result.isErr, isFalse, reason: '${result.errorOrNull}');
      expect(result.valueOrNull!.cnAqi, 42);
    });

    test('fetchAlerts 返回预警列表', () async {
      final api = _apiReturning(payloads());
      final result = await api.fetchAlerts(kPoint);
      expect(result.isErr, isFalse, reason: '${result.errorOrNull}');
      expect(result.valueOrNull, hasLength(1));
    });

    test('fetchMinutely 5m→15m 并校验', () async {
      final api = _apiReturning(payloads());
      final result = await api.fetchMinutely(kPoint, now: kNow);
      expect(result.isErr, isFalse, reason: '${result.errorOrNull}');
      expect(result.valueOrNull, hasLength(2));
    });

    test('分钟级 204 → 空列表而不是错误', () async {
      final api = _apiReturning(<String, Map<String, dynamic>>{
        '/v7/minutely/5m': <String, dynamic>{'code': '204'},
      });
      final result = await api.fetchMinutely(kPoint, now: kNow);
      expect(result.isErr, isFalse);
      expect(result.valueOrNull, isEmpty);
    });
  });
}
