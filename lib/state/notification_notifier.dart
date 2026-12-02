import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/notifications/notification_service.dart';
import '../data/notifications/notification_store.dart';
import '../domain/notifications/daily_summary.dart';
import '../domain/view/view_data.dart';
import 'providers.dart';

/// 每日通知打开失败的原因。
///
/// state 层只暴露「原因」，中文文案由 UI 层映射（`UiStrings.notificationPermissionDenied`），
/// 避免 state → ui 的反向依赖（E-08 分层检查）。
enum NotificationError {
  /// 系统未授予通知权限。
  permissionDenied,
}

/// 每日通知的界面状态：开关、时间、是否已从本地读完、最近一次错误。
class NotificationState {
  const NotificationState({
    this.enabled = false,
    this.hour = NotificationStore.defaultHour,
    this.minute = NotificationStore.defaultMinute,
    this.isLoaded = false,
    this.lastError,
    this.system = NotificationSystemStatus.unknown,
  });

  final bool enabled;

  /// 固定 07:30（需求只要求每天一次，不开放自定义时间）。
  final int hour;
  final int minute;

  /// 本地设置是否已读完；读完之前开关不可点，避免用默认值覆盖已保存的开启状态。
  final bool isLoaded;

  /// 打开失败的原因（例如权限被拒）；成功后清空。
  final NotificationError? lastError;

  /// 系统侧能不能真的弹出来（1.8.0）。
  ///
  /// 与 [lastError] 分工不同：那个是「这次动作失败了」，这个是「现在的系统状态」。
  /// 用户可以在系统设置里随时把渠道关掉——那时开关还亮着、本次也没报错，
  /// 只有这个字段能解释「为什么没收到」。
  final NotificationSystemStatus system;

  /// 需要把「通知被系统拦住了」显示给用户。
  bool get needsSystemAttention => system.needsAttention;

  NotificationState copyWith({
    bool? enabled,
    int? hour,
    int? minute,
    bool? isLoaded,
    NotificationError? lastError,
    NotificationSystemStatus? system,
    bool clearError = false,
  }) => NotificationState(
    enabled: enabled ?? this.enabled,
    hour: hour ?? this.hour,
    minute: minute ?? this.minute,
    isLoaded: isLoaded ?? this.isLoaded,
    lastError: clearError ? null : (lastError ?? this.lastError),
    system: system ?? this.system,
  );

  @override
  bool operator ==(Object other) =>
      other is NotificationState &&
      other.enabled == enabled &&
      other.hour == hour &&
      other.minute == minute &&
      other.isLoaded == isLoaded &&
      other.lastError == lastError &&
      other.system == system;

  @override
  int get hashCode =>
      Object.hash(enabled, hour, minute, isLoaded, lastError, system);
}

/// 每日通知的状态编排（P2-2）。
///
/// 职责：
/// - 从 KeyValueStore 恢复开关/时间（默认关闭、07:30）；
/// - 打开：申请权限 → 拒绝则回滚开关并给出 [NotificationError.permissionDenied]；
///   成功则立刻用当前 `weatherStateProvider.view` 排一次；
/// - 关闭：取消已排的每日通知；
/// - 启动且已开启：重新排一次（进程重建/换设备后恢复；插件自带 boot receiver）；
/// - 天气刷新成功（view 变化）：用最新内容覆盖排程（由 `app.dart` 的 `ref.listen` 驱动）。
///
/// 不直接监听 `weatherNotifier`：天气层的职责保持单一，接线放在 app 壳。
class NotificationNotifier extends Notifier<NotificationState> {
  Future<void>? _loading;
  ViewData? _latestView;
  bool _disposed = false;

  @override
  NotificationState build() {
    ref.onDispose(() => _disposed = true);
    _loading = _restore();
    return const NotificationState();
  }

  NotificationStore get _store =>
      NotificationStore(ref.read(keyValueStoreProvider));

  NotificationService get _service => ref.read(notificationServiceProvider);

  Future<void> _restore() async {
    final DailyNotificationSettings saved = await _store.read();
    _set(
      state.copyWith(
        enabled: saved.enabled,
        hour: saved.hour,
        minute: saved.minute,
        isLoaded: true,
      ),
    );
    if (!saved.enabled) {
      // 开关关着也要查一次系统状态：用户可能是「关了我们的开关」而系统那边
      // 还留着旧渠道的静音设置，下次打开时会立刻失效，提前解释比事后猜好。
      await refreshSystemStatus();
      return;
    }
    // App 启动且已开启 → 重新排一次。此时天气可能还没出首屏，
    // 先用兜底正文，等 view 到达再由 onWeatherUpdated 覆盖。
    await _service.init();
    await _scheduleNow();
    await refreshSystemStatus();
  }

