// 09) state —— SearchNotifier（L-05 防抖 / L-07 负缓存）。
//
// 用 overrideWithValue 注入一个「无 geocodeApi」的 WeatherRepository：
// search() 不碰网络（SearchCachePolicy 全内存），再断言防抖与最小长度。
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/core/clock.dart';
import 'package:tianqi/data/cache/cache_store.dart';
import 'package:tianqi/data/cache/key_value_store.dart';
import 'package:tianqi/data/repository/weather_repository.dart';
import 'package:tianqi/domain/models/forecast_data.dart';
import 'package:tianqi/domain/models/geocandidate.dart';
import 'package:tianqi/state/providers.dart';

import '../fixtures/fake_provider.dart';
import '../fixtures/forecast_fixture.dart';

const int kNow = 1794671100;

/// 记录 search 调用次数的仓储（不发网络：qweather 为 null）。
class SpyRepository extends WeatherRepository {
  SpyRepository({required super.provider, required super.cache, required super.clock})
      : super(sleeper: (ms) async {}, qweather: null);

  int searchCalls = 0;
  String? lastQuery;

  @override
  Future<List<GeoCandidate>> search(String query, {String? currentCountry}) {
    searchCalls++;
    lastQuery = query;
    return super.search(query, currentCountry: currentCountry);
  }
}

({ProviderContainer container, SpyRepository repo}) makeContainer() {
  final clock = FixedClock(kNow);
  final kv = MemoryKeyValueStore();
  final repo = SpyRepository(
    provider: FakeWeatherProvider(
      forecast: ForecastData.fromApiJson(validForecastJson(startTime: kNow - 3600, hours: 6, days: 1)),
    ),
    cache: KeyValueCacheStore(store: kv, clock: clock),
    clock: clock,
  );
  final container = ProviderContainer(
    overrides: [
      keyValueStoreProvider.overrideWithValue(kv),
      clockProvider.overrideWithValue(clock),
      repositoryProvider.overrideWithValue(repo),
    ],
  );
  return (container: container, repo: repo);
}

Future<void> pastDebounce() => Future<void>.delayed(const Duration(milliseconds: 350));

void main() {
  group('L-05 输入策略', () {
    test('composing 中（拼音未上屏）→ 不发请求、无提示', () async {
      final env = makeContainer();
      addTearDown(env.container.dispose);
      final n = env.container.read(searchProvider.notifier);

      n.onChanged('hangzhou', composing: 'hangzhou');
      await pastDebounce();
      expect(env.repo.searchCalls, 0);
      expect(env.container.read(searchProvider).hint, isNull);
      expect(env.container.read(searchProvider).isSearching, isFalse);
    });

    test('「杭」→ 不请求，提示「再输入一个字符」', () async {
      final env = makeContainer();
      addTearDown(env.container.dispose);
      final n = env.container.read(searchProvider.notifier);

      n.onChanged('杭');
      await pastDebounce();
      expect(env.repo.searchCalls, 0);
      expect(env.container.read(searchProvider).hint, '再输入一个字符');
    });

    test('「杭州」→ 300ms 后发起一次请求（isSearching 先为 true）', () async {
      final env = makeContainer();
      addTearDown(env.container.dispose);
      final n = env.container.read(searchProvider.notifier);

      n.onChanged('杭州');
      expect(env.container.read(searchProvider).isSearching, isTrue);
      expect(env.repo.searchCalls, 0, reason: '防抖期内不得请求');

      await pastDebounce();
      expect(env.repo.searchCalls, 1);
      expect(env.repo.lastQuery, '杭州');
      expect(env.container.read(searchProvider).isSearching, isFalse);
    });

    test('连续输入只触发最后一次（防抖）', () async {
      final env = makeContainer();
      addTearDown(env.container.dispose);
      final n = env.container.read(searchProvider.notifier);

      n.onChanged('杭州');
      n.onChanged('杭州市');
      n.onChanged('杭州市西');
      await pastDebounce();

      expect(env.repo.searchCalls, 1, reason: '10 次连输也只应发 1 次');
      expect(env.repo.lastQuery, '杭州市西');
      expect(env.container.read(searchProvider).query, '杭州市西');
    });

    test('输入变短到不足最小长度 → 取消在途请求并清空结果', () async {
      final env = makeContainer();
      addTearDown(env.container.dispose);
      final n = env.container.read(searchProvider.notifier);

      n.onChanged('杭州');
      n.onChanged('杭');
      await pastDebounce();
      expect(env.repo.searchCalls, 0);
      expect(env.container.read(searchProvider).results, isEmpty);
      expect(env.container.read(searchProvider).isSearching, isFalse);
    });

    test('空输入 → 提示输入城市名', () async {
      final env = makeContainer();
      addTearDown(env.container.dispose);
      env.container.read(searchProvider.notifier).onChanged('   ');
      await pastDebounce();
      expect(env.repo.searchCalls, 0);
      expect(env.container.read(searchProvider).hint, '输入城市名');
    });
  });

  group('L-07 负缓存与重试', () {
    test('无 geocodeApi → 结果为空，标记 isNegative（负缓存结论）', () async {
      final env = makeContainer();
      addTearDown(env.container.dispose);
      env.container.read(searchProvider.notifier).onChanged('杭州');
      await pastDebounce();

      final s = env.container.read(searchProvider);
      expect(s.results, isEmpty);
      expect(s.isNegative, isTrue);
      expect(s.isEmpty, isTrue);
    });

    test('retry：清负缓存后重新查询一次', () async {
      final env = makeContainer();
      addTearDown(env.container.dispose);
      final n = env.container.read(searchProvider.notifier);

      n.onChanged('杭州');
      await pastDebounce();
      expect(env.repo.searchCalls, 1);

      await n.retry();
      expect(env.repo.searchCalls, 2);
    });

    test('retry 在空查询时不做任何事', () async {
      final env = makeContainer();
      addTearDown(env.container.dispose);
      await env.container.read(searchProvider.notifier).retry();
      expect(env.repo.searchCalls, 0);
    });

    test('clear 重置状态', () async {
      final env = makeContainer();
      addTearDown(env.container.dispose);
      final n = env.container.read(searchProvider.notifier);

      n.onChanged('杭州');
      await pastDebounce();
      n.clear();
      final s = env.container.read(searchProvider);
      expect(s.query, '');
      expect(s.results, isEmpty);
      expect(s.isSearching, isFalse);
    });
  });

  group('防抖常量', () {
    test('300ms —— 与 L-05 手册一致', () async {
      final env = makeContainer();
      addTearDown(env.container.dispose);
      env.container.read(searchProvider.notifier).onChanged('杭州');

      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(env.repo.searchCalls, 0, reason: '100ms 时还不应请求');
      await pastDebounce();
      expect(env.repo.searchCalls, 1);
    });
  });
}
