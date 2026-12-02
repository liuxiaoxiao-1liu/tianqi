/// S-3 突变通知的**排程规划与账本**（纯函数）。
///
/// 把「判定结果」翻译成「对系统闹钟的具体动作」：
/// - 每条突变有一个**事件键**（`kind + cityId`，不含时间）作为身份；
/// - 通知 id 由事件键稳定散列 + 线性探测分配，落在 2001–2990；
/// - 每次刷新不是「全取消再全排」，而是拿**期望集合**和**账本**做对账
///   （reconcile）：该撤的撤、该排的排、没变的留着。
///
/// 全部是纯函数/纯数据：不碰平台通道、不读时钟，
/// `data/notifications/flutter_local_notifier.dart` 只负责照着计划执行。
library;

import '../policy/s02_weather_change.dart';
import 'change_alert_policy.dart';

/// 突变通知的 id 段起点（每日通知是 1001，绝不能覆盖）。
///
/// 段位 2001–2990 共 990 个槽位：既远离每日通知的 1001，
/// 也远离 3001 之后留给其他模块的段。
const int kChangeAlertIdBase = 2001;

/// 突变通知 id 段的末尾（含）。
const int kChangeAlertIdMax = 2990;

/// 槽位数量（= Max − Base + 1 = 990）。
const int kChangeAlertSlotCount = kChangeAlertIdMax - kChangeAlertIdBase + 1;

/// 发生时刻漂移多少秒以内视为「同一个时刻」，不必重排。
///
/// 15 分钟 = 与最短刷新间隔一致：数据在桶内抖动不会让闹钟反复重排。
const int kChangeAlertReplanDriftSeconds = 900;

/// 允许的最大「往后推」幅度（2 小时）。
///
/// 事件时刻**变得更晚**且差距小于这个值时，保留账本里更早的那个时刻。
/// 否则会出现「每次刷新都往后推 10 分钟 → 永远等不到触发」的活锁。
const int kChangeAlertMaxPostponeSeconds = 2 * 3600;

/// 突变通知的 Android 渠道 id。
///
/// **带 `_v2` 后缀是硬需求，不是版本洁癖**：Android 的渠道重要性一旦创建
/// 就不可修改（`NotificationManager.createNotificationChannel` 只对同名渠道
/// 更新名称/描述，importance 被系统锁死）。1.8.0 之前这个渠道是
/// `change_alerts`，重要性 high 但用户装上后仍可能被系统记为默认档；
/// 要让「弹大横幅」真的生效，只能换一个新 id 重建渠道，并把旧渠道删掉。
const String kChangeAlertChannelId = 'change_alerts_v2';

/// 已被 1.8.0 取代的旧渠道 id（仅用于删除，不用于排程）。
///
/// 留着它是为了让升级上来的用户不在系统设置里看到两个同名渠道。
const String kLegacyChangeAlertChannelId = 'change_alerts';

/// 突变通知的 Android 渠道名称。
const String kChangeAlertChannelName = '天气提醒';

/// 突变通知的 Android 渠道说明。
const String kChangeAlertChannelDescription =
    '下雨、骤降温、大风、起雾等天气突变前提前提醒';

/// 稳定散列（FNV-1a 32 位）。
///
/// **不能用 `String.hashCode`**：Dart 只保证同一进程内一致，跨版本/跨运行不保证，
/// 而通知 id 要写进账本并在下次启动时对得上。
int changeAlertStableHash(String value) {
  var hash = 0x811c9dc5;
  for (final int unit in value.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xFFFFFFFF;
  }
  return hash;
}

/// 账本里的一条：某个事件键当前占用哪一号、排在什么时候。
class ChangeAlertBookEntry {
  const ChangeAlertBookEntry({
    required this.eventKey,
    required this.id,
    required this.atEpoch,
  });

  final String eventKey;

  /// 通知 id（2001–2990）。
  final int id;