  /// 重读系统侧状态（1.8.0）。
  ///
  /// 调用的时机：启动、回到前台、用户拨开关、设置页进入。
  /// 任何异常都不改变现状（[NotificationSystemStatus.unknown] 视为健康），
  /// 不能因为「查不到」就让用户看到一条错误提示。
  Future<void> refreshSystemStatus() async {
    NotificationSystemStatus status;
    try {
      status = await _service.systemStatus();
    } catch (_) {
      return;
    }
    if (_disposed) return;
    if (state.system == status) return;
    _set(state.copyWith(system: status));
  }

  /// 删掉 1.8.0 之前建的两个旧渠道（一次性）。
  ///
  /// 幂等：渠道不存在时删除是空操作，因此每次启动都调一次也不会怎样；
  /// 之所以还要做，是因为**渠道重要性不可改**——不换 id 就永远改不了
  /// 「不弹横幅」这个行为（详见 `change_alert_schedule.dart` 的常量注释）。
  Future<void> migrateLegacyChannels() async {
    try {
      await _service.init();
      await _service.deleteLegacyChannels();
    } catch (_) {
      // 删不掉最坏是系统设置里多两行旧渠道，不影响新渠道工作。
    }
  }

  /// 打开系统通知设置页；返回 false 表示系统没有这个入口。
  Future<bool> openSystemNotificationSettings() async {
    try {
      return await _service.openSystemNotificationSettings();
    } catch (_) {
      return false;
    }
  }

  Future<void> _ensureLoaded() async {
    if (state.isLoaded) return;
    await (_loading ??= _restore());
  }

  /// 开关切换。返回 true 表示已生效；false 表示权限被拒（开关已回滚）。
  Future<bool> setEnabled(bool value) async {
    await _ensureLoaded();
    if (value == state.enabled) {
      if (value) await _scheduleNow();
      return true;
    }

    if (!value) {
      _set(state.copyWith(enabled: false, clearError: true));
      await _save();
      try {
        await _service.cancelDaily();
      } catch (_) {
        // 取消失败不阻塞用户关开关；下次启动/再打开会覆盖排程。
      }
      return true;
    }

    // 先乐观打开，让开关立即响应；被拒再回滚（需求：拒绝时回滚开关）。
    _set(state.copyWith(enabled: true, clearError: true));
    try {
      await _service.init();
    } catch (_) {
      _set(state.copyWith(enabled: false));
      await _save();
      return false;
    }

    final bool granted = await _service.requestPermission();
    if (!granted) {
      _set(
        state.copyWith(
          enabled: false,
          lastError: NotificationError.permissionDenied,
        ),
      );
      await _save();
      return false;
    }

    await _save();
    // 需求：打开成功后立刻用「当前」主屏数据排一次（而不是等下一次刷新）。
    _latestView = ref.read(weatherStateProvider).view;
    await _scheduleNow();
    return true;
  }

  /// 天气刷新成功（`weatherStateProvider.view` 变化）时调用：开关开启才更新内容。
  Future<void> onWeatherUpdated(ViewData? view) async {
    if (view == null) return;
    await _ensureLoaded();
    if (!state.enabled) return;
    _latestView = view;
    await _scheduleNow();
  }

  Future<void> _save() => _store.write(
    DailyNotificationSettings(
      enabled: state.enabled,
      hour: state.hour,
      minute: state.minute,
    ),
  );

  Future<void> _scheduleNow() async {
    // 只用已经拿到的 view（启动恢复时可能还没有，先排兜底正文，
    // 等天气刷新成功后由 onWeatherUpdated 覆盖）。这里不主动 read
    // weatherStateProvider：那会在隐私同意之前初始化天气层。
    final ViewData? view = _latestView;
    final DailySummary summary = _summary(view);
    final String tzName = _currentTzName();
    try {
      await _service.scheduleDaily(
        hour: state.hour,
        minute: state.minute,
        title: summary.title,
        body: summary.body,
        tzName: tzName,
      );
    } catch (_) {
      // 本地排程失败不打扰主流程（权限/系统限制由用户可见的通知行为体现）。
    }
  }

  /// 主屏 ViewData → 通知文案；没有数据时走中性兜底（不含坐标）。
  DailySummary _summary(ViewData? view) {
    if (view == null) {
      return buildDailySummary(
        cityName: '',
        tempLabel: '',
        conditionLabel: '',
        highLowLabel: '',
      );
    }
    return buildDailySummary(
      cityName: view.cityName,
      tempLabel: view.tempLabel,
      conditionLabel: view.conditionLabel,
      highLowLabel: view.highLowLabel,
    );
  }

  String _currentTzName() {
    final String? tz = ref.read(cityListProvider).current?.tz;
    if (tz == null || tz.isEmpty) return kFallbackTimeZone;
    return tz;
  }

  void _set(NotificationState next) {
    if (_disposed) return;
    state = next;
  }
}
