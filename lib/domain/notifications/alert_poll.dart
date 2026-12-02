/// S-6 后台轮询官方预警的**判定与账本**（纯函数）。
///
/// 官方灾害预警是气象台**临时发布**的，实测 `issuedTime == onsetTime`（零提前量），
/// 本地预排闹钟无从预知，只能定期联网去问。真正的轮询发生在后台 isolate
/// （`data/background/`），那里没有 Riverpod 容器、没有 UI，也不允许崩。
///
/// 所以把「开关判断 / 新旧预警比对 / seenIds 增删 / 该不该打扰」全部搬到
/// 这里做纯函数：不碰 IO、不碰平台通道、不读时钟（`now` 由调用方传入）。
/// 后台任务只负责「读存储 → 调这里 → 按结果发通知 → 写回账本」。
///
/// 设计约束（与 `change_alert_schedule.dart` 同一风格）：
/// - 纯函数、可单测；
/// - 输入只有模型对象与普通 Map/List，输出只有普通值对象；
/// - **幂等**：同一份预警数据反复跑，第二次起不会重复打扰。
library;

import '../models/location.dart';
import '../models/settings.dart';
import '../models/weather_alert.dart';
import '../policy/s02_weather_change.dart';
import 'change_message.dart';

/// `seenIds` 账本在 SharedPreferences 里的 key（一条 JSON）。
///
/// 值为 `{"<alertId>": <首次见到该预警的 epoch 秒>}`。存「首次见到时刻」
/// 而不是布尔：既要去重，也要靠它做 7 天过期清理（否则记录只增不减）。
const String kAlertPollSeenStoreKey = 'changeAlerts:seenAlertIds';

/// 「上次成功轮询时刻」的 key（一个 epoch 秒字符串）。
///
/// 用于补跑节流：WorkManager 在某些场景会连续唤醒，没有这个记录
/// 就会短时间内重复发请求。
const String kAlertPollLastRunKey = 'changeAlerts:lastPollAt';

/// Worker 的 uniqueName 与 taskName。
///
/// 用同一个字符串：Android 侧 `uniqueName` 决定「同一个任务只排一份」，
/// 而 `taskName` 是 Dart 回调里拿到的名字。两处一致最不容易出错。
const String kAlertPollTaskName = 'qinglanAlertsPoll';

/// seenIds 的保留时长：7 天。
///
/// 预警本身通常只持续几小时到一天，7 天足够覆盖「同一条预警在数据源里
/// 反复出现/短暂消失」的全部情况；再久就纯属占地方。
const int kAlertSeenRetentionSeconds = 7 * 24 * 3600;

/// seenIds 的条数上限（防御性约束：本地存储预算 240KB）。
///
/// 正常情况下 7 天内不可能有这么多条预警；真到这一步说明数据源异常，
/// 保留最近的若干条即可，绝不能让它无限增长。
const int kAlertSeenMaxEntries = 200;

/// 值得打扰用户的最低预警等级：**黄色**。
///
/// 蓝色预警一天能发好几条（大风蓝色、大雾黄色……），全弹出来用户就会
/// 关掉整个开关；黄色及以上才是「需要你现在做点什么」。
const AlertSeverity kAlertPollMinSeverity = AlertSeverity.yellow;

/// 单次轮询最多弹几条通知。
///
/// 一次刷新就可能冒出好几条新预警（暴雨 + 大风 + 地质灾害）。一口气弹 6 条
/// 会把通知栏刷满、也会让用户觉得「这 App 疯了」。超额的那几条**不记账**，
/// 留到下一轮（一小时后）继续弹——这样既不丢信息，也不制造通知洪水。
const int kAlertPollMaxNotificationsPerRun = 3;

/// 一次后台轮询的结论。
class AlertPollOutcome {
  const AlertPollOutcome({
    required this.fresh,
    required this.nextSeen,
    required this.retained,
  });

  /// 本次应当弹通知的新预警（已过滤过期与低等级，按等级降序）。
  final List<WeatherAlert> fresh;

