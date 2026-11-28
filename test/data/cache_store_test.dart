// C-06/C-07 缓存读写（04 §C-06 / §C-07）。
//
// 断言：写入 → 读回相等；schemaVersion 缺失视为 0 丢弃；64KB 裁剪（hourly 48 / daily 7）；
// LRU 淘汰；解析失败当无缓存。
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/core/clock.dart';
import 'package:tianqi/data/cache/cache_store.dart';
import 'package:tianqi/data/cache/key_value_store.dart';
import 'package:tianqi/domain/cache_policy/c01_cache_key.dart';
import 'package:tianqi/domain/models/air_quality.dart';
import 'package:tianqi/domain/models/forecast_data.dart';
import 'package:tianqi/domain/models/location.dart';
import 'package:tianqi/domain/models/minutely_point.dart';
import 'package:tianqi/domain/models/snapshot.dart';

import '../fixtures/forecast_fixture.dart';

const int kNow = 1794671100;

Location locationAt(double lat) => Location(
      id: 'geo:$lat,120.164',
      name: '杭州',
      lat: lat,
      lon: 120.164,
      tz: 'Asia/Shanghai',
    );

String keyFor(double lat) => cacheKeyOf(
      lat: lat,
      lon: 120.164,
      tz: 'Asia/Shanghai',
      schemaVersion: kCacheSchemaVersion,
    );

Snapshot snapshot({
  double lat = 30.294,
  int hours = 24,
  int days = 3,
  int? forecastAt,
}) =>
    Snapshot(
      schemaVersion: kCacheSchemaVersion,
      key: keyFor(lat),
      location: locationAt(lat),
      forecast: Section<ForecastData>(
        data: ForecastData.fromApiJson(
          validForecastJson(startTime: kNow - 2 * 3600, hours: hours, days: days),
        ),
        fetchedAt: forecastAt ?? kNow,
      ),
      aqi: Section<AirQuality>(
        data: AirQuality.fromApiJson(validAqiJson(startTime: kNow - 47 * 3600)),
        fetchedAt: kNow,
      ),
      minutely: Section<List<MinutelyPoint>>(
        data: MinutelyPoint.listFromApiJson(
          validMinutelyJson(startTime: kNow)['minutely_15'] as Map<String, dynamic>,
        ),
        fetchedAt: kNow,
      ),
    );

