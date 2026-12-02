/// 本地通知的抽象（P2-2 每日通知 + S-3 突变提醒 + S-5 点击跳转）。
///
/// 动作分三组：
/// - 每日重复通知：初始化、申请权限、排程、取消；
/// - 突变提醒：按计划排、按 id 撤、立即弹一条、查权限；
/// - 点击跳转：推送点击流（[taps]）、补取冷启动那一次点击（[takeLaunchTap]）。
///
/// 业务内容（标题/正文）由 domain 层的纯函数生成
/// （`domain/notifications/daily_summary.dart`、`domain/notifications/change_message.dart`），
/// 排程计划与 id 分配由 `domain/notifications/change_alert_schedule.dart` 决定，
/// 状态编排在 `state/notification_notifier.dart` 与 `state/change_alert_notifier.dart`，
/// 这一层不掺业务判断，只负责「按计划调用平台通道」。
///
/// 测试用实现见 `test/fixtures/fake_notifier.dart`（不触发任何平台通道）。
library;

import '../../domain/notifications/change_alert_schedule.dart';
import '../../domain/notifications/notification_tap.dart';
import '../../domain/policy/s02_weather_change.dart';

abstract class NotificationService {
  /// 初始化插件（Android 上会注册默认小图标与通知渠道设置）。
  Future<void> init();

  /// 申请通知权限；Android 13 以下或已授权时返回 true，
  /// 用户拒绝或平台报错时返回 false（**不抛异常**）。
  Future<bool> requestPermission();

  /// 查询当前是否已获通知权限。
  ///
  /// 用于「设置里默认开着、但用户从没授权过」这个静默失效场景：
  /// 不查的话，通知排程会静默成功而永远不展示。
  /// 平台不支持查询时返回 true（不因此误报权限问题）。
  Future<bool> hasPermission();

  /// 读「系统里通知到底还能不能弹出来」。
  ///
  /// 与 [hasPermission] 的区别：那只回答「有没有 POST_NOTIFICATIONS」，
  /// 而用户完全可以在系统设置里把**某个渠道**关掉或调成静音——那时权限还在，
  /// 通知却不会出现。开关亮着却收不到，用户只会认为 App 坏了。
  Future<NotificationSystemStatus> systemStatus();

  /// 删掉 1.8.0 之前建的两个旧渠道（一次性迁移）。
  ///
  /// 返回删掉的渠道 id。失败一律吞掉——渠道删不掉最坏是系统设置里多两行，
  /// 绝不能因此挡住通知本身。
  Future<List<String>> deleteLegacyChannels();

  /// 打开系统的「本应用通知设置」页。
  ///
  /// 返回 false 表示系统没有这个入口（很老的 ROM，或用户设备把设置页裁掉了），
  /// 调用方据此改提示「请手动进入设置」而不是假装跳成功了。
  Future<bool> openSystemNotificationSettings();

  /// 排一次每日重复通知；重复排程会用同一个通知 id 覆盖旧排程。
  Future<void> scheduleDaily({
    required int hour,
    required int minute,
    required String title,
    required String body,
    required String tzName,
  });

  /// 取消每日重复通知（用户关闭开关时调用）。
  Future<void> cancelDaily();

  /// 按计划预排突变提醒（S-3）。
  ///
  /// [plans] 已经由 domain 的 `reconcileChangeAlerts` 算好 id 与时刻；
  /// 这里只负责逐条投递。**逐条容错**：某一条失败（例如时刻刚好过期的
  /// ArgumentError）不得中断整批，返回成功投递的 id 集合，
  /// 调用方只把这些写进账本。
  Future<Set<int>> scheduleChangePlans(
    List<ChangeAlertPlan> plans, {
    required int now,
    String? tzName,
  });

  /// 取消指定的突变闹钟（对账后「不再需要」的那些）。
  ///
  /// 只接受突变 id 段内的 id；段外的调用是空操作，**绝不影响每日通知 1001**。
  Future<void> cancelChangeAlerts(Iterable<int> ids);

  /// 清空所有突变闹钟（关总开关/清空城市时用）。不影响每日通知。
  Future<void> cancelAllChangeAlerts();

  /// 立即弹一条突变通知（官方预警这类没有提前量的事件）。
  Future<void> showImmediate(WeatherChange change);

  // ---------------------------------------------------------------------------
  // S-5 点击跳转
  // ---------------------------------------------------------------------------

  /// 用户点通知的广播流（App 已在运行时）。
  ///
  /// 值类型是 domain 的 [NotificationTap]（纯数据），因此 data 层不需要知道
  /// 任何一个 UI 页面或路由——分层不会因此破口。回调在插件初始化时注册，
  /// 一次初始化即可，之后每次点击都会推一条。
  ///
  /// 冷启动那一次点击**不在这里**：那时流还没有订阅者（App 正处在启动过程
  /// 中），必须在初始化后用 [takeLaunchTap] 主动取一次。
  Stream<NotificationTap> get taps;