  /// 落盘用的新 seenIds（已做过期清理与条数裁剪）。
  final Map<String, int> nextSeen;

  /// 清理后仍在保留期内的旧记录条数（未计入本次新增）。
  final int retained;

  /// 本次是否应该发通知。
  bool get hasFresh => fresh.isNotEmpty;

  /// 本次新登记进账本的 id 条数（含不值得通知的）。
  ///
  /// 区分「通知了」与「记住了」很重要：一条新出现的蓝色预警不打扰用户，
  /// 但必须记下来，否则它每次轮询都会被当成「新预警」重新评估一遍。
  int get newIdCount => nextSeen.length - retained;

  @override
  String toString() =>
      'AlertPollOutcome(fresh=${fresh.map((WeatherAlert a) => a.id).toList()}, '
      'seen=${nextSeen.length}, retained=$retained)';
}

/// 后台轮询应当做什么（纯函数）。
///
/// 两个开关都要尊重，缺一条就会「用户明明关了还收到通知」：
/// - 总开关 [AppSettings.changeAlertsEnabled] 关 → 整个后台轮询不该跑；
/// - 分类型里关掉了 [WeatherChangeKind.officialAlert] → 预警也不该查。
///
/// 注意 `disabledChangeKinds` 存的是「被关掉」的类型（见 `AppSettings`）。
bool shouldPollOfficialAlerts(AppSettings settings) =>
    settings.changeAlertsEnabled &&
    !settings.disabledChangeKinds.contains(WeatherChangeKind.officialAlert);

/// 后台任务的注册动作（把「要不要启动 Worker」变成可断言的枚举）。
enum AlertPollRegistration {
  /// 需要注册（或保持）周期任务。
  register,

  /// 需要取消周期任务。
  cancel,
}

/// 按当前设置决定注册还是取消（纯函数，供 state 层与测试共用）。
///
/// **1.8.0 起不再是「关提醒就取消任务」**：同一个周期任务现在还要刷新桌面
/// 小组件，而小组件是用户主动钉在桌面上的东西——他关掉「天气提醒」的意思是
/// 「别弹通知」，不是「桌面上的卡片可以停更」。任务内部各自查各自的开关
/// （见 `WidgetRefreshRunner.run` 与 `AlertPollRunner.run`），所以任务常驻
/// 并不会导致「关了提醒还收到通知」。
AlertPollRegistration alertPollRegistrationFor(
  AppSettings settings, {
  bool hasWidget = false,
}) {
  if (shouldPollOfficialAlerts(settings)) return AlertPollRegistration.register;
  // 提醒关了，但桌面上还有小组件 → 任务必须留着给小组件用。
  if (hasWidget) return AlertPollRegistration.register;
  return AlertPollRegistration.cancel;
}

/// 清理过期的 seenIds（纯函数）。
///
/// 规则：`now - firstSeenAt >= retentionSeconds` 的条目丢弃；
/// 时间戳晚于 `now` 的条目（设备时钟被回拨过）同样丢弃——它们永远算不出
/// 合法年龄，留着只会挡住未来真实的新预警。
Map<String, int> pruneSeenAlerts(
  Map<String, int> seen, {
  required int now,
  int retentionSeconds = kAlertSeenRetentionSeconds,
}) {
  final Map<String, int> out = <String, int>{};
  for (final MapEntry<String, int> e in seen.entries) {
    final String id = e.key.trim();
    if (id.isEmpty) continue;
    final int first = e.value;
    if (first > now) continue;
    if (now - first >= retentionSeconds) continue;
    out[id] = first;
  }
  return out;
}

