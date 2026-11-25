import 'package:flutter/foundation.dart';

import '../../core/clock.dart';
import '../../domain/models/geo_point.dart';
import '../../domain/models/location.dart';
import '../../domain/models/weather_alert.dart';
import '../../domain/notifications/alert_poll.dart';
import '../api/app_identity.dart';
import '../api/app_identity_cache.dart';
import '../api/qweather_api.dart';
import '../api/qweather_config.dart';
import '../cache/key_value_store.dart';
import '../notifications/change_alert_store.dart';
import '../notifications/flutter_local_notifier.dart';
import '../notifications/notification_service.dart';
import '../settings/settings_store.dart';
import 'alert_poll_runner.dart';
import 'alert_poll_seen_store.dart';

/// 后台 isolate 的最小手工装配（S-6）。
///
/// 后台任务跑在**独立 isolate**：没有 `ProviderScope`、没有 `WidgetRef`、
/// 没有主 isolate 的任何单例。所以这里把需要的东西一件件重新造出来：
///
/// ```text
/// PrefsKeyValueStore ──> SettingsStore / CityStore / AlertPollSeenStore
///                    └──> ChangeAlertDedupeStore
/// QWeatherApi ─────────────> fetchAlerts()
/// FlutterLocalNotifier ────> showWeatherAlert()
/// ```
///
/// **只依赖 core/domain/data**，不 import state/ui：后台 isolate 里
/// 没有任何 UI 能跑，拉起来只会多消耗几十 MB。
class AlertPollAssembly {
  AlertPollAssembly({
    KeyValueStore? store,
    Clock? clock,
    AlertNotificationSink? notifier,
    bool? configured,
    this.api,
  }) : _store = store ?? PrefsKeyValueStore(),
       _clock = clock ?? const SystemClock(),
       _notifier = notifier ?? _BackgroundNotifier(),
       _configured = configured ?? QWeatherConfig.isConfigured;

  final KeyValueStore _store;
  final Clock _clock;
  final AlertNotificationSink _notifier;
  final bool _configured;

  /// 注入的和风客户端（测试用）；为空时按编译期配置新建。
  final QWeatherApi? api;

  /// 构造一次性的 [AlertPollRunner]（每次执行都新建，不缓存跨轮状态）。
  AlertPollRunner runner() {
    final SettingsStore settingsStore = SettingsStore(_store);
    final CityStore cityStore = CityStore(_store);
    final AlertPollSeenStore seenStore = AlertPollSeenStore(_store);
    final ChangeAlertDedupeStore dedupeStore = ChangeAlertDedupeStore(_store);

    return AlertPollRunner(
      clock: _clock,
      seenStore: seenStore,
      dedupeStore: dedupeStore,
      notifier: _notifier,
      configured: _configured,
      readSettings: settingsStore.read,
      readCities: () async {
        // 用 `readRecovering`：主键被写空而备份还在时能自己救回来
        // （P1-6 的修复），后台也需要这份自愈能力。
        final List<LocationRecord> records = await cityStore.readRecovering();
        return <Location>[
          for (final LocationRecord r in records) r.location,
        ];
      },
      readCurrentCityId: cityStore.readCurrentId,
      fetchAlerts: _fetchAlerts,
      readLastRunAt: () async {
        final String? raw = await _store.getString(kAlertPollLastRunKey);
        if (raw == null || raw.isEmpty) return null;
        return int.tryParse(raw.trim());
      },
      writeLastRunAt: (int epoch) =>
          _store.setString(kAlertPollLastRunKey, '$epoch'),
    );
  }

  /// 拉预警：任何失败都返回 null（后台不允许异常冒泡）。
  Future<List<WeatherAlert>?> _fetchAlerts(Location city) async {
    final QWeatherApi? client = await _client();
    if (client == null) return null;
    try {
      final result = await client.fetchAlerts(GeoPoint(city.lat, city.lon));
      return result.valueOrNull;
    } catch (_) {
      return null;
    }
  }

  /// 后台的和风客户端（懒建 + 缓存一次）。
  ///
  /// 与前台 `ProviderFactory.qweatherApi` 的唯一差别是**身份来源**：
  /// 后台读 `AppIdentityCache`（主 isolate 落下的包名 + 证书指纹），
  /// 而不是走 MethodChannel —— 后台 isolate 没有 MainActivity，
  /// `invokeMethod` 必然拿不到值。
  Future<QWeatherApi?> _client() async {
    if (_clientBuilt) return _cachedClient;
    _clientBuilt = true;
    if (api != null) return _cachedClient = api;
    if (!QWeatherConfig.isConfigured) return _cachedClient = null;
    final AppIdentity identity = await _guardIdentity();
    return _cachedClient = QWeatherApi(
      host: QWeatherConfig.host,
      apiKey: QWeatherConfig.apiKey,
      proxyBase: QWeatherConfig.usesProxy ? QWeatherConfig.proxyBase : null,
      appIdentity: identity,
    );
  }

  bool _clientBuilt = false;
  QWeatherApi? _cachedClient;

  /// 读身份缓存；任何异常都退回空身份（宁可少两个头，也别让整轮失败）。
  Future<AppIdentity> _guardIdentity() async {
    try {
      return await AppIdentityCache(_store).read();
    } catch (_) {
      return const AppIdentity.empty();
    }
  }
}

/// 生产用的后台通知出口：包一层 `NotificationService`。
///
/// 直接复用前台的 `FlutterLocalNotifier`，好处是：
/// - 渠道（`change_alerts`）、图标、importance 与前台完全一致，不会被系统
///   当成两个不同来源而重复提示；
/// - id 段同一套（2001–2990），后台弹过的不会和前台排的闹钟互相覆盖。
class _BackgroundNotifier implements AlertNotificationSink {
  _BackgroundNotifier({NotificationService? service})
    : _service = service ?? FlutterLocalNotifier();

  final NotificationService _service;

  @override
  Future<void> showWeatherAlert(WeatherAlert alert, {required String cityId}) async {
    await _service.init();
    await _service.showImmediate(
      alertPollChange(alert, cityId: cityId),
    );
  }
}

/// 记录一次后台轮询结果（只在 debug 下输出，release 包不写任何日志）。
void logAlertPoll(AlertPollRunResult result) {
  if (!kDebugMode) return;
  debugPrint('[S-6] $result');
}
