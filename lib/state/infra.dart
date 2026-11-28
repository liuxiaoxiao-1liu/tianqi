import '../core/clock.dart';
import '../core/random.dart';
import '../data/api/app_identity.dart';
import '../data/api/qweather_api.dart';
import '../data/api/qweather_config.dart';
import '../data/cache/cache_store.dart';
import '../data/cache/key_value_store.dart';
import '../data/health/provider_health.dart';
import '../data/health/request_budget.dart';
import '../data/location/location_service.dart';
import '../data/location/position_source.dart';
import '../data/provider/qweather_provider.dart';
import '../data/repository/weather_repository.dart';
import '../data/settings/settings_store.dart';
import '../domain/provider/weather_provider.dart';
import '../domain/time/t01_time_base.dart';

/// 默认实现的装配工厂：把「怎么造对象」集中一处，便于测试整体替换。
class ProviderFactory {
  const ProviderFactory();

  Clock clock() => const SystemClock();

  RandomProvider random() => SeededRandomProvider(42);

  TimeBase timeBase() => TimeBase();

  KeyValueStore keyValueStore() => PrefsKeyValueStore();

  /// 和风天气客户端：只有注入 `--dart-define=QWEATHER_HOST/QWEATHER_KEY` 时才启用。
  ///
  /// 本项目**只有一个数据源**（和风），未配置时返回 null → provider 统一报
  /// `ErrorKind.configMissing`，UI 提示「数据源未配置」，不再有第二条兜底链路。
  ///
  /// [appIdentity] 在 `main()` 启动时异步取一次，用于和风「Android 应用限制」；
  /// 取不到时为空值，请求头退回只有 API KEY。
  QWeatherApi? qweatherApi({AppIdentity appIdentity = const AppIdentity.empty()}) =>
      QWeatherConfig.isConfigured
      ? QWeatherApi(
          host: QWeatherConfig.host,
          apiKey: QWeatherConfig.apiKey,
          proxyBase: QWeatherConfig.usesProxy ? QWeatherConfig.proxyBase : null,
          appIdentity: appIdentity,
        )
      : null;

  /// 读取本机包名 + 签名证书 SHA-1（和风「Android 应用限制」用）。
  AppIdentitySource appIdentitySource() => const PlatformAppIdentitySource();

  ProviderHealthTracker health() => ProviderHealthTracker();

  WeatherRepository repository({
    required WeatherProvider provider,
    required CacheStore cache,
    required Clock clock,
    required ProviderHealthTracker health,
    QWeatherApi? qweather,
    RequestBudget? budget,
  }) => WeatherRepository(
    provider: provider,
    cache: cache,
    clock: clock,
    health: health,
    qweather: qweather,
    budget: budget,
  );

  /// E-04 请求预算（1.5.0 起持久化：日/月计数落到本机键值存储）。
  RequestBudget requestBudget({required Clock clock, KeyValueStore? store}) =>
      RequestBudget(clock: clock, store: store);

  WeatherProvider weatherProvider({QWeatherApi? api, TimeBase? timeBase}) =>
      QWeatherProvider(api: api, timeBase: timeBase);

  CacheStore cacheStore({required KeyValueStore store, required Clock clock}) =>
      KeyValueCacheStore(store: store, clock: clock);

  PositionSource positionSource() => GeolocatorPositionSource();

  LocationService locationService({
    required PositionSource source,
    required KeyValueStore store,
    required Clock clock,
  }) => LocationService(source: source, store: store, clock: clock);

  SettingsStore settingsStore(KeyValueStore store) => SettingsStore(store);

  CityStore cityStore(KeyValueStore store) => CityStore(store);
}
