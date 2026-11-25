import '../../core/clock.dart';
import '../../domain/models/location.dart';
import '../../domain/models/settings.dart';
import '../../domain/models/weather_alert.dart';
import '../../domain/notifications/alert_poll.dart';
import '../notifications/change_alert_store.dart';
import 'alert_poll_seen_store.dart';

/// 一次后台轮询的结局（枚举而不是 bool：便于日志/真机排查「为什么没响」）。
enum AlertPollRunKind {
  /// 总开关或「灾害预警」分类被用户关闭：不联网、不发通知。
  skippedDisabled,

  /// 距离上次成功轮询太近（WorkManager 补跑）：跳过，省一次请求。
  skippedThrottled,

  /// 没有任何可用城市（城市列表为空且没有默认城市）。
  skippedNoCity,

  /// 数据源未配置（未注入 QWEATHER_HOST/KEY）：静默跳过。
  skippedUnconfigured,

  /// 拉取失败（离线/超时/401/JSON 异常）：静默吞掉，**不**记节流时间，
  /// 这样下次唤醒会立刻重试。
  fetchFailed,

  /// 拉到了，但没有新的、值得打扰的预警。
  nothingNew,

  /// 发出了通知。
  notified,
}

/// 一次轮询的结果（只给调用方/日志看，不落盘）。
class AlertPollRunResult {
  const AlertPollRunResult({
    required this.kind,
    this.cityId,
    this.notifiedCount = 0,
    this.failedCount = 0,
    this.newIdCount = 0,
  });

  final AlertPollRunKind kind;
  final String? cityId;

  /// 真正弹出来的通知条数。
  final int notifiedCount;

  /// 弹失败（平台通道异常）的条数；这些不会记入 seenIds，下次会重试。
  final int failedCount;

  /// 本次新登记进 seenIds 的预警条数（含不值得通知的）。
  final int newIdCount;

  bool get didNotify => notifiedCount > 0;

  @override
  String toString() =>
      'AlertPollRunResult(${kind.name}, city=$cityId, '
      'notified=$notifiedCount, failed=$failedCount, newIds=$newIdCount)';
}

/// 后台通知出口（窄接口，只暴露需要的那一个动作）。
///
/// 生产实现包一层 `NotificationService`；测试直接记调用，
/// 完全不碰平台通道。这样 data 层不必在测试里 import 插件。
abstract class AlertNotificationSink {
  /// 立即弹一条预警通知。抛异常表示投递失败（调用方据此决定是否重试）。
  Future<void> showWeatherAlert(WeatherAlert alert, {required String cityId});
}

/// 后台轮询的编排器（**纯编排**，所有 IO 都从构造函数注入）。
///
/// 为什么不在回调里直接写这一坨：workmanager 的回调只能靠真机验证，
/// 而这里的每一步（开关、节流、选城市、比对、写账本、失败重试）都值得
/// 有测试。把平台那一次调用隔离在 `workmanager_alerts_poll.dart`，
/// 这个类就变成了「输入 → 输出」的普通对象。
///
/// **任何一步抛异常都不会往外冒**：`run()` 只返回 [AlertPollRunResult]。
/// 后台任务的铁律是「失败就当没发生，下次再来」，弹错误框/崩溃会让
/// WorkManager 把任务标记为失败甚至降低以后的调度频率。
class AlertPollRunner {
  AlertPollRunner({
    required this.clock,
    required this.seenStore,
    required this.dedupeStore,
    required this.notifier,
    required this.readSettings,
    required this.readCities,
    required this.readCurrentCityId,
    required this.fetchAlerts,
    required this.readLastRunAt,
    required this.writeLastRunAt,
    this.configured = true,
  });

  final Clock clock;
  final AlertPollSeenStore seenStore;

  /// 前台去重账本（`changeAlerts:notified`）。
  ///
  /// 两个方向都要同步：
  /// - 读：前台刚提醒过的 `alert:<id>`，后台不再弹；
  /// - 写：后台弹过的，前台不再弹。
  final ChangeAlertDedupeStore dedupeStore;

  final AlertNotificationSink notifier;

  /// 读设置（`settings` 键，损坏时返回默认值）。
  final Future<AppSettings> Function() readSettings;

  /// 读城市列表。
  final Future<List<Location>> Function() readCities;

  /// 读「当前城市 id」。
  final Future<String?> Function() readCurrentCityId;

  /// 拉某个坐标的预警；失败返回 null（**不要抛**，抛了也会被吞）。
  final Future<List<WeatherAlert>?> Function(Location city) fetchAlerts;

  final Future<int?> Function() readLastRunAt;
  final Future<void> Function(int epoch) writeLastRunAt;

