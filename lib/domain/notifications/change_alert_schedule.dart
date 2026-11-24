/// S-3 突变通知的**排程规划**（纯函数）。
///
/// 把「判定结果」翻译成「对系统闹钟的具体动作」：给每条突变分配通知 id、
/// 算出应该在哪一刻响、并判断此刻还来不来得及。这一步不碰平台通道，
/// 因此可以在纯单测里把 id 稳定性、提前量、丢弃规则全部锁死；
/// `data/notifications/flutter_local_notifier.dart` 只负责照着计划执行。
library;

import '../policy/s02_weather_change.dart';
import 'change_alert_policy.dart';

/// 突变通知的 id 段起点（每日通知是 1001，绝不能覆盖）。
///
/// 段位 2001–2099：[WeatherChangeKind] 有 8 个成员，每个占 10 个位，
/// `2001 + index*10 + 桶内偏移` 最大 2001 + 70 + 9 = 2080，留有余量。
const int kChangeAlertIdBase = 2001;

/// 突变通知 id 段的末尾（含）。
const int kChangeAlertIdMax = 2099;

/// 突变通知的 Android 渠道 id。
const String kChangeAlertChannelId = 'change_alerts';

/// 突变通知的 Android 渠道名称。
const String kChangeAlertChannelName = '天气提醒';

/// 突变通知的 Android 渠道说明。
const String kChangeAlertChannelDescription =
    '下雨、骤降温、大风、起雾等天气突变前提前提醒';

/// 一条突变对应的通知 id（确定性算法）。
///
/// `2001 + kind.index * 10 + min(atEpoch ~/ 900 % 10, 9)`：
/// - **同一类突变**落在同一个 10 位区间，互不串号；
/// - 用 15 分钟时间桶（与 `kDedupeBucketSeconds` 一致）取模，同一场突变
///   反复排程得到同一个 id → 覆盖而不是在通知栏里堆一串；
/// - 不同时间的同类突变有 10 个槽位，隔 2.5 小时以上才会撞号（撞了也只是
///   覆盖一条待发通知，不会误发错文案的类型）。
int changeAlertId(WeatherChange change) {
  final int bucket = (change.atEpoch ~/ kDedupeBucketSeconds) % 10;
  final int offset = bucket < 0 ? 0 : (bucket > 9 ? 9 : bucket);
  return kChangeAlertIdBase + change.kind.index * 10 + offset;
}

/// 提醒时刻 = 发生时刻 − 该类型的提前量（epoch 秒）。
int changeAlertAt(WeatherChange change) =>
    change.atEpoch - (kNotifyLeadSeconds[change.kind] ?? 0);

/// 计划里的一个动作：立即弹，还是定时排。
enum ChangeAlertMode {
  /// 立即展示（官方预警这类没有提前量的事件）。
  immediate,

  /// 定时排程，到点由系统闹钟弹出。
  scheduled,
}

/// 一条突变的通知计划。
class ChangeAlertPlan {
  const ChangeAlertPlan({
    required this.change,
    required this.id,
    required this.mode,
    this.atEpoch,
  });

  final WeatherChange change;

  /// 通知 id（2001–2099）。
  final int id;

  final ChangeAlertMode mode;

  /// 定时模式的触发时刻；[ChangeAlertMode.immediate] 时为 null。
  final int? atEpoch;

  @override
  String toString() =>
      'ChangeAlertPlan(#$id, ${change.kind.name}, ${mode.name}'
      '${atEpoch == null ? '' : ', at=$atEpoch'})';
}

/// 把判定结果翻译成执行计划。
///
/// 规则（顺序即优先级）：
/// 1. 严重度不足（`info`）→ 不打扰，跳过；
/// 2. 提前量为 0 的类型（官方预警）→ 立即展示，没有「提前」可言；
/// 3. 提醒时刻 <= [now] → 已经来不及了，跳过（不补发陈旧提醒）；
/// 4. 其余 → 定时排程。
List<ChangeAlertPlan> planChangeAlerts(
  Iterable<WeatherChange> changes, {
  required int now,
}) {
  final List<ChangeAlertPlan> plans = <ChangeAlertPlan>[];
  for (final WeatherChange change in changes) {
    if (!shouldNotifyChange(change)) continue;
    final int lead = kNotifyLeadSeconds[change.kind] ?? 0;
    if (lead == 0) {
      plans.add(
        ChangeAlertPlan(
          change: change,
          id: changeAlertId(change),
          mode: ChangeAlertMode.immediate,
        ),
      );
      continue;
    }
    final int at = changeAlertAt(change);
    if (at <= now) continue;
    plans.add(
      ChangeAlertPlan(
        change: change,
        id: changeAlertId(change),
        mode: ChangeAlertMode.scheduled,
        atEpoch: at,
      ),
    );
  }
  return plans;
}
