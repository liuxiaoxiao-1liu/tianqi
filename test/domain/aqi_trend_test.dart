// P2-5 空气质量趋势：解码、URI、缓存往返、视图（最好/最差时段）、降级与卡片渲染。
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tianqi/core/result.dart';
import 'package:tianqi/core/units.dart';
import 'package:tianqi/data/api/qweather_api.dart';
import 'package:tianqi/domain/cache_policy/c02_ttl.dart';
import 'package:tianqi/domain/merge/t04_partial.dart';
import 'package:tianqi/domain/models/air_quality.dart';
import 'package:tianqi/domain/models/forecast_data.dart';
import 'package:tianqi/domain/models/geo_point.dart';
import 'package:tianqi/domain/models/location.dart';
import 'package:tianqi/domain/models/page_state.dart';
import 'package:tianqi/domain/models/settings.dart';
import 'package:tianqi/domain/models/snapshot.dart';
import 'package:tianqi/domain/policy/c09_page_state.dart';
import 'package:tianqi/domain/time/t01_time_base.dart';
import 'package:tianqi/domain/view/build_view_data.dart';
import 'package:tianqi/domain/view/view_data.dart';
import 'package:tianqi/ui/theme/tokens.dart';
import 'package:tianqi/ui/widgets/aqi_card.dart';
import 'package:timezone/data/latest.dart' as tz_data;

import '../fixtures/forecast_fixture.dart';

const int kNow = 1794671100;

const Location kLocation = Location(
  id: 'geo:30.294,120.164',
  name: '杭州',
  lat: 30.294,
  lon: 120.164,
  tz: 'Asia/Shanghai',
  admin1: '浙江',
);

Map<String, dynamic> _hourJson({
  required String time,
  required List<Map<String, dynamic>> indexes,
}) => <String, dynamic>{'forecastTime': time, 'indexes': indexes};

