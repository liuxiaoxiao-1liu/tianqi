/// E-03 启动预算分解（首帧前各阶段耗时）。
///
/// 预算（docs/03-算法.md）：
/// | 阶段 | 预算 |
/// |---|---|
/// | Engine 初始化 | ≤ 150ms |
/// | 插件注册 | ≤ 50ms |
/// | 缓存读取（首屏所需） | ≤ 60ms（只读当前城市一条） |
/// | 首帧渲染 | ≤ 100ms |
/// | 网络首包 | 不阻塞首帧 |
///
/// 达标条件：有缓存冷启动 ≤ 400ms 到首帧；无缓存 ≤ 1500ms 到「骨架 + 部分真实数据」。
///
/// 用法（main.dart）：
/// ```dart
/// final trace = StartupTrace();
/// trace.mark('begin');
/// ... initializeTimeZones();
/// trace.mark('timezone');
/// ... runApp();
/// trace.mark('firstFrame');   // 在首帧 post-frame 回调里
/// debugPrint(trace.summary().toString());
/// ```
class StartupTrace {
  StartupTrace({this.enabled = true});

  final bool enabled;

  final Map<String, int> _marks = {};
  final List<String> _order = [];

  /// 记录一个阶段的完成时刻（毫秒，单调递增的进程内计时）。
  void mark(String stage) {
    if (!enabled) return;
    _marks[stage] = _nowMs();
    _order.add(stage);
  }

  int? durationMs(String from, String to) {
    final a = _marks[from];
    final b = _marks[to];
    if (a == null || b == null) return null;
    return b - a;
  }

  /// 某个 mark 的序号（第一次记录的位置；越小越早），未记录返回 null。
  ///
  /// 毫秒精度下同一毫秒内的两个 mark `durationMs` 会是 0，
  /// 所以「先后顺序」必须看记录序号而不是时间差（P2-12 测试用）。
  int? markIndex(String stage) {
    final index = _order.indexOf(stage);
    return index < 0 ? null : index;
  }

  /// [a] 是否严格早于 [b]（两者都记录过）。
  bool markedBefore(String a, String b) {
    final ia = markIndex(a);
    final ib = markIndex(b);
    return ia != null && ib != null && ia < ib;
  }

  /// 各阶段耗时：`stage → 距上一阶段的毫秒数`。
  Map<String, int> summary() {
    final out = <String, int>{};
    for (var i = 1; i < _order.length; i++) {
      final prev = _marks[_order[i - 1]];
      final curr = _marks[_order[i]];
      if (prev != null && curr != null) out[_order[i]] = curr - prev;
    }
    return out;
  }

  /// 是否满足「有缓存冷启动 ≤ 400ms」。
  bool meetsCachedBudget() {
    final total = durationMs('begin', 'firstFrame');
    return total == null || total <= 400;
  }

  /// 是否满足「无缓存冷启动 ≤ 1500ms」。
  bool meetsColdBudget() {
    final total = durationMs('begin', 'firstFrame');
    return total == null || total <= 1500;
  }

  static final Stopwatch _stopwatch = Stopwatch()..start();

  static int _nowMs() => _stopwatch.elapsedMicroseconds ~/ 1000;
}

/// P2-12 冷启动埋点的 mark 名（集中定义，避免字符串在 notifier/测试里各写一份）。
class StartupMarks {
  const StartupMarks._();

  /// 读取缓存快照开始（有缓存时首帧的数据来源）。
  static const String cacheReadStart = 'cache_read_start';

  /// 读取缓存快照结束。
  static const String cacheReadEnd = 'cache_read_end';

  /// 第一次把带 `ViewData` 的状态推出去（缓存或网络事件触发的都算）。
  static const String firstFrame = 'first_frame';

  /// 进入 `watchForecast` 网络流之前。
  static const String networkStart = 'network_start';
}

/// 预算常量（供文档与测试引用，避免"预算"散落在注释里）。
class StartupBudget {
  const StartupBudget._();

  static const int engineMs = 150;
  static const int pluginsMs = 50;
  static const int cacheReadMs = 60;
  static const int firstFrameMs = 100;
  static const int cachedColdStartMs = 400;
  static const int uncachedColdStartMs = 1500;
}