  /// 已排的触发时刻（epoch 秒）；立即类事件存发生时刻。
  final int atEpoch;

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'at': atEpoch,
  };

  static ChangeAlertBookEntry? fromJson(String eventKey, Object? raw) {
    if (raw is! Map) return null;
    final Object? id = raw['id'];
    final Object? at = raw['at'];
    if (id is! num || at is! num) return null;
    return ChangeAlertBookEntry(
      eventKey: eventKey,
      id: id.toInt(),
      atEpoch: at.toInt(),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ChangeAlertBookEntry &&
      other.eventKey == eventKey &&
      other.id == id &&
      other.atEpoch == atEpoch;

  @override
  int get hashCode => Object.hash(eventKey, id, atEpoch);

  @override
  String toString() => 'ChangeAlertBookEntry($eventKey, #$id, at=$atEpoch)';
}

/// 已排闹钟的账本：`eventKey → (id, atEpoch)`。
///
/// 这是「系统里现在到底有哪些突变闹钟」的唯一真相来源。有了它，
/// 每次刷新才能只撤「这次不再需要」的那些，而不是无脑全清、
/// 也不会因为数据里某类突变消失而留下一个到点照响的幽灵闹钟。
class ChangeAlertBook {
  const ChangeAlertBook([Map<String, ChangeAlertBookEntry>? entries])
    : _entries = entries ?? const <String, ChangeAlertBookEntry>{};

  final Map<String, ChangeAlertBookEntry> _entries;

  Map<String, ChangeAlertBookEntry> get entries => _entries;

  bool get isEmpty => _entries.isEmpty;

  int get length => _entries.length;

  ChangeAlertBookEntry? operator [](String eventKey) => _entries[eventKey];

  int? idOf(String eventKey) => _entries[eventKey]?.id;

  /// 账本里已被占用的 id 集合。
  Set<int> get usedIds =>
      _entries.values.map((ChangeAlertBookEntry e) => e.id).toSet();

  Map<String, Object?> toJson() => <String, Object?>{
    for (final MapEntry<String, ChangeAlertBookEntry> e in _entries.entries)
      e.key: e.value.toJson(),
  };

  static ChangeAlertBook fromJson(Object? raw) {
    if (raw is! Map) return const ChangeAlertBook();
    final out = <String, ChangeAlertBookEntry>{};
    for (final MapEntry<Object?, Object?> e in raw.entries) {
      final String key = e.key.toString();
      final ChangeAlertBookEntry? entry = ChangeAlertBookEntry.fromJson(
        key,
        e.value,
      );
      if (entry != null) out[key] = entry;
    }
    return ChangeAlertBook(out);
  }

  @override
  String toString() => 'ChangeAlertBook(${_entries.values.toList()})';
}

/// id 分配器：事件键 → 稳定槽位，撞槽时线性探测下一个空槽。
///
/// 分配结果只取决于「事件键 + 账本里已占的槽」，因此：
/// - 同一事件反复重排 → 同一 id（覆盖而不是堆叠）；
/// - 不同事件（含不同城市同类突变）→ 不同 id，互不吃掉。
class ChangeAlertIdAllocator {
  ChangeAlertIdAllocator(ChangeAlertBook book) : _book = book;

  final ChangeAlertBook _book;
  final Map<String, int> _assigned = <String, int>{};

  int allocate(String eventKey) {
    final int? cached = _assigned[eventKey] ?? _book.idOf(eventKey);
    if (cached != null) {
      _assigned[eventKey] = cached;
      return cached;
    }
    final Set<int> taken = <int>{..._book.usedIds, ..._assigned.values};
    final int start =
        kChangeAlertIdBase +
        (changeAlertStableHash(eventKey) % kChangeAlertSlotCount);
    for (var step = 0; step < kChangeAlertSlotCount; step++) {
      final int candidate =
          kChangeAlertIdBase +
          ((start - kChangeAlertIdBase + step) % kChangeAlertSlotCount);
      if (!taken.contains(candidate)) {
        _assigned[eventKey] = candidate;
        return candidate;
      }
    }
    // 990 个槽全被占：极端情况退回起点（覆盖一条，总比排不上好）。
    _assigned[eventKey] = start;
    return start;
  }
}

/// 事件键的**首选**槽位（哈希直落，不做探测）。
///
/// 只用于「单独立即弹一条」这类拿不到账本的场景；正常排程请走
/// [ChangeAlertIdAllocator]（它会避开已被占用的槽）。
int changeAlertIdOf(String eventKey) =>
    kChangeAlertIdBase + (changeAlertStableHash(eventKey) % kChangeAlertSlotCount);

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

  /// 通知 id（2001–2990）。
  final int id;

  final ChangeAlertMode mode;

  /// 定时模式的触发时刻；[ChangeAlertMode.immediate] 时为 null。
  final int? atEpoch;

  /// 事件键（账本主键）。
  String get eventKey => change.eventKey;

  /// 用于比较「时刻有没有变」的取值（立即类退回发生时刻）。
  int get effectiveAt => atEpoch ?? change.atEpoch;

  @override
  String toString() =>
      'ChangeAlertPlan(#$id, ${change.kind.name}, ${mode.name}'
      '${atEpoch == null ? '' : ', at=$atEpoch'})';
}

