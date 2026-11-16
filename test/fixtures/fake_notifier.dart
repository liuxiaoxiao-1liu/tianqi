// 测试用通知实现：记录调用、可注入权限结果，完全不触碰平台通道。
import 'package:tianqi/data/notifications/notification_service.dart';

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

/// [NotificationService] 的测试替身。
class FakeNotifier implements NotificationService {
  FakeNotifier({this.permissionGranted = true, this.throwOnInit = false});

  /// 权限申请的结果（false = 用户拒绝）。
  bool permissionGranted;

  /// true 时 init 抛错，用于覆盖「初始化失败也不抛给 UI」的分支。
  bool throwOnInit;

  int initCalls = 0;
  int permissionCalls = 0;
  int cancelCalls = 0;
  final List<FakeScheduledNotification> scheduled =
      <FakeScheduledNotification>[];

  FakeScheduledNotification? get last =>
      scheduled.isEmpty ? null : scheduled.last;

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
}
