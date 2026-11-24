// 测试用通知实现：记录调用、可注入权限结果，完全不触碰平台通道。
import 'package:tianqi/data/notifications/notification_service.dart';
import 'package:tianqi/domain/notifications/change_alert_schedule.dart';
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
    required this.changes,
    required this.now,
    required this.plans,
    this.tzName,
  });

  /// 调用方传进来的原始突变列表（未过滤）。
  final List<WeatherChange> changes;

  final int now;

  /// 按 domain 计划算出的实际动作（过滤 + id + 时刻）。
  final List<ChangeAlertPlan> plans;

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
}

/// [NotificationService] 的测试替身。
///
/// 突变排程部分**照抄生产实现的计划逻辑**（都调 `planChangeAlerts`），
/// 因此测试断言的 id/时刻与真机行为一致，而不是另造一套假规则。
class FakeNotifier implements NotificationService {
  FakeNotifier({
    this.permissionGranted = true,
    this.throwOnInit = false,
    this.throwOnScheduleChange = false,
  });

  /// 权限申请的结果（false = 用户拒绝）。
  bool permissionGranted;

  /// true 时 init 抛错，用于覆盖「初始化失败也不抛给 UI」的分支。
  bool throwOnInit;

  /// true 时突变排程抛错，用于覆盖「排程失败不阻塞主流程」的分支。
  bool throwOnScheduleChange;

  int initCalls = 0;
  int permissionCalls = 0;
  int cancelCalls = 0;
  int cancelChangeCalls = 0;
  final List<FakeScheduledNotification> scheduled =
      <FakeScheduledNotification>[];

  /// 每次 `scheduleChangeAlerts` 调用一条记录（含空调用，便于断言「没排」）。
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
  Future<void> scheduleChangeAlerts(
    List<WeatherChange> changes, {
    required int now,
    String? tzName,
  }) async {
    final List<ChangeAlertPlan> plans = planChangeAlerts(changes, now: now);
    changeSchedules.add(
      FakeChangeSchedule(
        changes: List<WeatherChange>.of(changes),
        now: now,
        plans: plans,
        tzName: tzName,
      ),
    );
    if (throwOnScheduleChange) throw StateError('schedule failed');
    // 立即类走 showImmediate 的语义：记到 immediate 里，便于断言。
    for (final ChangeAlertPlan p in plans) {
      if (p.mode == ChangeAlertMode.immediate) immediate.add(p.change);
    }
  }

  @override
  Future<void> cancelChangeAlerts() async {
    cancelChangeCalls++;
  }

  @override
  Future<void> showImmediate(WeatherChange change) async {
    immediate.add(change);
  }
}
