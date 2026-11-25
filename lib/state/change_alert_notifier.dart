import 'dart:async';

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
    this.hasPermission = true,
  });

  /// 最近一次判定的时刻（epoch 秒）；从未跑过为 null。
  final int? lastEvaluatedAt;

  /// 最近一次排进系统的条数（新排 + 重排）。
  final int scheduledCount;

  /// 最近一次判出的、值得通知的突变（供 UI 展示「接下来会提醒什么」）。
  ///
  /// 注意：**不含 info 级**（它们在策略层就被丢弃了，不会打扰用户）。
  final List<WeatherChange> changes;

  /// 最近一次失败原因；成功后清空。
  ///
  /// [ChangeAlertError.permissionDenied] 是「总开关开着但系统没授权」的
  /// 静默失效场景：设置页应当据此显示一行提示。
  final ChangeAlertError? lastError;

  /// 用户是否关掉了总开关（关时本层只做清理，不判定）。
  final bool isDisabled;

  /// 系统通知权限是否已授予（用于 UI 区分「关了」与「开着但没权限」）。
  final bool hasPermission;

  ChangeAlertState copyWith({
    int? lastEvaluatedAt,
    int? scheduledCount,
    List<WeatherChange>? changes,
    ChangeAlertError? lastError,
    bool? isDisabled,
    bool? hasPermission,
    bool clearError = false,
  }) => ChangeAlertState(
    lastEvaluatedAt: lastEvaluatedAt ?? this.lastEvaluatedAt,
    scheduledCount: scheduledCount ?? this.scheduledCount,
    changes: changes ?? this.changes,
    lastError: clearError ? null : (lastError ?? this.lastError),
    isDisabled: isDisabled ?? this.isDisabled,
    hasPermission: hasPermission ?? this.hasPermission,
  );

  @override
  bool operator ==(Object other) =>
      other is ChangeAlertState &&
      other.lastEvaluatedAt == lastEvaluatedAt &&
      other.scheduledCount == scheduledCount &&
      other.lastError == lastError &&
      other.isDisabled == isDisabled &&
      other.hasPermission == hasPermission &&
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
    hasPermission,
    Object.hashAll(changes),
  );
}

/// 突变提醒的状态编排（S-3）。
///
/// 职责：
/// - 天气刷新成功 → 用**已在快照里的数据**跑 [detectWeatherChanges]（不联网）；
/// - 按设置过滤（总开关 / 分类型关闭 / 敏感度由判定层消费）；
/// - 把结果与**已排账本**对账：该撤的撤、该排的排、没变的不动；
/// - 把对账结果交给 [NotificationService] 落地，并回写账本。
///
/// 为什么是「对账」而不是「全取消再全排」：
/// - 全取消再全排会在两次平台调用之间留下空窗（正好到点的闹钟会丢）；
/// - 而且数据没变时每次都动系统闹钟纯属浪费，还容易被系统限流。
///
/// 幂等性：同一份数据反复 evaluate，第二次起对账结果是 noop，
/// 不会重复排程、也不会重复弹通知。
class ChangeAlertNotifier extends Notifier<ChangeAlertState> {
  bool _disposed = false;

  /// 串行化的互斥：并发 evaluate（刷新 + 设置变化撞在一起）会读同一份账本、
  /// 互相覆盖对方刚写的条目。用一条 Future 链把它们排队执行。
  Future<void> _queue = Future<void>.value();

  @override
  ChangeAlertState build() {
    ref.onDispose(() => _disposed = true);
    return const ChangeAlertState();
  }

  ChangeAlertBookStore get _bookStore =>
      ChangeAlertBookStore(ref.read(keyValueStoreProvider));

  ChangeAlertDedupeStore get _dedupeStore =>
      ChangeAlertDedupeStore(ref.read(keyValueStoreProvider));

  NotificationService get _service => ref.read(notificationServiceProvider);

  /// 天气状态变化时的入口（由 app 壳的 `ref.listen` 驱动）。
  ///
  /// 只读 `page.data`：那是已经落盘的快照分区，不会触发额外请求，
  /// 也不会初始化隐私同意之前的任何 IO。
  Future<void> onWeatherUpdated(WeatherState weather) {
    final PageData? data = weather.page.data;
    return evaluate(
      forecast: data?.forecast?.data,
      minutely: data?.minutely?.data,
      aqi: data?.aqi?.data,
      aqiTrend: data?.aqiTrend?.data,
      alerts: data?.alerts?.data,
      cityId: _currentCityId(),
    );
  }

