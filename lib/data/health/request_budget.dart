import '../../core/clock.dart';

/// E-04 流量与配额预算（单设备侧节流）。
///
/// 设计文档 §5.1 / 契约 §9：
/// - 日请求数/设备 ≤ 100；
/// - 手动刷新 ≤ 10 次/分钟；
/// - S-04：5 分钟内同 key 请求 > 3 次 → 本地节流。
class RequestBudget {
  RequestBudget({
    required this.clock,
    this.maxPerMinute = 10,
    this.maxPerDay = 100,
  });

  final Clock clock;
  final int maxPerMinute;
  final int maxPerDay;

  final List<int> _globalTimestamps = [];
  final Map<String, List<int>> _keyTimestamps = {};
  int _dayStart = -1;
  int _dayCount = 0;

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
    _dayCount++;
    _globalTimestamps.add(now);
    (_keyTimestamps[key] ??= []).add(now);
  }

  int get todayCount => _dayCount;

  void _rollDay(int now) {
    final dayStart = (now ~/ 86400) * 86400;
    if (_dayStart != dayStart) {
      _dayStart = dayStart;
      _dayCount = 0;
    }
  }
}