/// 把判定结果翻译成执行计划（含 id 分配）。
///
/// 规则（顺序即优先级）：
/// 1. 严重度不足（`info`）→ 直接丢弃；
/// 2. 提前量为 0 的类型（官方预警）→ 立即展示，没有「提前」可言；
/// 3. 提醒时刻 <= [now] → 已经来不及了，跳过（不补发陈旧提醒）；
/// 4. 其余 → 定时排程。
///
/// [book] 提供既有 id，保证同一事件重排时 id 不变。
List<ChangeAlertPlan> planChangeAlerts(
  Iterable<WeatherChange> changes, {
  required int now,
  ChangeAlertBook book = const ChangeAlertBook(),
}) {
  final ChangeAlertIdAllocator allocator = ChangeAlertIdAllocator(book);
  final List<ChangeAlertPlan> plans = <ChangeAlertPlan>[];
  for (final WeatherChange change in changes) {
    if (!shouldNotifyChange(change)) continue;
    final int lead = kNotifyLeadSeconds[change.kind] ?? 0;
    if (lead == 0) {
      plans.add(
        ChangeAlertPlan(
          change: change,
          id: allocator.allocate(change.eventKey),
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
        id: allocator.allocate(change.eventKey),
        mode: ChangeAlertMode.scheduled,
        atEpoch: at,
      ),
    );
  }
  return plans;
}

/// 对账结果：该撤的、该排的、以及对账后的新账本。
class ChangeAlertReconcile {
  const ChangeAlertReconcile({
    required this.toCancel,
    required this.toSchedule,
    required this.nextBook,
    required this.kept,
  });

  /// 账本里有、但本次不再需要的条目（要取消它们的 id）。
  final List<ChangeAlertBookEntry> toCancel;

  /// 需要新排或重排的计划。
  final List<ChangeAlertPlan> toSchedule;

  /// 对账后应该落盘的账本。
  final ChangeAlertBook nextBook;

  /// 保持不变（没动系统闹钟）的条目数。
  final int kept;

  bool get isNoop => toCancel.isEmpty && toSchedule.isEmpty;
}

/// 对账：期望集合 vs 已排账本。
///
/// 四条规则：
/// 1. 账本有、期望没有 → **撤销**（类型被关掉 / 预报改了 / 事件已过期）；
/// 2. 期望有、账本没有 → **新排**；
/// 3. 两边都有，但触发时刻漂移 ≥ [kChangeAlertReplanDriftSeconds] → **重排**
///    （同一个 id，覆盖旧闹钟）；
/// 4. 两边都有且时刻几乎没变 → **不动**（避免每次刷新都动系统闹钟）。
///
/// 另外一条防抖：事件时刻变得**更晚**且差距 < [kChangeAlertMaxPostponeSeconds]
/// 时保留账本里更早的时刻——否则「每次刷新都往后推」会让闹钟永远不触发。
ChangeAlertReconcile reconcileChangeAlerts({
  required List<ChangeAlertPlan> desired,
  required ChangeAlertBook book,
}) {
  final Map<String, ChangeAlertPlan> desiredByKey =
      <String, ChangeAlertPlan>{};
  for (final ChangeAlertPlan plan in desired) {
    // 同一次判定里不该出现同一事件两次；真出现就取第一条，避免重复排。
    desiredByKey.putIfAbsent(plan.eventKey, () => plan);
  }

  final List<ChangeAlertBookEntry> toCancel = <ChangeAlertBookEntry>[
    for (final ChangeAlertBookEntry entry in book.entries.values)
      if (!desiredByKey.containsKey(entry.eventKey)) entry,
  ];

  final List<ChangeAlertPlan> toSchedule = <ChangeAlertPlan>[];
  final Map<String, ChangeAlertBookEntry> next =
      <String, ChangeAlertBookEntry>{};
  var kept = 0;

  for (final ChangeAlertPlan plan in desiredByKey.values) {
    final String key = plan.eventKey;
    final ChangeAlertBookEntry? old = book[key];
    if (old == null) {
      toSchedule.add(plan);
      next[key] = ChangeAlertBookEntry(
        eventKey: key,
        id: plan.id,
        atEpoch: plan.effectiveAt,
      );
      continue;
    }
    final int drift = (plan.effectiveAt - old.atEpoch).abs();
    final bool postponedButTooSoon =
        plan.effectiveAt > old.atEpoch &&
        plan.effectiveAt - old.atEpoch < kChangeAlertMaxPostponeSeconds;
    if (drift < kChangeAlertReplanDriftSeconds || postponedButTooSoon) {
      // 抖动，或者「只往后挪了一点点」——保持原样。
      next[key] = old;
      kept++;
      continue;
    }
    toSchedule.add(plan);
    next[key] = ChangeAlertBookEntry(
      eventKey: key,
      id: plan.id,
      atEpoch: plan.effectiveAt,
    );
  }

  return ChangeAlertReconcile(
    toCancel: toCancel,
    toSchedule: toSchedule,
    nextBook: ChangeAlertBook(next),
    kept: kept,
  );
}
