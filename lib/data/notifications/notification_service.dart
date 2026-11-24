/// 本地通知的抽象（P2-2 每日通知 + S-3 突变提醒）。
///
/// 动作分两组：
/// - 每日重复通知：初始化、申请权限、排程、取消；
/// - 突变提醒：排突变、清突变、立即弹一条。
///
/// 业务内容（标题/正文）由 domain 层的纯函数生成
/// （`domain/notifications/daily_summary.dart`、`domain/notifications/change_message.dart`），
/// 状态编排在 `state/notification_notifier.dart` 与 `state/change_alert_notifier.dart`，
/// 这一层不掺业务判断，只负责「按计划调用平台通道」。
///
/// 测试用实现见 `test/fixtures/fake_notifier.dart`（不触发任何平台通道）。
library;

import '../../domain/policy/s02_weather_change.dart';

abstract class NotificationService {
  /// 初始化插件（Android 上会注册默认小图标与通知渠道设置）。
  Future<void> init();

  /// 申请通知权限；Android 13 以下或已授权时返回 true，
  /// 用户拒绝或平台报错时返回 false（**不抛异常**）。
  Future<bool> requestPermission();

  /// 排一次每日重复通知；重复排程会用同一个通知 id 覆盖旧排程。
  ///
  /// [tzName] 是当前城市的 IANA 时区（`Location.tz`），用于保证「每天 07:30」
  /// 是城市本地时间而不是设备时间。
  Future<void> scheduleDaily({
    required int hour,
    required int minute,
    required String title,
    required String body,
    required String tzName,
  });

  /// 取消每日重复通知（用户关闭开关时调用）。
  Future<void> cancelDaily();

  /// 排突变提醒（S-3）。
  ///
  /// [changes] 是判定层的原始输出，**过滤与时刻计算都在这里按
  /// `domain/notifications/change_alert_schedule.dart` 的纯函数计划执行**：
  /// - 严重度不足 info 的跳过；
  /// - 提前量为 0 的（官方预警）立即弹出；
  /// - 提醒时刻 <= [now] 的跳过（来不及了，不补发陈旧提醒）；
  /// - 其余按 `changeAlertId` 的确定性 id 定时排程，重复调用是覆盖不是堆叠。
  ///
  /// [tzName] 用于把 epoch 秒换算成城市本地时间（跨时区/夏令时正确）。
  Future<void> scheduleChangeAlerts(
    List<WeatherChange> changes, {
    required int now,
    String? tzName,
  });

  /// 清空所有已排的突变提醒（关闭总开关 / 清空城市时调用）。
  ///
  /// **不得影响**每日通知（id 1001）：突变通知有独立 id 段 2001–2099。
  Future<void> cancelChangeAlerts();

  /// 立即弹一条突变通知（官方预警这类没有提前量的事件）。
  Future<void> showImmediate(WeatherChange change);
}

/// 通知 id 与 Android 渠道常量。
///
/// 每日通知只用一个固定 id：每天重复排程时覆盖上一条，避免通知栏堆一串历史天气。
/// 突变提醒用独立 id 段 2001–2099（见 `changeAlertId`），两段互不覆盖。
abstract final class NotificationIds {
  static const int daily = 1001;
  static const String dailyChannelId = 'daily_weather';
  static const String dailyChannelName = '每日天气';
  static const String dailyChannelDescription = '每天固定时间提醒当天的天气';

  /// 突变通知 id 段起点（与 `domain/notifications/change_alert_schedule.dart` 一致）。
  static const int changeAlertBase = 2001;

  /// 突变通知 id 段终点（含）。
  static const int changeAlertMax = 2099;

  /// 突变通知渠道：比每日通知重要（importance high），因为它是「马上要发生」的事。
  static const String changeAlertChannelId = 'change_alerts';
  static const String changeAlertChannelName = '天气提醒';
  static const String changeAlertChannelDescription =
      '下雨、骤降温、大风、起雾等天气突变前提前提醒';
}

/// 城市时区缺失/无法识别时的兜底时区（本项目默认面向国内城市）。
const String kFallbackTimeZone = 'Asia/Shanghai';
