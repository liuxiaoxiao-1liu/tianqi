import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/notifications/change_alert_store.dart';
import '../data/notifications/notification_service.dart';
import '../domain/models/air_quality.dart';
import '../domain/models/forecast_data.dart';
import '../domain/models/minutely_point.dart';
import '../domain/models/settings.dart';
import '../domain/models/weather_alert.dart';
import '../domain/notifications/change_alert_policy.dart';
import '../domain/notifications/change_alert_schedule.dart';
import '../domain/policy/s02_detect_changes.dart';
import '../domain/policy/s02_weather_change.dart';
import 'providers.dart';
import 'weather_notifier.dart';

/// 突变提醒失败的原因（文案由 UI 层映射，保持 state 不依赖 ui）。
enum ChangeAlertError {
  /// 系统未授予通知权限。
  permissionDenied,

  /// 平台排程报错（渠道/权限/系统限制）。
  schedulingFailed,
}

/// 突变提醒的界面状态（S-3）。
class ChangeAlertState {
  const ChangeAlertState({
    this.lastEvaluatedAt,
    this.scheduledCount = 0,
    this.changes = const <WeatherChange>[],
    this.lastError,
    this.isDisabled = false,
  });

  /// 最近一次判定的时刻（epoch 秒）；从未跑过为 null。
  final int? lastEvaluatedAt;

  /// 最近一次真正排进去的条数（去重后的新增）。
  final int scheduledCount;

  /// 最近一次判出的、值得通知的突变（供 UI 展示「接下来会提醒什么」）。
  final List<WeatherChange> changes;

  /// 最近一次失败原因；成功后清空。
  final ChangeAlertError? lastError;

  /// 用户是否关掉了总开关（关时本层只做清理，不判定）。
  final bool isDisabled;

  ChangeAlertState copyWith({
    int? lastEvaluatedAt,
    int? scheduledCount,
    List<WeatherChange>? changes,
    ChangeAlertError? lastError,
    bool? isDisabled,
    bool clearError = false,
  }) => ChangeAlertState(
    lastEvaluatedAt: lastEvaluatedAt ?? this.lastEvaluatedAt,
    scheduledCount: scheduledCount ?? this.scheduledCount,
    changes: changes ?? this.changes,
    lastError: clearError ? null : (lastError ?? this.lastError),
    isDisabled: isDisabled ?? this.isDisabled,
  );

  @override
  bool operator ==(Object other) =>
      other is ChangeAlertState &&
      other.lastEvaluatedAt == lastEvaluatedAt &&
      other.scheduledCount == scheduledCount &&
      other.lastError == lastError &&
      other.isDisabled == isDisabled &&
      _sameChanges(other.changes, changes);

  static bool _sameChanges(List<WeatherChange> a, List<WeatherChange> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    lastEvaluatedAt,
    scheduledCount,
    lastError,
    isDisabled,
    Object.hashAll(changes),
  );
}

/// 突变提醒的状态编排（S-3）。
///
/// 职责：
/// - 天气刷新成功 → 用**已在快照里的数据**跑 [detectWeatherChanges]（不联网）；
/// - 按设置过滤（总开关 / 分类型关闭 / 敏感度由判定层消费）；
/// - 去重：同一 `dedupeKey` 24 小时内只排一次（`ChangeAlertDedupeStore`）；
/// - 把结果交给 [NotificationService.scheduleChangeAlerts] 预排系统闹钟。
///
/// 为什么把「文案」和「排程计划」都放在 domain 的纯函数里：
/// data 层不能 import ui（E-08），而 id 分配、提前量、丢弃规则又是**必须被
/// 单测锁死**的东西，所以拆成 `domain/notifications/` 下的纯函数，
/// 这里只做编排与持久化。
///
/// 幂等性：重复调用不会重复排程（去重键），也不会重复弹通知。
class ChangeAlertNotifier extends Notifier<ChangeAlertState> {
  bool _disposed = false;

  @override
  ChangeAlertState build() {
    ref.onDispose(() => _disposed = true);
    return const ChangeAlertState();
  }

  ChangeAlertDedupeStore get _store =>
      ChangeAlertDedupeStore(ref.read(keyValueStoreProvider));

  NotificationService get _service => ref.read(notificationServiceProvider);

  /// 天气状态变化时的入口（由 app 壳的 `ref.listen` 驱动）。
  ///
  /// 只读 `page.data`：那是已经落盘的快照分区，不会触发额外请求，
  /// 也不会初始化隐私同意之前的任何 IO。
  Future<void> onWeatherUpdated(WeatherState weather) async {
    final PageData? data = weather.page.data;
    await evaluate(
      forecast: data?.forecast?.data,
      minutely: data?.minutely?.data,
      aqi: data?.aqi?.data,
      aqiTrend: data?.aqiTrend?.data,
      alerts: data?.alerts?.data,
    );
  }