  /// 数据源是否已配置。未配置时直接跳过，不白跑一次 HTTP。
  final bool configured;

  Future<AlertPollRunResult> run() async {
    final int now = clock.now();

    // 1. 开关：总开关 + 分类型开关，任一关闭都不该联网。
    //    先读设置再读城市：用户关了提醒时，连城市列表都不必碰。
    final AppSettings settings = await _guard(
      readSettings,
      const AppSettings(),
    );
    if (!shouldPollOfficialAlerts(settings)) {
      return const AlertPollRunResult(kind: AlertPollRunKind.skippedDisabled);
    }

    if (!configured) {
      return const AlertPollRunResult(
        kind: AlertPollRunKind.skippedUnconfigured,
      );
    }

    // 2. 节流：WorkManager 会因开机/重启/补跑而连续唤醒，20 分钟内不重复请求。
    final int? lastRunAt = await _guard(readLastRunAt, null);
    if (shouldSkipAlertPoll(lastRunAt: lastRunAt, now: now)) {
      return const AlertPollRunResult(kind: AlertPollRunKind.skippedThrottled);
    }

    // 3. 选城市：当前城市 → 列表第一个 → 设置里的默认城市。
    final List<Location> cities = await _guard(
      readCities,
      const <Location>[],
    );
    final String? currentId = await _guard(readCurrentCityId, null);
    final Location? city = pickAlertPollLocation(
      cities: cities,
      currentId: currentId,
      home: settings.home,
    );
    if (city == null) {
      return const AlertPollRunResult(kind: AlertPollRunKind.skippedNoCity);
    }

    // 4. 拉预警。失败**不**写节流时间：下次唤醒立刻重试，而不是干等一小时。
    final List<WeatherAlert>? alerts = await _guard(
      () => fetchAlerts(city),
      null,
    );
    if (alerts == null) {
      return AlertPollRunResult(
        kind: AlertPollRunKind.fetchFailed,
        cityId: city.id,
      );
    }

    // 5. 比对：seenIds（后台自己的） + 前台已提醒过的 dedupeKey。
    final Map<String, int> seen = await _guard(
      () => seenStore.read(now: now),
      <String, int>{},
    );
    final Map<String, int> notified = await _guard(
      () => dedupeStore.read(now: now),
      <String, int>{},
    );
    final AlertPollOutcome outcome = reconcileSeenAlerts(
      alerts: alerts,
      seen: seen,
      now: now,
      suppressedIds: notified.keys.toSet(),
    );

    // 6. 逐条投递：一条失败不能带走其余，也不能被记成「已提醒」。
    var notifiedCount = 0;
    final Set<String> failedIds = <String>{};
    for (final WeatherAlert alert in outcome.fresh) {
      try {
        await notifier.showWeatherAlert(alert, cityId: city.id);
        notifiedCount++;
      } catch (_) {
        failedIds.add(alert.id.trim());
      }
    }

    // 7. 落盘：失败的那几条从 seenIds 里摘掉，下一轮重试；
    //    成功的同步写进前台去重账本，避免用户打开应用又被弹一遍。
    final Map<String, int> nextSeen = <String, int>{...outcome.nextSeen}
      ..removeWhere((String id, _) => failedIds.contains(id));
    await _guardVoid(() => seenStore.write(nextSeen, now: now));
    final List<String> deliveredKeys = <String>[
      for (final WeatherAlert alert in outcome.fresh)
        if (!failedIds.contains(alert.id.trim())) alertDedupeKey(alert),
    ];
    if (deliveredKeys.isNotEmpty) {
      await _guardVoid(() => dedupeStore.mark(deliveredKeys, now: now));
    }

    // 8. 只有真正跑完（拿到了数据）才记节流时间。
    await _guardVoid(() => writeLastRunAt(now));

    return AlertPollRunResult(
      kind: outcome.hasFresh && notifiedCount > 0
          ? AlertPollRunKind.notified
          : AlertPollRunKind.nothingNew,
      cityId: city.id,
      notifiedCount: notifiedCount,
      failedCount: failedIds.length,
      newIdCount: outcome.newIdCount,
    );
  }

  /// 取值；抛异常时返回兜底值（后台任务不允许异常冒泡）。
  static Future<T> _guard<T>(Future<T> Function() action, T fallback) async {
    try {
      return await action();
    } catch (_) {
      return fallback;
    }
  }

  /// 执行副作用；异常吞掉。
  static Future<void> _guardVoid(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {
      // 存储写失败不阻塞本轮：账本最坏是「重复提醒一次」，比崩掉强。
    }
  }
}