/// 核心判定：拿「本次拉到的预警」与「上次的 seenIds」对账。
///
/// 四条规则：
/// 1. **新 id**（不在 seen 里）→ 若未过期且等级 ≥ [minSeverity]，进
///    [AlertPollOutcome.fresh]，并记进 nextSeen；
/// 2. **新 id 但被 [maxNotifications] 挡在门外** → **不记账**，留到下一轮重弹，
///    这样既不丢信息也不会一次刷满通知栏；
/// 3. **老 id**（已在 seen 里）→ 不打扰，也不刷新首次见到时刻（保住真实年龄，
///    否则「每次轮询都续期」会让记录永不过期）；
/// 4. 已过期（`endAt` 早于 now 且非 0）、等级过低、或**前台已经提醒过**
///    （[suppressedIds] 里有 `alert:<id>`）的新预警 → **只记录、不通知**
///    ——数据源偶尔会把刚过期的预警继续返回，用户也可能刚在应用里看过同一条，
///    这时候再弹一次是纯噪音。
///
/// 结果按「等级降序 → 生效时间升序」排序，保证多条新预警的通知顺序稳定。
AlertPollOutcome reconcileSeenAlerts({
  required List<WeatherAlert> alerts,
  required Map<String, int> seen,
  required int now,
  AlertSeverity minSeverity = kAlertPollMinSeverity,
  Set<String> suppressedIds = const <String>{},
  int retentionSeconds = kAlertSeenRetentionSeconds,
  int maxEntries = kAlertSeenMaxEntries,
  int maxNotifications = kAlertPollMaxNotificationsPerRun,
}) {
  final Map<String, int> next = pruneSeenAlerts(
    seen,
    now: now,
    retentionSeconds: retentionSeconds,
  );
  final int retained = next.length;

  // 先算出所有「新且值得通知」的候选，排序后再按上限截断——
  // 顺序很重要：先截断再排序会让「哪几条被弹出来」取决于数据源顺序。
  final List<WeatherAlert> candidates = <WeatherAlert>[];
  final List<String> recordOnly = <String>[];

  for (final WeatherAlert alert in alerts) {
    final String id = alert.id.trim();
    // 没有 id 就无法去重：宁可不提醒，也不要每次轮询都弹一遍。
    if (id.isEmpty) continue;
    if (next.containsKey(id)) continue;

    final bool expired = alert.endAt > 0 && alert.endAt < now;
    // 前台已经提醒过的预警（`changeAlerts:notified` 里的 `alert:<id>`）：
    // 后台不该再弹一次。用户刚在应用里看到「暴雨橙色预警」，一小时后
    // 后台又推一遍同一句话，是最典型的「这功能不靠谱」。
    final bool alreadyNotified = suppressedIds.contains(alertDedupeKey(alert));
    if (expired ||
        alreadyNotified ||
        alert.severity.weight < minSeverity.weight) {
      recordOnly.add(id);
      continue;
    }
    candidates.add(alert);
  }

  candidates.sort((WeatherAlert a, WeatherAlert b) {
    final int bySeverity = b.severity.weight.compareTo(a.severity.weight);
    if (bySeverity != 0) return bySeverity;
    return a.startAt.compareTo(b.startAt);
  });

  final int cap = maxNotifications <= 0
      ? candidates.length
      : maxNotifications;
  final List<WeatherAlert> fresh = candidates.take(cap).toList();

  // 只有「低等级/已过期」（本来就决定不打扰）的才记账；
  // 被上限挡住的**不记账**，下一轮继续尝试。
  for (final String id in recordOnly) {
    next[id] = now;
  }
  for (final WeatherAlert alert in fresh) {
    next[alert.id.trim()] = now;
  }

  return AlertPollOutcome(
    fresh: fresh,
    nextSeen: _trimToMaxEntries(next, maxEntries),
    retained: retained,
  );
}

/// 只保留最新（首次见到时刻最大）的 [maxEntries] 条。
Map<String, int> _trimToMaxEntries(Map<String, int> seen, int maxEntries) {
  if (maxEntries <= 0 || seen.length <= maxEntries) return seen;
  final List<MapEntry<String, int>> entries = seen.entries.toList()
    ..sort((MapEntry<String, int> a, MapEntry<String, int> b) {
      final int byTime = b.value.compareTo(a.value);
      if (byTime != 0) return byTime;
      return a.key.compareTo(b.key);
    });
  return <String, int>{
    for (final MapEntry<String, int> e in entries.take(maxEntries)) e.key: e.value,
  };
}

