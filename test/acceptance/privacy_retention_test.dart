// 隐私保留期与「删除城市 = 删除数据」的验收（审计发现的三处不符）。
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tianqi/core/clock.dart';
import 'package:tianqi/data/cache/key_value_store.dart';
import 'package:tianqi/data/location/location_service.dart';
import 'package:tianqi/data/location/position_source.dart';
import 'package:tianqi/data/settings/settings_store.dart';
import 'package:tianqi/domain/models/forecast_data.dart';
import 'package:tianqi/domain/models/geo_point.dart';
import 'package:tianqi/domain/models/location.dart';
import 'package:tianqi/domain/models/snapshot.dart';
import 'package:tianqi/state/providers.dart';

import '../fixtures/consent_fixture.dart';
import '../fixtures/fake_provider.dart';
import '../fixtures/forecast_fixture.dart';
import 'package:tianqi/domain/models/legal_consent.dart';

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
  group('删除城市 = 删除该城市缓存与坐标', () {
    test('缓存快照被移除，写前备份里也不再有该城市坐标', () async {
      final store = MemoryKeyValueStore();
      final clock = FixedClock(kNow);
      final container = ProviderContainer(
        overrides: [
          keyValueStoreProvider.overrideWithValue(store),
          clockProvider.overrideWithValue(clock),
          positionSourceProvider.overrideWithValue(
            FakePositionSource(position: const GeoPoint(30.294, 120.164)),
          ),
          consentProvider.overrideWith(
            () => DecidedConsentNotifier(ConsentStatus.full),
          ),
          weatherProviderProvider.overrideWithValue(
            FakeWeatherProvider(
              forecast: ForecastData.fromApiJson(
                validForecastJson(startTime: kNow - 7200),
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(cityListProvider.notifier);
      await notifier.init();

      final target = city('geo:39.904,116.407', '北京', 39.904, 116.407);
      await notifier.add(target);

      final repo = container.read(repositoryProvider);
      final key = repo.cacheKeyFor(target);
      await repo.cache.write(
        Snapshot(
          schemaVersion: 4,
          key: key,
          location: target,
          forecast: Section<ForecastData>(
            data: ForecastData.fromApiJson(
              validForecastJson(startTime: kNow - 7200),
            ),
            fetchedAt: kNow,
          ),
        ),
      );
      expect(await repo.cache.read(key), isNotNull);

      expect(await notifier.remove(target.id), isTrue);
      expect(
        await repo.cache.read(key),
        isNull,
        reason: '删城市必须删掉含坐标的缓存快照',
      );

      // 备份是「写前快照」，删除后必须刷新，否则被删城市的坐标还留在本机。
      final backup = store.getString('cities:backup');
      final backupJson = await backup;
      expect(backupJson ?? '', isNot(contains('39.904')));
      expect(backupJson ?? '', isNot(contains('北京')));

      // 幂等：再删一次仍然成功，不再写坏数据。
      expect(await notifier.remove(target.id), isTrue);

      final persisted = await CityStore(store).read();
      expect(persisted.any((r) => r.location.id == target.id), isFalse);
    });
  });

  group('「上次位置」保留期', () {
    test('超过 48h 的记录被删除，而不是只跳过', () async {
      final stale = LastKnownLocation(
        point: const GeoPoint(31.2304, 121.4737),
        at: kNow - 49 * 3600,
        tz: 'Asia/Shanghai',
      );
      final store = MemoryKeyValueStore(<String, String>{
        'location:lastKnown': _json(stale),
      });
      final clock = FixedClock(kNow);
      final service = LocationService(
        source: FakePositionSource(
          position: null,
          permissionGranted: false,
        ),
        store: store,
        clock: clock,
      );

      await service.resolve();
      expect(
        await store.getString('location:lastKnown'),
        isNull,
        reason: '「最长保留 48 小时」意味着过期要删掉',
      );
    });

    test('48h 内的记录保留', () async {
      final fresh = LastKnownLocation(
        point: const GeoPoint(31.2304, 121.4737),
        at: kNow - 2 * 3600,
        tz: 'Asia/Shanghai',
      );
      final store = MemoryKeyValueStore(<String, String>{
        'location:lastKnown': _json(fresh),
      });
      final service = LocationService(
        source: FakePositionSource(
          position: null,
          permissionGranted: false,
        ),
        store: store,
        clock: FixedClock(kNow),
      );

      await service.resolve();
      expect(await store.getString('location:lastKnown'), isNotNull);
    });
  });
}

String _json(LastKnownLocation record) {
  // 与 LastKnownLocation.toJson 一致（避免依赖 dart:convert 的 import 顺序）。
  return '{"lat":${record.point.lat},"lon":${record.point.lon},'
      '"at":${record.at},"tz":"${record.tz}"}';
}
