import '../models/minutely_point.dart';

/// 降水临近状态（W-14）。
enum PrecipState { none, starting, ongoing, ending }

class PrecipNowcast {
  const PrecipNowcast({required this.state, this.at});

  final PrecipState state;

  /// 状态切换时刻（epoch 秒）：starting 为开始时刻，ending 为结束时刻。
  final int? at;

  bool get isRainImminent =>
      state == PrecipState.starting || state == PrecipState.ongoing;
}

/// W-14 未来 1 小时降水临近判定（含滞后）。
///
/// 取从 now 起连续 6 个 15 分钟点（90 分钟）。
/// 湿点 = p >= 0.1mm；可能湿点 = prob >= 50 且 p >= 0.05mm。
/// **滞后设计**：要求连续 2 点才切换状态（等价于最小持续时间的迟滞比较器），
/// 避免模型抖动让提示在「即将下雨／没有雨」之间来回闪。
PrecipNowcast precipNowcast({
  required List<MinutelyPoint> points,
  required int now,
}) {
  if (points.isEmpty) return const PrecipNowcast(state: PrecipState.none);

  // now 落在 15 分钟格中间时，取包含 now 的格作为第 0 点。
  var start = 0;
  for (var i = 0; i < points.length; i++) {
    if (points[i].time <= now) {
      start = i;
    } else {
      break;
    }
  }
  final window = points.skip(start).take(6).toList();
  if (window.length < 2) {
    // 不足 2 点无法做滞后判定：用单点直判，宁可不报。
    return const PrecipNowcast(state: PrecipState.none);
  }

  final wet = window.map(_isWet).toList();
  final maybeWet = window.map(_isMaybeWet).toList();

  if (wet[0]) {
    // 找未来第一个「连续 2 个干点」的起点
    for (var j = 1; j < window.length - 1; j++) {
      if (!wet[j] && !wet[j + 1]) {
        return PrecipNowcast(state: PrecipState.ending, at: window[j].time);
      }
    }
    return const PrecipNowcast(state: PrecipState.ongoing);
  }

  // 当前不湿：找「连续 2 个湿点」段
  for (var j = 0; j < window.length - 1; j++) {
    if (wet[j] && wet[j + 1]) {
      return PrecipNowcast(state: PrecipState.starting, at: window[j].time);
    }
  }

  // 概率兜底：可能湿点 >= 2 个
  final maybeCount = maybeWet.where((e) => e).length;
  if (maybeCount >= 2) {
    final first = maybeWet.indexOf(true);
    return PrecipNowcast(state: PrecipState.starting, at: window[first].time);
  }

  return const PrecipNowcast(state: PrecipState.none);
}

bool _isWet(MinutelyPoint p) => p.precipMm >= 0.1;

/// 概率高但降水量极小：按降水量判，不报雨（W-14 边界）。
bool _isMaybeWet(MinutelyPoint p) => p.probPct >= 50 && p.precipMm >= 0.05;
