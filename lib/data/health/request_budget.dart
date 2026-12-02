import 'dart:convert';

import '../../core/clock.dart';
import '../cache/key_value_store.dart';

/// E-04 流量与配额预算（单设备侧节流）。
///
/// docs/05-接口与数据契约.md：
/// - 日请求数/设备 ≤ 100（**这是下限保护，不是固定值**，见 [configureForInterval]）；
/// - 手动刷新 ≤ 10 次/分钟；
/// - 5 分钟内同 key 请求 > 3 次 → 本地节流。
///
/// P1-1 修正：固定 100 次/天与「每轮若干分区 × 15 分钟档」直接冲突——
/// 96 轮 × 6 分区 = 576 次，4 小时就会把日额度烧完，之后整个下午静默停刷
/// （生活指数移除后每轮 5 分区，15 分钟档日上限 520）。
/// 现在日上限由「刷新间隔 × 分区数 + 手动余量」推导，15 分钟档连续挂 24h 不再触发
/// `local_throttle`；经济下界仍是 100 次/天（防止把间隔调得极短时失控）。
///
/// **持久化（1.5.0）**：`_dayCount` / `_monthCount` 通过 [restore] / [flush] 落到本机
/// 键值存储。此前只在内存里，杀进程重开就归零——「硬上限」在最需要它的场景
/// （用户狂刷）下反而失效。计数只含数字，不含任何坐标或查询内容。
///
/// **日界（1.5.0）**：改用**当地日**（[kBudgetTimezone]）而不是 UTC 日。
/// 原实现按 UTC 切日，北京时间用户要到 08:00 才换新的一天。
///
/// **月界（1.5.0）**：改用**自然月**。原实现是 `(now ~/ 86400) ~/ 28` 的
/// 28 天块，既不对齐自然月、周期也不固定，诊断包里显示的数字没有意义。
class RequestBudget {
  RequestBudget({
    required this.clock,
    this.maxPerMinute = 10,
    this.maxPerDay = 100,
    this.sectionsPerCycle = 5,
    this.store,
    this.timezone = kBudgetTimezone,
  });

  final Clock clock;
  final int maxPerMinute;

  /// 每轮刷新实际发出的分区请求数（forecast / aqi / minutely / alerts / aqiTrend）。
  final int sectionsPerCycle;

  /// 计数持久化用的键值存储；为 null 时退化为纯内存（测试/桌面）。
  final KeyValueStore? store;

  /// 日界使用的时区。本项目面向国内城市，固定东八区即可（无夏令时）。
  final String timezone;

  /// 手动刷新、切城市、启动突发的余量（次/天）。
  static const int manualReserve = 40;

  /// 日上限：由 [configureForInterval] 推导，构造时给默认值便于测试。
  int maxPerDay;

  final List<int> _globalTimestamps = [];
  final Map<String, List<int>> _keyTimestamps = {};
  int _dayStart = -1;
  int _dayCount = 0;

  int _monthKey = -1;
  int _monthCount = 0;

  /// 自上次 [flush] 之后是否有变更，避免每 15 分钟都白写一次盘。
  bool _dirty = false;

  /// 按刷新间隔推导日上限（P1-1）：一轮 = [sectionsPerCycle] 个分区请求。
  void configureForInterval(int minutes) {
    final interval = minutes <= 0 ? 15 : minutes;
    final cyclesPerDay = (1440 / interval).ceil();
    final derived = cyclesPerDay * sectionsPerCycle + manualReserve;
    maxPerDay = derived < 100 ? 100 : derived;
  }

  bool get isDailyBudgetExhausted => _dayCount >= maxPerDay;

  /// 当前分钟内的全局请求数（含即将发出的）。
  int get requestsInCurrentMinute {
    final now = clock.now();
    _globalTimestamps.removeWhere((t) => now - t >= 60);
    return _globalTimestamps.length;
  }

  int requestsInFiveMinutesFor(String key) {
    final now = clock.now();
    // 注意：首次出现时必须拿到**可变**列表，否则 removeWhere 会抛 UnsupportedError。
    final list = _keyTimestamps[key] ?? <int>[];
    list.removeWhere((t) => now - t >= 300);
    _keyTimestamps[key] = list;
    return list.length;
  }

  /// 是否应本地节流（不消耗配额）。
  bool shouldThrottle(String key) {
    final now = clock.now();
    _rollDay(now);
    if (_dayCount >= maxPerDay) return true;
    if (requestsInCurrentMinute >= maxPerMinute) return true;
    if (requestsInFiveMinutesFor(key) > 3) return true;
    return false;
  }

  /// 记录一次真正发出的请求。
  void record(String key) {
    final now = clock.now();
    _rollDay(now);
    _rollMonth(now);
    _dayCount++;
    _monthCount++;
    _dirty = true;
    _globalTimestamps.add(now);
    (_keyTimestamps[key] ??= []).add(now);
  }

  int get todayCount => _dayCount;

