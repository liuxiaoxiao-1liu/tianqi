import 'package:timezone/timezone.dart' as tz;

/// T-01 时间基准与本地日界。
///
/// 用途：把「当地墙上时间」与「绝对时刻」彻底分开，避免跨时区/跨夏令时错位。
/// 输入：`t`、IANA 时区名；输出：整点/日界/同日本地日判定。
///
/// 关键决策（docs/03-算法.md）：
/// 1. 请求恒带 `timeformat=unixtime`，响应 time 全是绝对秒；
/// 2. 正常路径一律按 `timezone` 字段查 tzdb，`utc_offset_seconds` 只在缺少 tzdb 时兜底；
/// 3. 禁止 `24 - hour` 写法：DST 日只有 23/25 小时，剩余时长一律 `end - now`。
class TimeBase {
  TimeBase({int? fallbackOffsetSeconds})
    : _fallbackOffset = fallbackOffsetSeconds;

  /// tzdb 缺失/名字非法时的固定偏移（降级路径，会打点上报）。
  final int? _fallbackOffset;

  tz.Location? _location(String tzName) {
    try {
      return tz.getLocation(tzName);
    } catch (_) {
      return null;
    }
  }

  /// 该时刻的 UTC 偏移秒（DST 安全）。
  int offsetAt(int t, String tzName) {
    final loc = _location(tzName);
    if (loc == null) return _fallbackOffset ?? 0;
    return loc.timeZone(t * 1000).offset.inSeconds;
  }

  /// 当前整点（墙上时间对齐，返回绝对秒）。
  int hourStart(int t, String tzName) {
    final off = offsetAt(t, tzName);
    return ((t + off) ~/ 3600) * 3600 - off;
  }

  /// 当地日界（00:00 的绝对秒）。
  int localDayStart(int t, String tzName) {
    final off = offsetAt(t, tzName);
    return ((t + off) ~/ 86400) * 86400 - off;
  }

  /// 两个时刻是否同一当地日（不是「相差 < 24h」）。
  bool isSameLocalDay(int a, int b, String tzName) =>
      localDayStart(a, tzName) == localDayStart(b, tzName);

  /// 当地墙上时间的小时（0–23）与分钟。
  ({int hour, int minute}) wallClock(int t, String tzName) {
    final off = offsetAt(t, tzName);
    final wall = (t + off) % 86400;
    return (hour: wall ~/ 3600, minute: (wall % 3600) ~/ 60);
  }

  /// 当地墙上时间的「小时」浮点（U-02 渐变用，按分钟精度）。
  double localHourFraction(int t, String tzName) {
    final c = wallClock(t, tzName);
    return c.hour + c.minute / 60.0;
  }

  /// `HH:mm`。
  String hhmm(int t, String tzName) {
    final c = wallClock(t, tzName);
    return '${c.hour.toString().padLeft(2, '0')}:${c.minute.toString().padLeft(2, '0')}';
  }

  /// `MM-DD`。
  String mmdd(int t, String tzName) {
    final off = offsetAt(t, tzName);
    final days = (t + off) ~/ 86400;
    final date = DateTime.fromMillisecondsSinceEpoch(
      days * 86400 * 1000,
      isUtc: true,
    );
    return '${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }

  /// `MM-DD HH:mm`。
  String mmddhhmm(int t, String tzName) =>
      '${mmdd(t, tzName)} ${hhmm(t, tzName)}';

  /// 距日界还有多少秒。
  ///
  /// 不能写 `localDayStart + 86400 - t`：DST 切换日只有 23 或 25 小时，
  /// 春季跃变日**切换之前**的 01:00 距次日 00:00 只有 79200 秒而不是 82800。
  /// 这里向前探索真实的「下一个当地 00:00」。
  int secondsUntilDayEnd(int t, String tzName) {
    final dayStart = localDayStart(t, tzName);
    var candidate = dayStart + 82800; // 23h：DST 日最短的一天
    final limit = dayStart + 86400 + 3600; // 25h + 1h 余量
    while (candidate < limit && localDayStart(candidate, tzName) == dayStart) {
      candidate += 3600;
    }
    return candidate - t;
  }

  /// 当地星期（1 = 周一 … 7 = 周日），用 tzdb 偏移而非设备时区。
  int localWeekday(int t, String tzName) {
    final off = offsetAt(t, tzName);
    final days = (t + off) ~/ 86400;
    // 1970-01-01 是周四（=4）。
    return ((days + 4 - 1) % 7 + 7) % 7 + 1;
  }
}
