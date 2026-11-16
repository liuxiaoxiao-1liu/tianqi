/// E-03 启动预算分解（首帧前各阶段耗时）。
///
/// 预算（04 §E-03）：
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
