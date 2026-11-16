/// 本地每日通知的抽象（P2-2）。
///
/// 只有四个动作：初始化、申请权限、排每日重复、取消。业务内容（标题/正文）
/// 由 `domain/notifications/daily_summary.dart` 生成，状态编排在
/// `state/notification_notifier.dart`，这一层不掺业务判断。
///
/// 测试用实现见 `test/fixtures/fake_notifier.dart`（不触发任何平台通道）。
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
}

/// 通知 id 与 Android 渠道常量。
///
/// 只用一个固定 id：每天重复排程时覆盖上一条，避免通知栏堆一串历史天气。
abstract final class NotificationIds {
  static const int daily = 1001;
  static const String dailyChannelId = 'daily_weather';
  static const String dailyChannelName = '每日天气';
  static const String dailyChannelDescription = '每天固定时间提醒当天的天气';
}

/// 城市时区缺失/无法识别时的兜底时区（本项目默认面向国内城市）。
const String kFallbackTimeZone = 'Asia/Shanghai';
