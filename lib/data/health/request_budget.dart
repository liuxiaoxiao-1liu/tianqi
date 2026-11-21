import '../../core/clock.dart';

/// E-04 流量与配额预算（单设备侧节流）。
///
/// 设计文档 §5.1 / 契约 §9：
/// - 日请求数/设备 ≤ 100（**这是下限保护，不是固定值**，见 [configureForInterval]）；
/// - 手动刷新 ≤ 10 次/分钟；
/// - 5 分钟内同 key 请求 > 3 次 → 本地节流。
///
/// P1-1 修正：固定 100 次/天与「每轮若干分区 × 15 分钟档」直接冲突——
/// 96 轮 × 6 分区 = 576 次，4 小时就会把日额度烧完，之后整个下午静默停刷
/// （生活指数移除后每轮 5 分区，15 分钟档日上限 520）。
/// 现在日上限由「刷新间隔 × 分区数 + 手动余量」推导，15 分钟档连续挂 24h 不再触发
/// `local_throttle`；经济下界仍是 100 次/天（防止把间隔调得极短时失控）。
class RequestBudget {
  RequestBudget({
    required this.clock,
    this.maxPerMinute = 10,
    this.maxPerDay = 100,
    this.sectionsPerCycle = 5,
  });

  final Clock clock;
  final int maxPerMinute;

  /// 每轮刷新实际发出的分区请求数（forecast / aqi / minutely / alerts / aqiTrend）。
  final int sectionsPerCycle;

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
    _globalTimestamps.add(now);
    (_keyTimestamps[key] ??= []).add(now);
  }

  int get todayCount => _dayCount;

  /// 本月累计请求数（只用于诊断包，不再参与成本估算）。
  int get monthCount => _monthCount;

  void _rollDay(int now) {
    final dayStart = (now ~/ 86400) * 86400;
    if (_dayStart != dayStart) {
      _dayStart = dayStart;
      _dayCount = 0;
    }
  }

  void _rollMonth(int now) {
    final month = (now ~/ 86400) ~/ 28;
    if (_monthKey != month) {
      _monthKey = month;
      _monthCount = 0;
    }
  }
}