  /// 取出「App 是被点通知拉起来的」那一次点击（S-5 冷启动补跳转）。
  ///
  /// 返回 null 表示不是通知启动、没有 payload、或 payload 已损坏。
  /// **只返回有效点击**（payload 解不出时返回 null），并且平台调用异常时
  /// 同样返回 null 不抛——启动路径上任何异常都不能挡住首屏。
  ///
  /// 语义上是「取一次」：实现方负责保证重复调用不会重复触发导航
  /// （平台侧的 launch details 本身是幂等的，这里不做额外状态）。
  Future<NotificationTap?> takeLaunchTap();
}

/// 通知 id 与 Android 渠道常量。
///
/// 每日通知只用一个固定 id：每天重复排程时覆盖上一条，避免通知栏堆一串历史天气。
/// 突变提醒用独立 id 段 2001–2990（见 `domain/notifications/change_alert_schedule.dart`），
/// 两段互不覆盖。**这里的常量直接复用 domain 的**，避免两份数字漂移。
abstract final class NotificationIds {
  static const int daily = 1001;

  /// 每日通知渠道（1.8.0 起换成 `_v2`，原因同突变渠道：渠道重要性不可改）。
  static const String dailyChannelId = 'daily_weather_v2';
  static const String dailyChannelName = '每日天气';
  static const String dailyChannelDescription = '每天固定时间提醒当天的天气';

  /// 1.8.0 之前的每日通知渠道（仅用于删除）。
  static const String legacyDailyChannelId = 'daily_weather';

  /// 突变通知 id 段起点。
  static const int changeAlertBase = kChangeAlertIdBase;

  /// 突变通知 id 段终点（含）。
  static const int changeAlertMax = kChangeAlertIdMax;

  /// 突变通知渠道：比每日通知重要（importance high），因为它是「马上要发生」的事。
  static const String changeAlertChannelId = kChangeAlertChannelId;
  static const String changeAlertChannelName = kChangeAlertChannelName;
  static const String changeAlertChannelDescription =
      kChangeAlertChannelDescription;

  /// 1.8.0 之前的突变通知渠道（仅用于删除）。
  static const String legacyChangeAlertChannelId = kLegacyChangeAlertChannelId;

  /// 所有需要清理的历史渠道。
  static const List<String> legacyChannelIds = <String>[
    legacyDailyChannelId,
    legacyChangeAlertChannelId,
  ];

  /// 当前使用的两个渠道（设置页/诊断包用它查系统里的真实重要性）。
  static const List<String> activeChannelIds = <String>[
    dailyChannelId,
    changeAlertChannelId,
  ];
}

/// 城市时区缺失/无法识别时的兜底时区（本项目默认面向国内城市）。
const String kFallbackTimeZone = 'Asia/Shanghai';

/// 系统侧的「通知还能不能真的弹出来」。
///
/// 三个字段各自独立，因为它们对应三种不同的修法：
/// - [enabled] 为 false → 用户关了通知总闸（或从未授权），API 直接不发；
/// - [channelMuted] 非空 → 权限在，但列出的渠道被关掉/降成静音，要单独去开；
/// - 两者都正常 → 通知能弹（能不能「弹大」取决于重要性，见 [importanceOf]）。
class NotificationSystemStatus {
  const NotificationSystemStatus({
    required this.enabled,
    this.mutedChannelIds = const <String>[],
    this.importanceOf = const <String, int>{},
  });

  /// 系统层面通知是否开着（等价于 `areNotificationsEnabled`）。
  final bool enabled;

  /// 被用户关掉或降级的渠道 id。
  final List<String> mutedChannelIds;

  /// 渠道 id → 系统当前的重要性等级（0–5，见 Android `NotificationManager.IMPORTANCE_*`）。
  ///
  /// 用途：诊断包与设置页能说明「用户把渠道调低了」，而不是只报「没权限」。
  final Map<String, int> importanceOf;

  /// 一切正常：既没关总闸，也没有渠道被降级。
  bool get isHealthy => enabled && mutedChannelIds.isEmpty;

  /// 需要在设置页提示用户（总闸关 或 有渠道被降级）。
  bool get needsAttention => !isHealthy;

  static const NotificationSystemStatus unknown = NotificationSystemStatus(
    enabled: true,
  );

  @override
  bool operator ==(Object other) =>
      other is NotificationSystemStatus &&
      other.enabled == enabled &&
      other.mutedChannelIds.length == mutedChannelIds.length &&
      other.mutedChannelIds.every(mutedChannelIds.contains) &&
      other.importanceOf.length == importanceOf.length &&
      other.importanceOf.entries.every(
        (MapEntry<String, int> e) => importanceOf[e.key] == e.value,
      );

  @override
  int get hashCode => Object.hash(
    enabled,
    Object.hashAll(mutedChannelIds),
    Object.hashAll(importanceOf.entries.map((e) => '${e.key}=${e.value}')),
  );

  @override
  String toString() =>
      'NotificationSystemStatus(enabled=$enabled, muted=$mutedChannelIds, '
      'importance=$importanceOf)';
}