  /// 本月累计请求数（只用于诊断包，不再参与成本估算）。
  int get monthCount => _monthCount;

  bool get isDirty => _dirty;

  // ---------------- 持久化 ----------------

  static const String _storeKey = 'budget:usage';

  /// 从本机恢复计数。解析失败一律当作全新计数（不能因为一条脏数据就不启动）。
  ///
  /// 恢复后立刻按「现在」重算日/月边界：跨天、跨月启动时旧计数应当作废，
  /// 否则会出现「昨天用满了，今天一开机就停刷」。
  Future<void> restore() async {
    final target = store;
    if (target == null) return;
    try {
      final raw = await target.getString(_storeKey);
      if (raw == null) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      _dayStart = (decoded['dayStart'] as num?)?.toInt() ?? -1;
      _dayCount = (decoded['dayCount'] as num?)?.toInt() ?? 0;
      _monthKey = (decoded['monthKey'] as num?)?.toInt() ?? -1;
      _monthCount = (decoded['monthCount'] as num?)?.toInt() ?? 0;
      // 按「现在」重算边界：同一日/月则保留计数，跨了才归零。
      _rollDay(clock.now());
      _rollMonth(clock.now());
      _dirty = false;
    } catch (_) {
      // 脏数据：当作没有历史计数，但不清 key（下次 flush 会覆盖）。
      _dayCount = 0;
      _monthCount = 0;
    }
  }

  /// 把计数写回本机。没有变更时直接返回（避免高频写盘）。
  Future<void> flush({bool force = false}) async {
    final target = store;
    if (target == null) return;
    if (!_dirty && !force) return;
    try {
      await target.setString(
        _storeKey,
        jsonEncode(<String, Object>{
          'dayStart': _dayStart,
          'dayCount': _dayCount,
          'monthKey': _monthKey,
          'monthCount': _monthCount,
        }),
      );
      _dirty = false;
    } catch (_) {
      // 写失败不阻塞业务：最坏情况是这次重启后计数偏少。
    }
  }

  // ---------------- 时间边界 ----------------

  void _rollDay(int now) {
    final dayStart = _localDayStart(now);
    if (_dayStart != dayStart) {
      _dayStart = dayStart;
      _dayCount = 0;
      _dirty = true;
    }
  }

  void _rollMonth(int now) {
    final month = _yearMonth(now);
    if (_monthKey != month) {
      _monthKey = month;
      _monthCount = 0;
      _dirty = true;
    }
  }

  /// 当地日界（00:00 的绝对秒）。
  ///
  /// 只支持固定偏移（本项目唯一时区是东八区，无夏令时），
  /// 与 `T-01.localDayStart` 同口径；不引 tzdb 是为了让 `data` 层
  /// 的这个热点路径保持零依赖、零 I/O。
  int _localDayStart(int now) {
    final offset = _offsetSeconds;
    return ((now + offset) ~/ 86400) * 86400 - offset;
  }

  /// `year * 12 + month`，自然月编号（month 为 0–11）。
  int _yearMonth(int now) {
    final offset = _offsetSeconds;
    final days = (now + offset) ~/ 86400;
    return yearMonthOfDay(days);
  }

  int get _offsetSeconds => kBudgetUtcOffsetSeconds;

  /// 从「1970-01-01 起的第几天」推到 `year * 12 + month`（不依赖 DateTime，
  /// 以便在纯函数单测里钉死时刻）。
  ///
  /// 用标准的「民用历法 → 儒略日」反算，覆盖 1970–2100，足够本项目使用。
  static int yearMonthOfDay(int daysSinceEpoch) {
    // Howard Hinnant 的 civil_from_days 算法：把 1970-01-01 起的日数
    // 还原成 y/m/d，无需查表、无闰年特判分支错误。
    final z = daysSinceEpoch + 719468;
    final era = (z >= 0 ? z : z - 146096) ~/ 146097;
    final doe = z - era * 146097; // [0, 146096]
    final yoe = (doe - doe ~/ 1460 + doe ~/ 36524 - doe ~/ 146096) ~/ 365;
    final y = yoe + era * 400;
    final doy = doe - (365 * yoe + yoe ~/ 4 - yoe ~/ 100); // [0, 365]
    final mp = (5 * doy + 2) ~/ 153; // [0, 11]
    final m = mp < 10 ? mp + 3 : mp - 9; // [1, 12]
    // 民用历法里 1、2 月属于「上一年」的那一段（Hinnant 算法的固定修正）。
    final year = m <= 2 ? y + 1 : y;
    return year * 12 + (m - 1); // 0–11，便于做自然月编号
  }
}

/// 预算日界时区：东八区（本项目面向国内城市，无夏令时）。
const String kBudgetTimezone = 'Asia/Shanghai';

/// 东八区偏移秒数（[kBudgetTimezone] 的固定偏移）。
const int kBudgetUtcOffsetSeconds = 8 * 3600;
