import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/clock.dart';
import '../core/random.dart';
import '../data/api/app_identity.dart';
import '../data/api/qweather_api.dart';
import '../data/background/background_limit.dart';
import '../data/cache/cache_store.dart';
import '../data/cache/key_value_store.dart';
import '../data/device/device_state.dart';
import '../data/diagnostics/error_log.dart';
import '../data/health/provider_health.dart';
import '../data/health/request_budget.dart';
import '../data/location/location_service.dart';
import '../data/location/position_source.dart';
import '../data/notifications/flutter_local_notifier.dart';
import '../data/notifications/notification_service.dart';
import '../data/repository/weather_repository.dart';
import '../data/settings/search_history_store.dart';
import '../data/settings/settings_store.dart';
import '../data/widgets/home_widget_service.dart';
import '../domain/models/legal_consent.dart';
import '../domain/search/history.dart';
import '../domain/models/settings.dart';
import '../domain/provider/weather_provider.dart';
import '../domain/time/t01_time_base.dart';
import 'city_notifier.dart';
import 'consent_notifier.dart';
import 'nearby_notifier.dart';
import 'notification_notifier.dart';
import 'search_history_notifier.dart';
import 'infra.dart';
import 'search_notifier.dart';
import 'settings_notifier.dart';
import 'weather_notifier.dart';

/// 全局 Provider 图。
final factoryProvider = Provider<ProviderFactory>(
  (ref) => const ProviderFactory(),
);

final clockProvider = Provider<Clock>(
  (ref) => ref.watch(factoryProvider).clock(),
);

final randomProvider = Provider<RandomProvider>(
  (ref) => ref.watch(factoryProvider).random(),
);

final timeBaseProvider = Provider<TimeBase>(
  (ref) => ref.watch(factoryProvider).timeBase(),
);

final keyValueStoreProvider = Provider<KeyValueStore>(
  (ref) => ref.watch(factoryProvider).keyValueStore(),
);

final cacheStoreProvider = Provider<CacheStore>(
  (ref) => ref
      .watch(factoryProvider)
      .cacheStore(
        store: ref.watch(keyValueStoreProvider),
        clock: ref.watch(clockProvider),
      ),
);

/// 本机安装包身份（包名 + 签名 SHA-1）。
///
/// 在 `main()` 里异步解析一次后用 `overrideWithValue` 注入；测试与桌面环境
/// 保持空值，请求头里就只带 API KEY，行为与加此功能前一致。
final appIdentityProvider = Provider<AppIdentity>(
  (ref) => const AppIdentity.empty(),
);

/// 和风天气客户端（唯一数据源：天气 + 搜索；未配置时为 null）。
final qweatherApiProvider = Provider<QWeatherApi?>(
  (ref) => ref
      .watch(factoryProvider)
      .qweatherApi(appIdentity: ref.watch(appIdentityProvider)),
);

final providerHealthProvider = Provider<ProviderHealthTracker>(
  (ref) => ref.watch(factoryProvider).health(),
);

/// 可替换的数据源（测试注入假 provider，不 mock 网络库内部）。
final weatherProviderProvider = Provider<WeatherProvider>(
  (ref) => ref
      .watch(factoryProvider)
      .weatherProvider(
        api: ref.watch(qweatherApiProvider),
        timeBase: ref.watch(timeBaseProvider),
      ),
);

/// 设备状态（省电模式 / 网络连通性）读取（1.5.0）。
///
/// 给 C-11 的两条此前无数据源的策略供数据：低电量降频、网络恢复重试。
final deviceStateSourceProvider = Provider<DeviceStateSource>(
  (ref) => const PlatformDeviceStateSource(),
);

/// 后台运行限制（电池优化 / 自启动）的读取与引导（1.5.0）。
///
/// 与 S-6 后台轮询直接相关：被系统限制时，周期任务会被压住甚至不执行。
final backgroundLimitSourceProvider = Provider<BackgroundLimitSource>(
  (ref) => const PlatformBackgroundLimitSource(),
);

