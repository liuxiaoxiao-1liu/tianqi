import 'dart:async';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../../domain/notifications/change_alert_schedule.dart';
import '../../domain/notifications/change_message.dart';
import '../../domain/notifications/notification_tap.dart';
import '../../domain/policy/s02_weather_change.dart';
import 'notification_service.dart';

/// 生产实现：`flutter_local_notifications` 的本地通知（P2-2 每日 + S-3 突变）。
///
/// 方案边界（见 `docs/12-专题-通知验收错误文案.md` §一、`docs/15-功能补全计划.md` S-3）：
/// - 纯本地定时，不连服务端；App 被杀/长期没打开时内容停在最后一次成功刷新的数据；
/// - 每天重复靠 `matchDateTimeComponents: DateTimeComponents.time`，用**城市时区**
///   而不是设备时区；
/// - 不需要精确闹钟权限：用 `AndroidScheduleMode.inexactAllowWhileIdle`，
///   系统可能晚几分钟送达，但对「早上看一眼天气」足够，也避免 Android 14 的
///   精确闹钟豁免审核。突变提醒沿用同一模式：提前量本身就是分钟级的缓冲，
///   晚几分钟不影响「带伞 / 添衣」这个动作。
///
/// 两段 id 严格隔离：每日 1001（固定，覆盖式）；突变 2001–2990（账本分配）。
class FlutterLocalNotifier implements NotificationService {
  FlutterLocalNotifier({FlutterLocalNotificationsPlugin? plugin})
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;

  bool _initialized = false;

  /// 点击流：广播（多订阅者安全），由 [_emitTap] 推送。
  ///
  /// 用 `broadcast` 而不是 `StreamController()`：状态层可能重建（provider
  /// 失效重读）导致重新订阅，单订阅流会抛 `Bad state: Stream has already
  /// been listened to`，而通知实现是进程内单例，不能因此坏掉。
  ///
  /// 顺带用 `sync: false`（默认）：平台回调发生在 UI isolate 的 message 循环里，
  /// 异步派发让「点击 → 导航」不在平台回调栈内执行，避免 Navigator 正在
  /// 构建时被插入路由。
  final StreamController<NotificationTap> _tapController =
      StreamController<NotificationTap>.broadcast();

  @override
  Stream<NotificationTap> get taps => _tapController.stream;

  /// 冷启动那一次点击的落点（`takeLaunchTap` 取一次后置位，避免重复导航）。
  NotificationTap? _launchTap;
  bool _launchTapTaken = false;

  /// `timezone` 数据库进程内初始化一次即可（`main.dart` 里也做了一次）。
  static bool _timeZonesReady = false;

  static void _ensureTimeZones() {
    if (_timeZonesReady) return;
    tz_data.initializeTimeZones();
    _timeZonesReady = true;
  }

