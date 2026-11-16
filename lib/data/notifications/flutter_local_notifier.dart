import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import 'notification_service.dart';

/// 生产实现：`flutter_local_notifications` 的每日重复通知（P2-2）。
///
/// 方案边界（见 `docs/12-每日通知.md`）：
/// - 纯本地定时，不连服务端；App 被杀/长期没打开时内容停在最后一次成功刷新的数据；
/// - 每天重复靠 `matchDateTimeComponents: DateTimeComponents.time`，用**城市时区**
///   而不是设备时区；
/// - 不需要精确闹钟权限：用 `AndroidScheduleMode.inexactAllowWhileIdle`，
///   系统可能晚几分钟送达，但对「早上看一眼天气」足够，也避免 Android 14 的
///   精确闹钟豁免审核。
class FlutterLocalNotifier implements NotificationService {
  FlutterLocalNotifier({FlutterLocalNotificationsPlugin? plugin})
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;

  bool _initialized = false;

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
    );
    _initialized = true;
  }

  @override
  Future<bool> requestPermission() async {
    try {
      final AndroidFlutterLocalNotificationsPlugin? android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      // 非 Android（测试/桌面）或旧系统：没有运行时权限可申请，视为已授权。
      if (android == null) return true;
      // Android 13+ 会弹系统对话框；Android 12 及以下返回 null（已授权）。
      final bool? granted = await android.requestNotificationsPermission();
      return granted ?? true;
    } catch (_) {
      // 拒绝/平台异常都不抛给调用方，由状态层回滚开关并提示。
      return false;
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
  Future<void> cancelDaily() =>
      _plugin.cancel(id: NotificationIds.daily);

  tz.Location _resolveLocation(String tzName) {
    try {
      return tz.getLocation(tzName);
    } catch (_) {
      // 数据源给了不认识的时区名时退回默认，至少保证通知能按时出现。
      return tz.getLocation(kFallbackTimeZone);
    }
  }
}
