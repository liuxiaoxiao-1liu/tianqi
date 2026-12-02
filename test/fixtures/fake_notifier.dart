// 测试用通知实现：记录调用、可注入权限结果，完全不触碰平台通道。
import 'dart:async';

import 'package:tianqi/data/notifications/notification_service.dart';
import 'package:tianqi/domain/notifications/change_alert_schedule.dart';
import 'package:tianqi/domain/notifications/notification_tap.dart';
import 'package:tianqi/domain/policy/s02_weather_change.dart';

/// 一次排程的参数快照，便于断言「07:30 / 标题 / 正文 / 时区」。
class FakeScheduledNotification {
  const FakeScheduledNotification({
    required this.hour,
    required this.minute,
    required this.title,
    required this.body,
    required this.tzName,
  });

  final int hour;
  final int minute;
  final String title;
  final String body;
  final String tzName;
}

/// 一次突变排程的参数快照（S-3）。
class FakeChangeSchedule {
  const FakeChangeSchedule({
    required this.plans,
    required this.now,
    this.tzName,
  });

  /// 本次真正投递的计划（已由 domain 对账算好 id 与时刻）。
  final List<ChangeAlertPlan> plans;

  final int now;

  final String? tzName;

  /// 计划里要定时排的那些 id（按顺序）。
  List<int> get scheduledIds => <int>[
    for (final ChangeAlertPlan p in plans)
      if (p.mode == ChangeAlertMode.scheduled) p.id,
  ];

  /// 计划里要立即弹的那些 id。
  List<int> get immediateIds => <int>[
    for (final ChangeAlertPlan p in plans)
      if (p.mode == ChangeAlertMode.immediate) p.id,
  ];

  List<String> get eventKeys =>
      plans.map((ChangeAlertPlan p) => p.eventKey).toList();
}

/// [NotificationService] 的测试替身。
class FakeNotifier implements NotificationService {
  FakeNotifier({
    this.permissionGranted = true,
    this.hasPermissionValue = true,
    this.throwOnInit = false,
    this.throwOnScheduleChange = false,
    this.failIds = const <int>{},
    this.launchTap,
    this.throwOnLaunchTap = false,
  });

  /// 权限申请的结果（false = 用户拒绝）。
  bool permissionGranted;

  /// `hasPermission()` 的返回值（模拟「默认开着但系统没授权」）。
  bool hasPermissionValue;

  /// true 时 init 抛错，用于覆盖「初始化失败也不抛给 UI」的分支。
  bool throwOnInit;

  /// true 时整批排程抛错，用于覆盖「排程失败不阻塞主流程」的分支。
  bool throwOnScheduleChange;

  /// 这些 id 的「单条投递」失败（模拟某条恰好过期抛 ArgumentError）。
  Set<int> failIds;

  /// 冷启动那一次点击（null = 不是通知拉起的）。
  NotificationTap? launchTap;

  /// true 时 `takeLaunchTap()` 抛错（模拟平台通道不存在）。
  bool throwOnLaunchTap;

  int launchTapCalls = 0;

  /// 点击流：测试里用 [emitTap] 手推，模拟用户点通知。
  final StreamController<NotificationTap> _tapController =
      StreamController<NotificationTap>.broadcast();

  @override
  Stream<NotificationTap> get taps => _tapController.stream;

  /// 模拟一次热点击（App 已在前台）。
  void emitTap(NotificationTap tap) {
    if (_tapController.isClosed) return;
    _tapController.add(tap);
  }

  /// 释放流（测试 teardown 用；不调用也不影响断言）。
  Future<void> closeTaps() => _tapController.close();

  @override
  Future<NotificationTap?> takeLaunchTap() async {
    launchTapCalls++;
    if (throwOnLaunchTap) throw StateError('no launch details');
    return launchTap;
  }

  int initCalls = 0;
  int permissionCalls = 0;
  int cancelCalls = 0;
  int cancelAllChangeCalls = 0;

  /// 每次 cancelChangeAlerts(ids) 收到的 id（累计，便于断言「撤了哪些」）。
  final List<int> cancelledChangeIds = <int>[];