  /// 判定 + 对账 + 排程（纯输入，便于单测直接调用）。
  ///
  /// [now] 缺省取 `clockProvider`（domain 层禁止 `DateTime.now()`，state 层注入）。
  /// 返回的 Future 在整轮（含排队等待）完成后才 resolve，便于测试等待。
  Future<void> evaluate({
    ForecastData? forecast,
    List<MinutelyPoint>? minutely,
    AirQuality? aqi,
    List<AqiHourPoint>? aqiTrend,
    List<WeatherAlert>? alerts,
    int? now,
    String? cityId,
  }) {
    final int at = now ?? ref.read(clockProvider).now();
    // 串成一条链：上一轮完全结束后才开始下一轮。
    //
    // 结尾的 catchError 是双保险：`_evaluateOnce` 内部已经吞掉了平台异常，
    // 这里再兜住存储/判定等意外，保证 ① 链不会断（断一次之后所有刷新都不再
    // 排程）② 调用方拿到的是已处理的 Future，`unawaited` 时不会冒出
    // 未捕获的异步错误。账本写失败会自愈：下一轮对账会按同样的 id 重排或重撤。
    final Future<void> next = _queue
        .then(
          (_) => _evaluateOnce(
            at: at,
            forecast: forecast,
            minutely: minutely,
            aqi: aqi,
            aqiTrend: aqiTrend,
            alerts: alerts,
            cityId: cityId ?? _currentCityId(),
          ),
        )
        .catchError((Object _) {});
    _queue = next;
    return next;
  }