  /// 判定 + 排程（纯输入，便于单测直接调用）。
  ///
  /// [now] 缺省取 `clockProvider`（domain 层禁止 `DateTime.now()`，state 层注入）。
  Future<void> evaluate({
    ForecastData? forecast,
    List<MinutelyPoint>? minutely,
    AirQuality? aqi,
    List<AqiHourPoint>? aqiTrend,
    List<WeatherAlert>? alerts,
    int? now,
  }) async {
    final int at = now ?? ref.read(clockProvider).now();
    final AppSettings settings = ref.read(settingsProvider);

    // 总开关关闭：清掉已排的突变提醒并忘掉去重记录（再打开时能立刻重新提醒）。
    if (!settings.changeAlertsEnabled) {
      await _cancelAndForget(at);
      _set(
        state.copyWith(
          lastEvaluatedAt: at,
          scheduledCount: 0,
          changes: const <WeatherChange>[],
          isDisabled: true,
          clearError: true,
        ),
      );
      return;
    }

    // 1. 判定（纯函数，不联网、不读时钟）。
    final List<WeatherChange> detected = detectWeatherChanges(
      now: at,
      forecast: forecast,
      minutely: minutely,
      aqi: aqi,
      aqiTrend: aqiTrend,
      alerts: alerts,
      sensitivity: settings.alertSensitivity,
      disabledKinds: settings.disabledChangeKinds,
    );

    // 2. 打扰策略：info 级不发系统通知（不点亮通知栏）。
    final List<WeatherChange> worth = notifiableChanges(detected);

    // 3. 去重：24h 内提醒过的同一 dedupeKey 不再排。
    final ChangeAlertDedupeStore store = _store;
    final Map<String, int> notified = await store.read(now: at);
    final List<WeatherChange> fresh = <WeatherChange>[
      for (final WeatherChange c in worth)
        if (!notified.containsKey(c.effectiveDedupeKey)) c,
    ];

    // 顺手清理过期记录：只读不写的话记录会一直变老却不会消失。
    await store.prune(now: at);

    // 4. 先出计划，再决定要不要真排。
    //
    // 这一步很关键：`planChangeAlerts` 会丢掉「提醒时刻已过」的突变。
    // 如果直接用 fresh 的条数去记去重，这些**已经来不及**的突变会被
    // 误标成「已提醒」，导致同一场雨在真正变紧急时再也不提醒。
    final List<ChangeAlertPlan> plans = planChangeAlerts(fresh, now: at);
    final List<WeatherChange> actionable = <WeatherChange>[
      for (final ChangeAlertPlan p in plans) p.change,
    ];

    if (actionable.isEmpty) {
      _set(
        state.copyWith(
          lastEvaluatedAt: at,
          scheduledCount: 0,
          changes: worth,
          isDisabled: false,
          clearError: true,
        ),
      );
      return;
    }

    // 5. 预排（data 层按 domain 的计划执行；重复 id 会覆盖而不是堆叠）。
    try {
      await _service.init();
      await _service.scheduleChangeAlerts(
        actionable,
        now: at,
        tzName: _currentTzName(),
      );
      // 只有排成功才记去重：失败时下次刷新还能重试。
      await store.mark(
        actionable.map((WeatherChange c) => c.effectiveDedupeKey),
        now: at,
      );
      _set(
        state.copyWith(
          lastEvaluatedAt: at,
          scheduledCount: actionable.length,
          changes: worth,
          isDisabled: false,
          clearError: true,
        ),
      );
    } catch (_) {
      // 排程失败不打扰主流程（权限/系统限制由用户可见的通知行为体现）。
      _set(
        state.copyWith(
          lastEvaluatedAt: at,
          scheduledCount: 0,
          changes: worth,
          isDisabled: false,
          lastError: ChangeAlertError.schedulingFailed,
        ),
      );
    }
  }

  /// 立即弹一条（调试/手动触发用；正常由 [evaluate] 内部走 scheduleChangeAlerts）。
  Future<bool> showImmediate(WeatherChange change) async {
    try {
      await _service.init();
      await _service.showImmediate(change);
      return true;
    } catch (_) {
      _set(state.copyWith(lastError: ChangeAlertError.schedulingFailed));
      return false;
    }
  }

  /// 清掉所有已排的突变提醒与去重记录（用户关总开关时调用）。
  Future<void> cancelAll() async =>
      _cancelAndForget(ref.read(clockProvider).now());

  Future<void> _cancelAndForget(int now) async {
    try {
      await _service.cancelChangeAlerts();
    } catch (_) {
      // 取消失败不阻塞用户关开关；残留的排程会自然过期。
    }
    try {
      await _store.clear();
    } catch (_) {
      // 存储异常同样不阻塞主流程。
    }
  }

  String _currentTzName() {
    final String? tz = ref.read(cityListProvider).current?.tz;
    if (tz == null || tz.isEmpty) return kFallbackTimeZone;
    return tz;
  }

  void _set(ChangeAlertState next) {
    if (_disposed) return;
    state = next;
  }
}

/// 供 UI 读取的突变提醒状态。
final changeAlertProvider =
    NotifierProvider<ChangeAlertNotifier, ChangeAlertState>(
      ChangeAlertNotifier.new,
    );

/// 只给测试/诊断使用的「排程计划」视图（不落任何状态）。
///
/// UI 若要展示「接下来会提醒什么」，用它把判定结果转成计划即可。
List<ChangeAlertPlan> previewChangeAlerts(
  Iterable<WeatherChange> changes, {
  required int now,
}) => planChangeAlerts(changes, now: now);