void main() {
  late MemoryKeyValueStore store;
  late FixedClock clock;
  late KeyValueCacheStore cache;

  setUp(() {
    store = MemoryKeyValueStore();
    clock = FixedClock(kNow);
    cache = KeyValueCacheStore(store: store, clock: clock);
  });

  group('C-06 写入 → 读回', () {
    test('整条快照（forecast + aqi + minutely）往返一致', () async {
      final s = snapshot();
      await cache.write(s);

      final read = await cache.read(s.key);
      expect(read, isNotNull);
      expect(read!.schemaVersion, kCacheSchemaVersion);
      expect(read.key, s.key);
      expect(read.location.name, '杭州');
      expect(read.forecast, isNotNull);
      expect(read.forecast!.fetchedAt, kNow);
      expect(read.forecast!.data.current.tempC, 16.3);
      expect(read.forecast!.data.current.code, 3);
      expect(read.forecast!.data.timezone, 'Asia/Shanghai');
      expect(read.forecast!.data.hourly, hasLength(24));
      expect(read.forecast!.data.daily, hasLength(3));
      expect(read.aqi!.data.eaqi, 73);
      expect(read.minutely!.data, hasLength(96));
    });

    test('缺失的分区读回仍为 null（分区独立）', () async {
      final s = Snapshot(
        schemaVersion: kCacheSchemaVersion,
        key: keyFor(30.294),
        location: locationAt(30.294),
        forecast: Section<ForecastData>(
          data: ForecastData.fromApiJson(validForecastJson(startTime: kNow - 3600, hours: 6, days: 1)),
          fetchedAt: kNow,
        ),
      );
      await cache.write(s);
      final read = await cache.read(s.key);
      expect(read!.aqi, isNull);
      expect(read.minutely, isNull);
    });

    test('未写入的 key → null', () async {
      expect(await cache.read('nope'), isNull);
    });

    test('cachedKeys 记录写入的 key', () async {
      await cache.write(snapshot());
      expect(await cache.cachedKeys(), [keyFor(30.294)]);
    });
  });

  group('C-07 版本与解析', () {
    test('schemaVersion 缺失（视为 0）→ 丢弃，读回 null', () async {
      final raw = snapshot().toCacheJson()..remove('schemaVersion');
      await store.setString('cache:${keyFor(30.294)}', jsonEncode(raw));
      expect(await cache.read(keyFor(30.294)), isNull);
    });

    test('schemaVersion 高于当前版本 → 丢弃', () async {
      final raw = snapshot().toCacheJson()..['schemaVersion'] = kCacheSchemaVersion + 1;
      await store.setString('cache:${keyFor(30.294)}', jsonEncode(raw));
      expect(await cache.read(keyFor(30.294)), isNull);
    });

    test('低版本 v2/v3 → 丢弃（v4 换源，旧结构不迁移）', () async {
      for (final v in [2, 3]) {
        final raw = snapshot().toCacheJson()..['schemaVersion'] = v;
        await store.setString('cache:${keyFor(30.294)}', jsonEncode(raw));
        expect(await cache.read(keyFor(30.294)), isNull, reason: 'v$v');
      }
    });

    test('低版本但迁移失败（缺 hourly.pressure_msl）→ 丢弃', () async {
      final raw = snapshot().toCacheJson()..['schemaVersion'] = 1;
      final hourly = ((raw['forecast'] as Map)['data'] as Map)['hourly'] as Map;
      hourly.remove('pressure_msl');
      await store.setString('cache:${keyFor(30.294)}', jsonEncode(raw));
      expect(await cache.read(keyFor(30.294)), isNull);
    });

    test('JSON 解析失败 → 当作无缓存（不抛到 UI）', () async {
      await store.setString('cache:${keyFor(30.294)}', '{not json');
      expect(await cache.read(keyFor(30.294)), isNull);
    });

    test('根不是对象 → null', () async {
      await store.setString('cache:${keyFor(30.294)}', '[1,2,3]');
      expect(await cache.read(keyFor(30.294)), isNull);
    });
  });

  group('C-06 体积裁剪', () {
    test('240 点 / 10 天写后被裁到 hourly 48 / daily 7', () async {
      final big = snapshot(hours: 240, days: 10);
      await cache.write(big);
      final read = await cache.read(big.key);
      expect(read!.forecast!.data.hourly, hasLength(48));
      expect(read.forecast!.data.daily, hasLength(7));
    });

    test('裁剪后单条体积 <= 64KB', () async {
      final big = snapshot(hours: 240, days: 10);
      await cache.write(big);
      final raw = await store.getString('cache:${big.key}');
      expect(raw!.length, lessThanOrEqualTo(64 * 1024));
    });
  });

  group('C-06 LRU 淘汰', () {
    test('容量 3 + 写入 4 条 → 只剩 3 条', () async {
      final small = KeyValueCacheStore(store: store, clock: clock, capacity: 3);
      for (final lat in [30.294, 31.294, 32.294, 33.294]) {
        await small.write(snapshot(lat: lat));
      }
      final keys = await small.cachedKeys();
      expect(keys, hasLength(3));
    });

    test('读过的条目不会先被淘汰', () async {
      final small = KeyValueCacheStore(store: store, clock: clock, capacity: 2);
      await small.write(snapshot(lat: 30.294)); // A
      await small.write(snapshot(lat: 31.294)); // B
      // 1.5.0：lastAccess 写入有 60s 节流（读路径不再每次写盘），
      // 所以要让「触碰」生效必须跨过这个窗口。
      clock.advance(70);
      await small.read(keyFor(30.294)); // 触碰 A
      await small.write(snapshot(lat: 32.294)); // C
      final keys = await small.cachedKeys();
      expect(keys, contains(keyFor(30.294)));
      expect(keys, contains(keyFor(32.294)));
      expect(keys, isNot(contains(keyFor(31.294))));
    });
  });

  group('C-06 删除与清空', () {
    test('remove 后读不到，key 也从索引移除', () async {
      final s = snapshot();
      await cache.write(s);
      await cache.remove(s.key);
      expect(await cache.read(s.key), isNull);
      expect(await cache.cachedKeys(), isEmpty);
    });

    test('clear 清空所有缓存条目', () async {
      await cache.write(snapshot());
      await cache.write(snapshot(lat: 31.294));
      await cache.clear();
      expect(await cache.cachedKeys(), isEmpty);
      expect((await store.keys()).where((k) => k.startsWith('cache:')), isEmpty);
    });
  });
}
