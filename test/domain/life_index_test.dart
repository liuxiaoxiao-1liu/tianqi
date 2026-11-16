// P2-4 生活指数：解码 / 缓存往返 / TTL / 降级 / 卡片渲染。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/core/result.dart';
import 'package:tianqi/data/api/qweather_api.dart';
import 'package:tianqi/domain/cache_policy/c02_ttl.dart';
import 'package:tianqi/domain/merge/t04_partial.dart';
import 'package:tianqi/domain/models/air_quality.dart';
import 'package:tianqi/domain/models/forecast_data.dart';
import 'package:tianqi/domain/models/life_index.dart';
import 'package:tianqi/domain/models/geo_point.dart';
import 'package:tianqi/domain/models/location.dart';
import 'package:tianqi/domain/models/page_state.dart';
import 'package:tianqi/domain/models/snapshot.dart';
import 'package:tianqi/domain/policy/c09_page_state.dart';
import 'package:tianqi/domain/view/view_data.dart';
import 'package:tianqi/ui/material.dart';
import 'package:tianqi/ui/theme/tokens.dart';
import 'package:tianqi/ui/widgets/life_index_card.dart';

import '../fixtures/forecast_fixture.dart';

const int kNow = 1794671100;

void main() {
  group('解码', () {
    test('解析 daily[]，过滤读不出意思的条目，并按类型码排序', () {
      final list = QWeatherApi.decodeIndices(<String, dynamic>{
        'code': '200',
        'daily': <Map<String, dynamic>>[
          {'type': '3', 'name': '穿衣', 'level': '2', 'category': '较冷'},
          {'type': '1', 'name': '运动', 'level': '4', 'category': '适宜'},
          // 无 category → 视为无效
          {'type': '2', 'name': '洗车', 'level': '5'},
          // 缺 type/name → 直接丢弃
          {'level': '1', 'category': '适宜'},
        ],
      });

      expect(list, hasLength(2));
      expect(list.first.name, '运动');
      expect(list.first.level, 4);
      expect(list.last.name, '穿衣');
    });

    test('URI 形状：v7 indices，location 是经度在前', () {
      final api = QWeatherApi(host: 'h.qweatherapi.com', apiKey: 'k');
      final uri = api.indicesUri(
        const GeoPoint(30.294, 120.164),
      );
      expect(uri.path, '/v7/indices/1d');
      expect(uri.queryParameters['location'], '120.164,30.294');
      expect(uri.queryParameters['type'], '0');
    });

    test('没有 daily 字段 → 空列表而不是异常', () {
      expect(QWeatherApi.decodeIndices(const <String, dynamic>{}), isEmpty);
    });
  });

  group('缓存', () {
    test('快照往返不丢字段', () {
      final now = kNow;
      final snapshot = Snapshot(
        schemaVersion: 4,
        key: 'k',
        location: const Location(
          id: 'geo:1,1',
          name: '杭州',
          lat: 30.294,
          lon: 120.164,
          tz: 'Asia/Shanghai',
        ),
        indices: Section<List<LifeIndex>>(
          data: const <LifeIndex>[
            LifeIndex(
              type: '1',
              name: '运动',
              level: 4,
              category: '适宜',
              text: '适合户外',
              date: '2026-11-16',
            ),
          ],
          fetchedAt: now,
        ),
      );

      final restored = Snapshot.fromCacheJson(snapshot.toCacheJson());
      final section = restored.indices;
      expect(section, isNotNull);
      expect(section!.fetchedAt, now);
      expect(section.data, hasLength(1));
      expect(section.data.single.category, '适宜');
      expect(section.data.single.text, '适合户外');
      expect(section.data.single.date, '2026-11-16');
    });

    test('旧缓存没有 indices 字段 → 解析为 null（向后兼容，不升级 schema）', () {
      final json = <String, dynamic>{
        'schemaVersion': 4,
        'key': 'k',
        'location': const Location(
          id: 'geo:1,1',
          name: '杭州',
          lat: 30.294,
          lon: 120.164,
          tz: 'Asia/Shanghai',
        ).toJson(),
      };
      expect(Snapshot.fromCacheJson(json).indices, isNull);
    });

    test('TTL：6 小时内新鲜，过期判 stale', () {
      expect(
        isFresh(fetchedAt: kNow - 3600, kind: TtlKind.indices, now: kNow),
        isTrue,
      );
      expect(
        isFresh(fetchedAt: kNow - 7 * 3600, kind: TtlKind.indices, now: kNow),
        isFalse,
      );
    });
  });

  group('降级（不影响主屏）', () {
    test('指数失败 → 只加 DegradedFlag.indices，页面仍 READY', () {
      final section = Section<ForecastData>(
        data: ForecastData.fromApiJson(validForecastJson(startTime: kNow - 7200)),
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
          indices: Err<Section<List<LifeIndex>>>(
            const AppError(kind: ErrorKind.offline),
          ),
        ),
      );

      expect(merged.indices, isNull);
      expect(merged.degraded.contains(DegradedFlag.indices), isTrue);

      final page = composePageState(
        statuses: const <SourceKind, SourceStatus>{
          SourceKind.forecast: SourceStatus.fresh,
          SourceKind.aqi: SourceStatus.fresh,
          SourceKind.indices: SourceStatus.error,
        },
        hasForecastCache: true,
        data: merged,
      );
      expect(page.mode, PageMode.ready);
      expect(page.degraded.contains(DegradedFlag.indices), isTrue);
    });

    test('能力位缺失（未请求）不算失败', () {
      final section = Section<ForecastData>(
        data: ForecastData.fromApiJson(validForecastJson(startTime: kNow - 7200)),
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
        ),
      );
      expect(merged.degraded.contains(DegradedFlag.indices), isFalse);
    });
  });

  group('卡片', () {
    testWidgets('有内容时渲染类型与等级；空列表不渲染', (tester) async {
      const items = <LifeIndexView>[
        LifeIndexView(
          name: '运动',
          category: '较适宜',
          text: '适合户外',
          isStrong: false,
        ),
        LifeIndexView(name: '洗车', category: '适宜', text: '', isStrong: true),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: LifeIndexCard(
                items: items,
                foreground: UiForeground.fromGradient(kNeutralGradient),
              ),
            ),
          ),
        ),
      );

      expect(find.text('生活指数'), findsOneWidget);
      expect(find.text('运动'), findsOneWidget);
      expect(find.text('较适宜'), findsOneWidget);
      expect(find.text('洗车'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LifeIndexCard(
              items: const <LifeIndexView>[],
              foreground: UiForeground.fromGradient(kNeutralGradient),
            ),
          ),
        ),
      );
      expect(find.text('生活指数'), findsNothing);
    });
  });
}