  @override
  Future<void> init() async {
    if (_initialized) return;
    _ensureTimeZones();
    await _plugin.initialize(
      settings: const InitializationSettings(
        // 任务约定：直接用启动图标作为通知小图标（官方更推荐专用 drawable）。
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
      // S-5：点击回调。插件在 Android 13+ 上通过 launch intent 的 extra 取到
      // payload 后回调这里，这时 App 已经在前台，直接推流给导航协调器。
      onDidReceiveNotificationResponse: _onResponse,
    );
    _initialized = true;
  }

  /// 平台点击回调 → 解码 payload → 推流。
  ///
  /// 解码失败（旧版本 payload / 第三方改写）时**什么都不做**：App 已经打开，
  /// 停在主屏就是合理的兜底，绝不能抛异常（会打断平台回调链）。
  void _onResponse(NotificationResponse response) {
    _emitTap(NotificationTap.tryDecode(response.payload));
  }

  /// 只在有有效点击时推一条。
  void _emitTap(NotificationTap? tap) {
    if (tap == null) return;
    if (_tapController.isClosed) return;
    _tapController.add(tap);
  }

  @override
  Future<NotificationTap?> takeLaunchTap() async {
    if (_launchTapTaken) return null;
    _launchTapTaken = true;
    // 平台渠道可能不存在（单元测试 / 桌面 / 旧系统）：任何异常都当「没有冷启动点击」。
    try {
      final NotificationAppLaunchDetails? details = await _plugin
          .getNotificationAppLaunchDetails();
      if (details == null || !details.didNotificationLaunchApp) return null;
      _launchTap = NotificationTap.tryDecode(
        details.notificationResponse?.payload,
      );
      return _launchTap;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> requestPermission() async {
    AndroidFlutterLocalNotificationsPlugin? android;
    try {
      android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();
    } catch (_) {
      // 插件未注册（单元/组件测试、桌面）：没有「权限」这个概念，
      // 视为已授权。**不能**把它当成「用户拒绝」——那会让调用方
      // 无端回滚用户的开关。
      return true;
    }
    // 非 Android 平台或旧系统：没有运行时权限可申请，视为已授权。
    if (android == null) return true;
    try {
      // Android 13+ 会弹系统对话框；Android 12 及以下返回 null（已授权）。
      final bool? granted = await android.requestNotificationsPermission();
      return granted ?? true;
    } catch (_) {
      // 走到这里说明平台确实在跑、但申请失败：这才是真正的「被拒」。
      return false;
    }
  }

  @override
  Future<bool> hasPermission() async {
    try {
      final AndroidFlutterLocalNotificationsPlugin? android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      // 非 Android 平台没有这个查询；旧系统默认已授权。
      if (android == null) return true;
      final bool? enabled = await android.areNotificationsEnabled();
      // null = 平台没实现查询，不因此判定为「没权限」。
      return enabled ?? true;
    } catch (_) {
      // 查询失败不能等同于「没权限」，否则会误报一整类错误。
      return true;
    }
  }

  @override
  Future<void> scheduleDaily({
    required int hour,
    required int minute,
    required String title,
    required String body,
    required String tzName,
  }) async {
    await init();
    final tz.Location location = _resolveLocation(tzName);
    tz.setLocalLocation(location);

    final tz.TZDateTime now = tz.TZDateTime.now(location);
    tz.TZDateTime next = tz.TZDateTime(
      location,
      now.year,
      now.month,
      now.day,
      hour,
      minute,
    );
    // 今天的时间点已过 → 从明天开始；用日历构造函数而不是 add(Duration)，
    // 这样跨夏令时仍然是当地 07:30。
    if (!next.isAfter(now)) {
      next = tz.TZDateTime(
        location,
        now.year,
        now.month,
        now.day + 1,
        hour,
        minute,
      );
    }

    await _plugin.zonedSchedule(
      id: NotificationIds.daily,
      title: title,
      body: body,
      // S-5：每日通知也带 payload（标记 `daily`），点击后明确回主屏；
      // 与突变通知用一个统一的解码入口，冷启动时不必按 id 猜来源。
      payload: NotificationTap.daily.encode(),
      scheduledDate: next,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          NotificationIds.dailyChannelId,
          NotificationIds.dailyChannelName,
          channelDescription: NotificationIds.dailyChannelDescription,
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      // 每天同一时刻重复：插件按「时间」匹配，无需我们自己再排下一天。
      matchDateTimeComponents: DateTimeComponents.time,
    );
  }

  @override
  Future<void> cancelDaily() => _plugin.cancel(id: NotificationIds.daily);

  // ---------------------------------------------------------------------------
  // S-3 突变提醒
  // ---------------------------------------------------------------------------

  @override
  Future<Set<int>> scheduleChangePlans(
    List<ChangeAlertPlan> plans, {
    required int now,
    String? tzName,
  }) async {
    final Set<int> ok = <int>{};
    if (plans.isEmpty) return ok;

    await init();
    final tz.Location location = _resolveLocation(
      (tzName == null || tzName.isEmpty) ? kFallbackTimeZone : tzName,
    );
    final tz.TZDateTime cityNow = _toCityTime(now, location);

    for (final ChangeAlertPlan plan in plans) {
      // 逐条 try/catch：插件会对「已过期的时刻」抛 ArgumentError，
      // 一条失败不能把剩下所有闹钟一起带走（那会形成「永远排不上」的死循环）。
      try {
        if (plan.mode == ChangeAlertMode.immediate) {
          await _show(plan.change, id: plan.id);
          ok.add(plan.id);
          continue;
        }
        final tz.TZDateTime at = _toCityTime(plan.atEpoch!, location);
        // 时区换算后已被同城时区的「现在」追上：不排过去时刻的闹钟。
        if (!at.isAfter(cityNow)) continue;
        final ChangeMessage message = changeMessageOf(plan.change);
        await _plugin.zonedSchedule(
          id: plan.id,
          title: message.title,
          body: message.body,
          // S-5：带 payload，点通知才知道该跳哪一页（纯 JSON，跨层安全）。
          payload: NotificationTap.forChange(plan.change).encode(),
          scheduledDate: at,
          notificationDetails: _changeDetails,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          // 突变是一次性事件：不重复，不加 matchDateTimeComponents。
        );
        ok.add(plan.id);
      } catch (_) {
        // 单条失败：跳过，继续排后面的。调用方只把 ok 里的写进账本，
        // 于是下轮刷新会自动重试失败的那条。
      }
    }
    return ok;
  }

  @override
  Future<void> cancelChangeAlerts(Iterable<int> ids) async {
    final List<int> targets = <int>[
      for (final int id in ids)
        if (_isChangeAlertId(id)) id,
    ];
    if (targets.isEmpty) return;
    await init();
    for (final int id in targets) {
      try {
        await _plugin.cancel(id: id);
      } catch (_) {
        // 单条取消失败不阻塞其余；残留的闹钟最坏也就是多响一次。
      }
    }
  }

  @override
  Future<void> cancelAllChangeAlerts() async {
    await init();
    try {
      // 只取消自己这一段：每日通知（1001）与别的模块的通知一律不动。
      final List<PendingNotificationRequest> pending = await _plugin
          .pendingNotificationRequests();
      for (final PendingNotificationRequest p in pending) {
        if (_isChangeAlertId(p.id)) await _plugin.cancel(id: p.id);
      }
    } catch (_) {
      // 部分平台不支持查询待发列表：退化成按段全量取消（不存在的 id 是空操作）。
      for (
        int id = NotificationIds.changeAlertBase;
        id <= NotificationIds.changeAlertMax;
        id++
      ) {
        try {
          await _plugin.cancel(id: id);
        } catch (_) {
          // 单条失败不影响其余：用户关开关的意图优先，残留由下次排程覆盖。
        }
      }
    }
  }

  @override
  Future<void> showImmediate(WeatherChange change) async {
    await init();
    await _show(change, id: changeAlertIdOf(change.eventKey));
  }

  Future<void> _show(WeatherChange change, {required int id}) async {
    final ChangeMessage message = changeMessageOf(change);
    await _plugin.show(
      id: id,
      title: message.title,
      body: message.body,
      // S-5：立即弹的这条（官方预警）同样要带 payload，否则点开只能回主屏。
      payload: NotificationTap.forChange(change).encode(),
      notificationDetails: _changeDetails,
    );
  }

  static const NotificationDetails _changeDetails = NotificationDetails(
    android: AndroidNotificationDetails(
      NotificationIds.changeAlertChannelId,
      NotificationIds.changeAlertChannelName,
      channelDescription: NotificationIds.changeAlertChannelDescription,
      // 比每日通知重要：这是「马上要发生」的事，值得占一行并出声。
      importance: Importance.high,
      priority: Priority.high,
      category: AndroidNotificationCategory.reminder,
    ),
  );

  static bool _isChangeAlertId(int id) =>
      id >= NotificationIds.changeAlertBase && id <= NotificationIds.changeAlertMax;

  /// epoch 秒 → 城市时区的时间。
  ///
  /// 先把 epoch 当成 UTC 时刻理解，再换算到目标时区：这样 `atEpoch` 的
  /// 绝对时刻不变，只是表达成城市本地时间，跨时区/夏令时都正确。
  tz.TZDateTime _toCityTime(int epochSeconds, tz.Location location) =>
      tz.TZDateTime.fromMillisecondsSinceEpoch(
        location,
        epochSeconds * 1000,
      );

  tz.Location _resolveLocation(String tzName) {
    try {
      return tz.getLocation(tzName);
    } catch (_) {
      // 数据源给了不认识的时区名时退回默认，至少保证通知能按时出现。
      return tz.getLocation(kFallbackTimeZone);
    }
  }
}