/// 官方预警 → 一条通知的标题/正文（纯函数，与前台共用同一套文案）。
///
/// 复用 `change_message.dart` 的 `changeAlertTitle/changeAlertBody`，
/// 把预警标题（如「暴雨橙色预警」）作为括号里的具体数值，
/// 这样锁屏上就能直接看出是哪一档预警，不必点进来。
ChangeMessage alertPollMessage(WeatherAlert alert) => buildChangeMessage(
  titleKey: 'changeAlertTitle',
  bodyKey: 'changeAlertBody',
  valueText: alert.title,
);

/// 预警 → 前台同一套 [WeatherChange]（复用通知 id 分配与文案逻辑）。
///
/// 后台也走这个转换，是为了「后台弹的那条」与「前台判定出的那条」
/// 在文案、级别、id 段上完全一致，用户分辨不出两个来源。
WeatherChange alertPollChange(WeatherAlert alert, {String cityId = ''}) =>
    WeatherChange(
      kind: WeatherChangeKind.officialAlert,
      severity: alert.severity.weight >= AlertSeverity.orange.weight
          ? WeatherChangeSeverity.urgent
          : WeatherChangeSeverity.warning,
      // 预警没有提前量：发生时刻就是发布时刻（缺失时退回生效时刻）。
      atEpoch: alert.issuedAt ?? alert.startAt,
      titleKey: 'changeAlertTitle',
      bodyKey: 'changeAlertBody',
      valueText: alert.title,
      dedupeKey: alertDedupeKey(alert),
      cityId: cityId,
    );

/// 预警去重键：`alert:<id>`（与前台判定层完全一致）。
String alertDedupeKey(WeatherAlert alert) => 'alert:${alert.id}';

// ---------------------------------------------------------------------------
// 轮询节流与城市选择
// ---------------------------------------------------------------------------

/// 两次轮询之间至少间隔多久（秒）。
///
/// WorkManager 在设备刚开机、应用被强制停止后重新入队等场景会**补跑**，
/// 可能短时间内连续唤醒。补跑没有意义（预警发布又不是每秒一条），
/// 但每次都是一次真实 HTTP 请求，白烧额度还费电。
const int kAlertPollMinIntervalSeconds = 20 * 60;

/// 本轮是否应当跳过（距上次成功轮询不足 [minIntervalSeconds]）。
///
/// [lastRunAt] 为 null = 从未跑过，不跳过。
/// 时间戳晚于 now（设备时钟回拨）时同样跳过：否则会一直「刚跑过」，
/// 直到时钟追上——这恰好是回拨时最想要的行为（别乱刷）。
bool shouldSkipAlertPoll({
  int? lastRunAt,
  required int now,
  int minIntervalSeconds = kAlertPollMinIntervalSeconds,
}) {
  if (lastRunAt == null) return false;
  final int delta = now - lastRunAt;
  return delta < minIntervalSeconds;
}

/// 选出后台轮询要用的城市。
///
/// 优先级：当前选中城市 → 城市列表第一个 → 设置里的默认城市（`home`）。
/// 全都没有时返回 null（后台任务据此安静退出，绝不用 (0,0) 去查
/// 几内亚湾的天气）。
///
/// 只返回坐标合法的城市：`isNullIsland`（模拟器/定位失败的哨兵值）在
/// 前台有专门的降级链路，后台没有，直接跳过最省事。
Location? pickAlertPollLocation({
  required List<Location> cities,
  String? currentId,
  Location? home,
}) {
  bool usable(Location? l) =>
      l != null &&
      l.lat >= -90 &&
      l.lat <= 90 &&
      l.lon >= -180 &&
      l.lon <= 180 &&
      !(l.lat == 0 && l.lon == 0);

  if (currentId != null) {
    for (final Location c in cities) {
      if (c.id == currentId && usable(c)) return c;
    }
  }
  for (final Location c in cities) {
    if (usable(c)) return c;
  }
  return usable(home) ? home : null;
}

