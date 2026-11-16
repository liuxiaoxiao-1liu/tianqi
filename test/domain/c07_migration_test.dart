// C-07 缓存 schema 版本迁移（04 §C-07）。
//
// 断言：同版本直读；高版本丢弃；1→3 连续迁移；中间步抛异常丢弃；缺失迁移函数丢弃。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/cache_policy/c07_migration.dart';

void main() {
  group('C-07 同版本 / 高版本', () {
    test('同版本直读，migratedFrom == currentVersion', () {
      final r = migrateCacheJson(rawJson: {'schemaVersion': 3, 'x': 1}, currentVersion: 3);
      expect(r, isA<CacheLoadOk>());
      final ok = r as CacheLoadOk;
      expect(ok.migratedFrom, 3);
      expect(ok.json['x'], 1);
    });

    test('高版本（降级安装）→ 丢弃，宁可重取', () {
      final r = migrateCacheJson(rawJson: {'schemaVersion': 4}, currentVersion: 3);
      expect(r, isA<CacheLoadDiscarded>());
      expect((r as CacheLoadDiscarded).reason, contains('schema_future'));
    });

    test('schemaVersion 缺失视为 0', () {
      final r = migrateCacheJson(rawJson: {'x': 1}, currentVersion: 3);
      expect(r, isA<CacheLoadDiscarded>());
      expect((r as CacheLoadDiscarded).reason, contains('v0'));
    });

    test('schemaVersion 非数字 → 视为 0', () {
      final r = migrateCacheJson(rawJson: {'schemaVersion': '3'}, currentVersion: 3);
      expect(r, isA<CacheLoadDiscarded>());
    });
  });

  group('C-07 逐版本迁移', () {
    final migrations = <int, JsonMigration>{
      1: (json) => {...json, 'steps': [...(json['steps'] as List), 1]},
      2: (json) => {...json, 'steps': [...(json['steps'] as List), 2]},
    };

    test('1→3 连续走两步，最终 schemaVersion = 3', () {
      final r = migrateCacheJson(
        rawJson: {'schemaVersion': 1, 'steps': <int>[]},
        currentVersion: 3,
        migrations: migrations,
      );
      final ok = r as CacheLoadOk;
      expect(ok.migratedFrom, 1);
      expect(ok.json['steps'], [1, 2]);
      expect(ok.json['schemaVersion'], 3);
    });

    test('2→3 只走一步', () {
      final r = migrateCacheJson(
        rawJson: {'schemaVersion': 2, 'steps': <int>[]},
        currentVersion: 3,
        migrations: migrations,
      );
      expect((r as CacheLoadOk).json['steps'], [2]);
    });

    test('中间步抛异常 → 整体丢弃（不做部分迁移）', () {
      final failing = <int, JsonMigration>{
        1: (json) => {...json, 'steps': [1]},
        2: (json) => throw const FormatException('boom-mid'),
      };
      final r = migrateCacheJson(
        rawJson: {'schemaVersion': 1, 'steps': <int>[]},
        currentVersion: 3,
        migrations: failing,
      );
      expect(r, isA<CacheLoadDiscarded>());
      expect((r as CacheLoadDiscarded).reason, contains('schema_migration_failed'));
      expect(r.reason, contains('boom-mid'));
    });

    test('缺少某一步的迁移函数 → 丢弃', () {
      final r = migrateCacheJson(
        rawJson: {'schemaVersion': 1},
        currentVersion: 3,
        migrations: {1: (json) => json},
      );
      expect(r, isA<CacheLoadDiscarded>());
      expect((r as CacheLoadDiscarded).reason, contains('schema_no_migration'));
    });

    test('迁移不得修改入参（纯函数）', () {
      final raw = {'schemaVersion': 1, 'steps': <int>[]};
      migrateCacheJson(rawJson: raw, currentVersion: 3, migrations: migrations);
      expect(raw['schemaVersion'], 1);
      expect(raw['steps'], isEmpty);
    });
  });

  group('C-07 内置迁移表 defaultMigrations', () {
    test('1→3：hourly 有 pressure_msl 且 weather_code 为 int → 通过', () {
      final raw = <String, dynamic>{
        'schemaVersion': 1,
        'forecast': {
          'data': {
            'hourly': {
              'weather_code': [3, 61],
              'pressure_msl': [1010.0, 1011.0],
            },
          },
        },
      };
      final r = migrateCacheJson(
        rawJson: raw,
        currentVersion: 3,
        migrations: defaultMigrations,
      );
      expect(r, isA<CacheLoadOk>());
      final ok = r as CacheLoadOk;
      expect(ok.json['schemaVersion'], 3);
      expect(ok.migratedFrom, 1);
    });

    test('1→2：hourly 缺 pressure_msl → 整条丢弃（W-11 依赖它）', () {
      final raw = <String, dynamic>{
        'schemaVersion': 1,
        'forecast': {
          'data': {
            'hourly': {
              'weather_code': [3],
            },
          },
        },
      };
      final r = migrateCacheJson(rawJson: raw, currentVersion: 3, migrations: defaultMigrations);
      expect(r, isA<CacheLoadDiscarded>());
      expect((r as CacheLoadDiscarded).reason, contains('pressure_msl'));
    });

    test('2→3：weather_code 是字符串（历史草案）→ 丢弃', () {
      final raw = <String, dynamic>{
        'schemaVersion': 2,
        'forecast': {
          'data': {
            'hourly': {
              'weather_code': ['rain'],
              'pressure_msl': [1010.0],
            },
          },
        },
      };
      final r = migrateCacheJson(rawJson: raw, currentVersion: 3, migrations: defaultMigrations);
      expect(r, isA<CacheLoadDiscarded>());
      expect((r as CacheLoadDiscarded).reason, contains('weather_code'));
    });

    test('2→3：null 元素合法（元素级缺失）', () {
      final raw = <String, dynamic>{
        'schemaVersion': 2,
        'forecast': {
          'data': {
            'hourly': {
              'weather_code': [3, null],
              'pressure_msl': [1010.0, null],
            },
          },
        },
      };
      final r = migrateCacheJson(rawJson: raw, currentVersion: 3, migrations: defaultMigrations);
      expect(r, isA<CacheLoadOk>());
    });
  });
}