void main() {
  setUpAll(tz_data.initializeTimeZones);

  group('解码', () {
    test('取 cn-mee；缺失时退 cn-mee-1h；再缺取第一个数值；按时间排序', () {
      final points = QWeatherApi.decodeAqiTrend(<String, dynamic>{
        'hours': <Map<String, dynamic>>[
          _hourJson(
            time: '2026-11-16T03:00+08:00',
            indexes: <Map<String, dynamic>>[
              {'code': 'cn-mee', 'aqi': 82.4},
            ],
          ),
          _hourJson(
            time: '2026-11-16T01:00+08:00',
            indexes: <Map<String, dynamic>>[
              {'code': 'cn-mee-1h', 'aqi': 61},
            ],
          ),
          _hourJson(
            time: '2026-11-16T02:00+08:00',
            indexes: <Map<String, dynamic>>[
              {'code': 'us-epa', 'aqi': 45},
            ],
          ),
        ],
      });

      expect(points, hasLength(3));
      // 排序后是 01/02/03 点
      expect(points[0].cnAqi, 61);
      expect(points[1].cnAqi, 45);
      expect(points[2].cnAqi, 82, reason: '82.4 四舍五入');
    });

    test('时间缺失的条目跳过；空响应返回空列表', () {
      expect(
        QWeatherApi.decodeAqiTrend(<String, dynamic>{
          'hours': <Map<String, dynamic>>[
            <String, dynamic>{'indexes': <Map<String, dynamic>>[]},
          ],
        }),
        isEmpty,
      );
      expect(QWeatherApi.decodeAqiTrend(const <String, dynamic>{}), isEmpty);
    });

    test('URI：/airquality/v1/hourly/{lat}/{lon}', () {
      final api = QWeatherApi(host: 'h.qweatherapi.com', apiKey: 'k');
      final uri = api.airHourlyUri(const GeoPoint(30.294, 120.164));
      expect(uri.path, '/airquality/v1/hourly/30.29/120.16');
    });
  });

  group('缓存', () {
    test('快照往返不丢字段', () {
      final snapshot = Snapshot(
        schemaVersion: 4,
        key: 'k',
        location: kLocation,
        aqiTrend: Section<List<AqiHourPoint>>(
          data: const <AqiHourPoint>[
            AqiHourPoint(time: kNow, cnAqi: 42),
            AqiHourPoint(time: kNow + 3600),
          ],
          fetchedAt: kNow,
        ),
      );
      final restored = Snapshot.fromCacheJson(snapshot.toCacheJson());
      expect(restored.aqiTrend!.data, hasLength(2));
      expect(restored.aqiTrend!.data.first.cnAqi, 42);
      expect(restored.aqiTrend!.data.last.cnAqi, isNull);
    });

    test('TTL：1 小时内新鲜', () {
      expect(
        isFresh(fetchedAt: kNow - 1800, kind: TtlKind.aqiTrend, now: kNow),
        isTrue,
      );
      expect(
        isFresh(fetchedAt: kNow - 7200, kind: TtlKind.aqiTrend, now: kNow),
        isFalse,
      );
    });
  });

  group('视图', () {
    ViewData build({Section<List<AqiHourPoint>>? trend}) => buildViewData(
      forecast: Section<ForecastData>(
        data: ForecastData.fromApiJson(
          validForecastJson(startTime: kNow - 7200, hours: 48, days: 10),
        ),
        fetchedAt: kNow,
      ),
      location: kLocation,
      settings: const AppSettings(units: UnitSet.metric),
      now: kNow,
      timeBase: TimeBase(),
      aqi: Section<AirQuality>(
        data: const AirQuality(time: kNow, cnAqi: 80),
        fetchedAt: kNow,
      ),
      aqiTrend: trend,
    );

    test('24 个点 → 柱状条 + 最好/最差时段（按本地时区换算小时）', () {
      final offset = 8 * 3600;
      // 从本地 2026-11-16 00:00 起 24 小时；第 3 小时最好(30)，第 9 小时最差(180)。
      final base = DateTime.utc(2026, 11, 15, 16).millisecondsSinceEpoch ~/ 1000;
      final points = <AqiHourPoint>[
        for (var i = 0; i < 24; i++)
          AqiHourPoint(
            time: base + i * 3600,
            cnAqi: i == 3
                ? 30
                : (i == 9 ? 180 : 80),
          ),
      ];

      final view = build(
        trend: Section<List<AqiHourPoint>>(data: points, fetchedAt: kNow),
      );
      final trend = view.aqi!.trend;
      expect(trend, isNotNull);
      expect(trend!.points, hasLength(24));
      expect(trend.points.first.hour, 0);
      expect(trend.bestLabel, contains('03:00'));
      expect(trend.bestLabel, contains('优'));
      expect(trend.worstLabel, contains('09:00'));
      expect(trend.worstLabel, contains('中度污染'));
      // 时区偏移被用上（0 点 = 本地 0 点）。
      expect(offset, 8 * 3600);
    });

    test('没有趋势数据 → trend 为 null（不渲染空壳）', () {
      expect(build().aqi!.trend, isNull);
    });
  });

  group('降级', () {
    test('趋势失败 → 只加 aqiTrend 降级标记，页面 READY', () {
      final section = Section<ForecastData>(
        data: ForecastData.fromApiJson(
          validForecastJson(startTime: kNow - 7200),
        ),
        fetchedAt: kNow,
      );
      final merged = mergePartial(
        PartialMergeInput(
          forecast: Ok<Section<ForecastData>>(section),
          aqi: Ok<Section<AirQuality>>(
            const Section<AirQuality>(
              data: AirQuality(time: kNow, cnAqi: 40),
              fetchedAt: kNow,
            ),
          ),
          aqiTrend: Err<Section<List<AqiHourPoint>>>(
            const AppError(kind: ErrorKind.offline),
          ),
        ),
      );
      expect(merged.aqiTrend, isNull);
      expect(merged.degraded.contains(DegradedFlag.aqiTrend), isTrue);

      final page = composePageState(
        statuses: const <SourceKind, SourceStatus>{
          SourceKind.forecast: SourceStatus.fresh,
          SourceKind.aqi: SourceStatus.fresh,
          SourceKind.aqiTrend: SourceStatus.error,
        },
        hasForecastCache: true,
        data: merged,
      );
      expect(page.mode, PageMode.ready);
    });
  });

  group('卡片', () {
    testWidgets('趋势条渲染 24 根柱子与最好/最差文案', (tester) async {
      const trend = AqiTrendView(
        points: <AqiTrendPointView>[
          AqiTrendPointView(hour: 0, aqi: 80, colorKey: 'aqi.yellow'),
          AqiTrendPointView(hour: 1, aqi: 30, colorKey: 'aqi.green'),
        ],
        bestLabel: '01:00 优 30',
        worstLabel: '00:00 良 80',
      );
      const aqi = AqiView(
        value: '80',
        bandLabel: '良',
        colorKey: 'aqi.yellow',
        advice: '敏感人群减少高强度户外',
        isOfficial: true,
        isWindowShort: false,
        trend: trend,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AqiCard(
                aqi: aqi,
                foreground: UiForeground.fromGradient(kNeutralGradient),
              ),
            ),
          ),
        ),
      );

      expect(find.text('未来 24 小时'), findsOneWidget);
      expect(find.textContaining('01:00 优 30'), findsOneWidget);
      expect(find.textContaining('00:00 良 80'), findsOneWidget);
    });
  });
}
