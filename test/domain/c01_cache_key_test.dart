// C-01 缓存键（04 §C-01）。
//
// 断言：坐标差 0.0004 同键 / 0.002 不同键；单位不进键；版本变更失配；
// 越界抛 ArgumentError；tz 为空退化为 UTC。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/core/sha1.dart';
import 'package:tianqi/domain/cache_policy/c01_cache_key.dart';

void main() {
  group('C-01 坐标三位小数', () {
    test('差 0.0004 命中同键（用户走动几十米不该换键）', () {
      final a = cacheKeyOf(lat: 30.2941, lon: 120.1614, tz: 'Asia/Shanghai', schemaVersion: 3);
      final b = cacheKeyOf(lat: 30.2944, lon: 120.1614, tz: 'Asia/Shanghai', schemaVersion: 3);
      expect(a, b);
    });

    test('差 0.002 命中不同键', () {
      final a = cacheKeyOf(lat: 30.294, lon: 120.161, tz: 'Asia/Shanghai', schemaVersion: 3);
      final b = cacheKeyOf(lat: 30.296, lon: 120.161, tz: 'Asia/Shanghai', schemaVersion: 3);
      expect(a, isNot(b));
    });

    test('键是 sha1 摘要（40 位小写十六进制）', () {
      final key = cacheKeyOf(lat: 30.294, lon: 120.164, tz: 'Asia/Shanghai', schemaVersion: 3);
      expect(key, startsWith('sha1:'));
      expect(RegExp(r'^sha1:[0-9a-f]{40}$').hasMatch(key), isTrue);
    });

    test('键的 payload 与手册公式一致（v3|lat|lon|tz）', () {
      final key = cacheKeyOf(lat: 30.294, lon: 120.164, tz: 'Asia/Shanghai', schemaVersion: 3);
      final expected = sha1Hex('v3|lat=30.294|lon=120.164|tz=Asia/Shanghai');
      expect(key, 'sha1:$expected');
    });
  });

  group('C-01 单位不进键', () {
    test('函数签名里没有单位参数：同坐标/同时区/同版本必然同键', () {
      final metric = cacheKeyOf(lat: 30.294, lon: 120.164, tz: 'Asia/Shanghai', schemaVersion: 3);
      final imperial = cacheKeyOf(lat: 30.294, lon: 120.164, tz: 'Asia/Shanghai', schemaVersion: 3);
      expect(metric, imperial);
    });

    test('键内容不含 °C / °F / km/h 等单位（切单位不触发网络）', () {
      final key = cacheKeyOf(lat: 31.2304, lon: 121.4737, tz: 'Asia/Shanghai', schemaVersion: 3);
      for (final unitText in ['°C', '°F', 'km/h', 'mph', 'hPa', 'inHg', 'mm', 'ug', 'μg']) {
        expect(key.contains(unitText), isFalse, reason: unitText);
      }
    });
  });

  group('C-01 版本失配', () {
    test('schemaVersion 变更 → 全部失配', () {
      final v3 = cacheKeyOf(lat: 30.294, lon: 120.164, tz: 'Asia/Shanghai', schemaVersion: 3);
      final v4 = cacheKeyOf(lat: 30.294, lon: 120.164, tz: 'Asia/Shanghai', schemaVersion: 4);
      expect(v3, isNot(v4));
    });

    test('kCacheSchemaVersion 为当前版本常量', () {
      expect(kCacheSchemaVersion, 4);
      expect(
        cacheKeyOf(lat: 30.294, lon: 120.164, tz: 'Asia/Shanghai', schemaVersion: kCacheSchemaVersion),
        cacheKeyOf(lat: 30.294, lon: 120.164, tz: 'Asia/Shanghai', schemaVersion: 4),
      );
    });

    test('时区变更 → 不同键（同一坐标两个 tz 不能共用缓存）', () {
      expect(
        cacheKeyOf(lat: 30.294, lon: 120.164, tz: 'Asia/Shanghai', schemaVersion: 3),
        isNot(cacheKeyOf(lat: 30.294, lon: 120.164, tz: 'UTC', schemaVersion: 3)),
      );
    });
  });

  group('C-01 边界', () {
    test('tz 为空 → 退化为 UTC（不抛错）', () {
      final empty = cacheKeyOf(lat: 30.294, lon: 120.164, tz: '', schemaVersion: 3);
      final utc = cacheKeyOf(lat: 30.294, lon: 120.164, tz: 'UTC', schemaVersion: 3);
      expect(empty, utc);
    });

    test('纬度越界（|lat| > 90）→ ArgumentError', () {
      expect(
        () => cacheKeyOf(lat: 90.001, lon: 0, tz: 'UTC', schemaVersion: 3),
        throwsArgumentError,
      );
      expect(
        () => cacheKeyOf(lat: -91, lon: 0, tz: 'UTC', schemaVersion: 3),
        throwsArgumentError,
      );
    });

    test('经度越界（|lon| > 180）→ ArgumentError', () {
      expect(
        () => cacheKeyOf(lat: 0, lon: 180.5, tz: 'UTC', schemaVersion: 3),
        throwsArgumentError,
      );
    });

    test('边界内（±90 / ±180）不抛', () {
      expect(() => cacheKeyOf(lat: 90, lon: 180, tz: 'UTC', schemaVersion: 3), returnsNormally);
      expect(() => cacheKeyOf(lat: -90, lon: -180, tz: 'UTC', schemaVersion: 3), returnsNormally);
    });
  });
}
