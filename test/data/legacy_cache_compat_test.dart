// 1.2.1 瘦身清理的兼容回归：删功能不能让老用户的数据「读不出来」。
//
// 背景：1.2.0 的缓存快照有 `indices` 分区，设置 JSON 里有 `monthlyBudgetYuan` /
// `showRealtimeAqi` 两个键；1.2.1 把这三样都删了。这里钉死两件事：
// 1) 旧 JSON 解码不抛异常，未知键被忽略（只按名读取现存字段）；
// 2) 新写出的 JSON 不再包含已删除的键（否则「删了又写回去」会一直漂移）。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/models/settings.dart';
import 'package:tianqi/domain/models/snapshot.dart';

import '../fixtures/forecast_fixture.dart';

const int kLegacyNow = 1794671100;

Map<String, dynamic> _legacySnapshotJson() => <String, dynamic>{
  'schemaVersion': 4,
  'key': 'geo:30.29,120.16',
  'location': <String, dynamic>{
    'id': 'geo:30.29,120.16',
    'name': '杭州',
    'lat': 30.29,
    'lon': 120.16,
    'tz': 'Asia/Shanghai',
  },
  'forecast': <String, dynamic>{
    'fetchedAt': kLegacyNow,
    'data': validForecastJson(startTime: kLegacyNow),
  },
  'aqiTrend': <String, dynamic>{
    'fetchedAt': kLegacyNow,
    'data': <dynamic>[],
  },
  // 1.2.0 才有：生活指数分区（1.2.1 已删除该功能）。
  'indices': <String, dynamic>{
    'fetchedAt': kLegacyNow,
    'data': <dynamic>[
      <String, dynamic>{
        'date': '2026-11-21',
        'type': '1',
        'name': '运动',
        'level': 3,
        'category': '较适宜',
        'text': '天气不错，适合运动',
      },
    ],
  },
};

void main() {
  group('1.2.1 旧数据兼容', () {
    test('旧缓存含 indices 分区 → 解码不炸，其余分区照常', () {
      final snapshot = Snapshot.fromCacheJson(_legacySnapshotJson());

      expect(snapshot.forecast, isNotNull);
      expect(snapshot.location.name, '杭州');
      expect(snapshot.aqiTrend, isNotNull);
    });

    test('新写出的快照不再包含 indices 键', () {
      final snapshot = Snapshot.fromCacheJson(_legacySnapshotJson());
      final json = snapshot.toCacheJson();

      expect(json.containsKey('indices'), isFalse);
      expect(json.containsKey('forecast'), isTrue);
    });

    test('旧设置 JSON 含 monthlyBudgetYuan / showRealtimeAqi → 只读现存键，不炸', () {
      final settings = AppSettings.fromJson(<String, dynamic>{
        'refreshIntervalMinutes': 30,
        'monthlyBudgetYuan': 200,
        'showRealtimeAqi': true,
        'sceneBackground': false,
      });

      expect(settings.refreshIntervalMinutes, 30);
      expect(settings.sceneBackground, isFalse);

      final json = settings.toJson();
      expect(json.containsKey('monthlyBudgetYuan'), isFalse);
      expect(json.containsKey('showRealtimeAqi'), isFalse);
    });
  });
}