  final List<FakeScheduledNotification> scheduled =
      <FakeScheduledNotification>[];

  /// 每次 `scheduleChangePlans` 调用一条记录（含空调用，便于断言「没排」）。
  final List<FakeChangeSchedule> changeSchedules = <FakeChangeSchedule>[];

  /// 立即弹过的突变。
  final List<WeatherChange> immediate = <WeatherChange>[];

  FakeScheduledNotification? get last =>
      scheduled.isEmpty ? null : scheduled.last;

  FakeChangeSchedule? get lastChangeSchedule =>
      changeSchedules.isEmpty ? null : changeSchedules.last;

  /// 累计被真正排进去的突变 id（跨多次调用）。
  List<int> get allScheduledChangeIds => <int>[
    for (final FakeChangeSchedule s in changeSchedules) ...s.scheduledIds,
  ];

  @override
  Future<void> init() async {
    initCalls++;
    if (throwOnInit) throw StateError('init failed');
  }

  @override
  Future<bool> requestPermission() async {
    permissionCalls++;
    return permissionGranted;
  }

  @override
  Future<bool> hasPermission() async => hasPermissionValue;

  /// 1.8.0：系统侧状态（默认健康，测试里按需改）。
  NotificationSystemStatus systemStatusValue =
      NotificationSystemStatus.unknown;

  /// `deleteLegacyChannels()` 的返回值（1.8.0 渠道迁移）。
  List<String> deletedLegacyChannels = const <String>[];

  int systemStatusCalls = 0;

  /// true 时 `systemStatus()` 抛错（模拟平台通道不可用）。
  bool throwOnSystemStatus = false;

  /// true 时 `deleteLegacyChannels()` 抛错。
  bool throwOnDeleteLegacy = false;

  @override
  Future<NotificationSystemStatus> systemStatus() async {
    systemStatusCalls++;
    if (throwOnSystemStatus) throw StateError('no channel query');
    return systemStatusValue;
  }

  @override
  Future<List<String>> deleteLegacyChannels() async {
    deletedLegacyCalls++;
    if (throwOnDeleteLegacy) throw StateError('cannot delete channel');
    return deletedLegacyChannels;
  }

  int deletedLegacyCalls = 0;

  /// `openSystemNotificationSettings()` 的结果（1.8.0）。
  bool openSettingsResult = true;
  int openSettingsCalls = 0;

  @override
  Future<bool> openSystemNotificationSettings() async {
    openSettingsCalls++;
    return openSettingsResult;
  }

  @override
  Future<void> scheduleDaily({
    required int hour,
    required int minute,
    required String title,
    required String body,
    required String tzName,
  }) async {
    scheduled.add(
      FakeScheduledNotification(
        hour: hour,
        minute: minute,
        title: title,
        body: body,
        tzName: tzName,
      ),
    );
  }

  @override
  Future<void> cancelDaily() async {
    cancelCalls++;
  }

  @override
  Future<Set<int>> scheduleChangePlans(
    List<ChangeAlertPlan> plans, {
    required int now,
    String? tzName,
  }) async {
    changeSchedules.add(
      FakeChangeSchedule(plans: List<ChangeAlertPlan>.of(plans), now: now, tzName: tzName),
    );
    if (throwOnScheduleChange) throw StateError('schedule failed');
    // 逐条容错语义与生产实现一致：失败的 id 不返回，其余照常。
    final Set<int> ok = <int>{};
    for (final ChangeAlertPlan p in plans) {
      if (failIds.contains(p.id)) continue;
      if (p.mode == ChangeAlertMode.immediate) immediate.add(p.change);
      ok.add(p.id);
    }
    return ok;
  }

  @override
  Future<void> cancelChangeAlerts(Iterable<int> ids) async {
    cancelledChangeIds.addAll(ids);
  }

  @override
  Future<void> cancelAllChangeAlerts() async {
    cancelAllChangeCalls++;
  }

  @override
  Future<void> showImmediate(WeatherChange change) async {
    immediate.add(change);
  }
}