  Future<void> _evaluateOnce({
    required int at,
    required String cityId,
    ForecastData? forecast,
    List<MinutelyPoint>? minutely,
    AirQuality? aqi,
    List<AqiHourPoint>? aqiTrend,
    List<WeatherAlert>? alerts,
  }) async {
    final AppSettings settings = ref.read(settingsProvider);

    // 总开关关闭：清掉已排的突变提醒、账本与去重记录（再打开时能立刻重新提醒）。
    if (!settings.changeAlertsEnabled) {
      await _cancelAndForget();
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

    // 1. 权限：默认开着但系统没授权时，排程会静默成功却永远不展示。
    //    这里先查一次，把「开着但收不到」变成用户可见的错误。
    final bool granted = await _safeHasPermission();
    if (!granted) {
      _set(
        state.copyWith(
          lastEvaluatedAt: at,
          scheduledCount: 0,
          changes: const <WeatherChange>[],
          isDisabled: false,
          hasPermission: false,
          lastError: ChangeAlertError.permissionDenied,
        ),
      );
      return;
    }

    // 2. 判定（纯函数，不联网、不读时钟）。
    final List<WeatherChange> detected = detectWeatherChanges(
      now: at,
      forecast: forecast,
      minutely: minutely,
      aqi: aqi,
      aqiTrend: aqiTrend,
      alerts: alerts,
      sensitivity: settings.alertSensitivity,
      disabledKinds: settings.disabledChangeKinds,
      cityId: cityId,
    );

    // 3. 打扰策略：info 级直接丢弃（不发通知，也不进 state）。
    final List<WeatherChange> worth = notifiableChanges(detected);

    // 4. 官方预警走「同一条预警只提醒一次」的强去重；其余靠账本按事件键去重。
    final ChangeAlertDedupeStore dedupe = _dedupeStore;
    final Map<String, int> notified = await dedupe.read(now: at);
    final List<WeatherChange> candidate = <WeatherChange>[
      for (final WeatherChange c in worth)
        if (!notified.containsKey(c.effectiveDedupeKey)) c,
    ];
    // 顺手清理过期记录：只读不写的话记录会一直变老却不会消失。
    await dedupe.prune(now: at);

    // 5. 读账本 → 出期望计划 → 对账。
    final ChangeAlertBookStore bookStore = _bookStore;
    final ChangeAlertBook book = await bookStore.read(now: at);
    final List<ChangeAlertPlan> desired = planChangeAlerts(
      candidate,
      now: at,
      book: book,
    );
    final ChangeAlertReconcile reconcile = reconcileChangeAlerts(
      desired: desired,
      book: book,
    );

    // 没有任何动作：只更新可见状态，不碰平台通道。
    if (reconcile.isNoop) {
      await bookStore.write(reconcile.nextBook);
      _set(
        state.copyWith(
          lastEvaluatedAt: at,
          scheduledCount: 0,
          changes: worth,
          isDisabled: false,
          hasPermission: true,
          clearError: true,
        ),
      );
      return;
    }

    var scheduled = 0;
    ChangeAlertError? error;
    try {
      await _service.init();

      // 6a. 先撤：把本次不再需要的事件从系统里删掉。
      //     类型被关掉、预报改口、事件过期，都靠这一步才真的不会响。
      if (reconcile.toCancel.isNotEmpty) {
        await _service.cancelChangeAlerts(
          reconcile.toCancel.map((ChangeAlertBookEntry e) => e.id),
        );
      }

      // 6b. 再排：新排 + 重排（同一 id 覆盖，不会堆两条）。
      Set<int> okIds = const <int>{};
      if (reconcile.toSchedule.isNotEmpty) {
        okIds = await _service.scheduleChangePlans(
          reconcile.toSchedule,
          now: at,
          tzName: _currentTzName(),
        );
        scheduled = okIds.length;
        if (okIds.length < reconcile.toSchedule.length) {
          // 部分失败：账本要如实反映「哪些真的排上了」，否则失败的会被
          // 误记成已排而永远不重试。
          error = ChangeAlertError.schedulingFailed;
        }
      }

      // 7. 回写账本：撤销的条目不写；排成功的写新值，失败的保留旧值
      //    （下次刷新会再试一次）。
      final Map<String, ChangeAlertBookEntry> next =
          <String, ChangeAlertBookEntry>{};
      for (final ChangeAlertBookEntry entry in reconcile.nextBook.entries.values) {
        final bool wasScheduled =
            reconcile.toSchedule.any((ChangeAlertPlan p) => p.id == entry.id);
        if (wasScheduled && !okIds.contains(entry.id)) continue;
        next[entry.eventKey] = entry;
      }
      // 撤销成功的事件不再留在账本里。
      final Set<String> cancelling = reconcile.toCancel
          .map((ChangeAlertBookEntry e) => e.eventKey)
          .toSet();
      next.removeWhere((String key, _) => cancelling.contains(key));
      await bookStore.write(ChangeAlertBook(next));

      // 8. 只有官方预警这类「一次性公告」才记去重（它们的身份是 alert id）。
      final List<String> oneShot = <String>[
        for (final ChangeAlertPlan plan in reconcile.toSchedule)
          if (plan.change.dedupeKey != null) plan.change.dedupeKey!,
      ];
      if (oneShot.isNotEmpty) await dedupe.mark(oneShot, now: at);

      _set(
        state.copyWith(
          lastEvaluatedAt: at,
          scheduledCount: scheduled,
          changes: worth,
          isDisabled: false,
          hasPermission: true,
          lastError: error,
          clearError: error == null,
        ),
      );
    } catch (_) {
      // 平台异常不打扰主流程（权限/系统限制由用户可见的通知行为体现）。
      _set(
        state.copyWith(
          lastEvaluatedAt: at,
          scheduledCount: scheduled,
          changes: worth,
          isDisabled: false,
          hasPermission: true,
          lastError: ChangeAlertError.schedulingFailed,
        ),
      );
    }
  }

  /// 用户把总开关从关拨到开时调用：申请一次权限。
  ///
  /// 返回 true 表示可以继续（已授权），false 表示被拒——调用方（设置页）
  /// 应据此把开关回滚并提示。不在这里回滚设置：settings 由 UI/设置层持有。
  /// 本进程内是否已经申请过（避免设置页与 app 壳兜底路径各弹一次系统框）。
  ///
  /// 不能用 `state.hasPermission` 做守卫：它默认 true 是「乐观假设」，
  /// 用它当守卫会让**首次**申请直接被挡掉，用户永远看不到权限框。
  bool _permissionRequested = false;

  Future<bool> requestPermissionForChangeAlerts() async {
    if (_permissionRequested) {
      // 已经问过一次：不重复弹框，直接回报当前已知的授权状态。
      return _safeHasPermission();
    }
    _permissionRequested = true;

    final bool granted = await _service.requestPermission();
    _set(state.copyWith(hasPermission: granted, clearError: granted));
    if (!granted) {
      _set(state.copyWith(lastError: ChangeAlertError.permissionDenied));
    }
    return granted;
  }

  /// 立即弹一条（调试/手动触发用；正常由 [evaluate] 内部走计划排程）。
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

  /// 清掉所有已排的突变提醒、账本与去重记录（用户关总开关时调用）。
  Future<void> cancelAll() => _cancelAndForget();

  Future<void> _cancelAndForget() async {
    try {
      await _service.cancelAllChangeAlerts();
    } catch (_) {
      // 取消失败不阻塞用户关开关；残留的排程会自然过期。
    }
    try {
      await _bookStore.clear();
    } catch (_) {
      // 存储异常同样不阻塞主流程。
    }
    try {
      await _dedupeStore.clear();
    } catch (_) {
      // 同上。
    }
  }

  /// 查权限；平台异常按「有权限」处理（不能因为查询失败就整片误报）。
  Future<bool> _safeHasPermission() async {
    try {
      return await _service.hasPermission();
    } catch (_) {
      return true;
    }
  }

  /// 当前城市 id（通知账本与 id 分配的城市维度）。
  ///
  /// 用 `Location.id`（`geo:lat,lon` 或城市 key），而不是 ViewData——
  /// 后者只有展示文案，不含稳定标识。
  String _currentCityId() => ref.read(cityListProvider).current?.id ?? '';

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