/// 本机错误记录（1.5.0）：由 `main()` 在启动时装好三层捕获后注入。
///
/// 默认实例也能用（读不到就是空清单），所以测试与桌面环境不需要额外 override。
final errorLogProvider = Provider<ErrorLogStore>(
  (ref) => ErrorLogStore(
    store: ref.watch(keyValueStoreProvider),
    clock: ref.watch(clockProvider),
  ),
);

/// E-04 请求预算：1.5.0 起计数持久化到本机键值存储，
/// 杀进程重开后不再归零（此前「日上限」只在单次运行内有效）。
final requestBudgetProvider = Provider<RequestBudget>(
  (ref) => ref
      .watch(factoryProvider)
      .requestBudget(
        clock: ref.watch(clockProvider),
        store: ref.watch(keyValueStoreProvider),
      ),
);

final repositoryProvider = Provider<WeatherRepository>(
  (ref) => ref
      .watch(factoryProvider)
      .repository(
        provider: ref.watch(weatherProviderProvider),
        cache: ref.watch(cacheStoreProvider),
        clock: ref.watch(clockProvider),
        health: ref.watch(providerHealthProvider),
        qweather: ref.watch(qweatherApiProvider),
        budget: ref.watch(requestBudgetProvider),
      ),
);

final positionSourceProvider = Provider<PositionSource>(
  (ref) => ref.watch(factoryProvider).positionSource(),
);

final locationServiceProvider = Provider<LocationService>(
  (ref) => ref
      .watch(factoryProvider)
      .locationService(
        source: ref.watch(positionSourceProvider),
        store: ref.watch(keyValueStoreProvider),
        clock: ref.watch(clockProvider),
      ),
);

final settingsStoreProvider = Provider<SettingsStore>(
  (ref) => ref
      .watch(factoryProvider)
      .settingsStore(ref.watch(keyValueStoreProvider)),
);

final cityStoreProvider = Provider<CityStore>(
  (ref) =>
      ref.watch(factoryProvider).cityStore(ref.watch(keyValueStoreProvider)),
);

// ---------------- 业务 Notifier ----------------

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);

/// 隐私同意状态（P0-4）：未决定时主屏不构建。
final consentProvider = NotifierProvider<ConsentNotifier, LegalConsent>(
  ConsentNotifier.new,
);

final cityListProvider = NotifierProvider<CityNotifier, CityListState>(
  CityNotifier.new,
);

final weatherNotifierProvider = NotifierProvider<WeatherNotifier, WeatherState>(
  WeatherNotifier.new,
);

/// 对外主入口：主屏状态（UI 只读这里）。
final weatherStateProvider = weatherNotifierProvider;

final searchProvider = NotifierProvider<SearchNotifier, SearchState>(
  SearchNotifier.new,
);

/// P2-11：搜索历史（本机、最多 20 条、可清空）。
final searchHistoryStoreProvider = Provider<SearchHistoryStore>(
  (ref) => SearchHistoryStore(ref.watch(keyValueStoreProvider)),
);

final searchHistoryProvider =
    NotifierProvider<SearchHistoryNotifier, List<SearchHistoryEntry>>(
      SearchHistoryNotifier.new,
    );

/// P2-11：搜索页「附近城市」。
final nearbyProvider = NotifierProvider<NearbyNotifier, NearbyState>(
  NearbyNotifier.new,
);

// ---------------- P2-2 每日通知 ----------------

/// 本地每日通知的实现（测试 override 成 `FakeNotifier`，不触发平台通道）。
final notificationServiceProvider = Provider<NotificationService>(
  (ref) => FlutterLocalNotifier(),
);

/// 每日通知开关与排程（纯本地定时，无服务端推送）。
final notificationProvider =
    NotifierProvider<NotificationNotifier, NotificationState>(
      NotificationNotifier.new,
    );

// ---------------- P2-3 桌面小组件 ----------------

/// 桌面小组件的平台桥（测试 override 成 FakeHomeWidgetService）。
final homeWidgetServiceProvider = Provider<HomeWidgetService>(
  (ref) => const PlatformHomeWidgetService(),
);
