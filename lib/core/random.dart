import 'dart:collection';
import 'dart:math' as math;

/// 可注入随机源（C-05 的 equal-jitter 需要可复现）。
abstract class RandomProvider {
  /// [0, 1) 均匀分布。
  double next();
}

/// 生产实现：固定种子的伪随机（同一次运行内不需要真随机）。
class SeededRandomProvider implements RandomProvider {
  SeededRandomProvider([int seed = 0]) : _rng = math.Random(seed);

  final math.Random _rng;

  @override
  double next() => _rng.nextDouble();
}

/// 测试实现：按预设序列返回，序列耗尽后循环。
class FixedRandom implements RandomProvider {
  FixedRandom(List<double> values) : _values = Queue.of(values);

  final Queue<double> _values;

  @override
  double next() {
    if (_values.isEmpty) return 0.5;
    final v = _values.removeFirst();
    _values.add(v);
    return v;
  }
}

/// 纯函数噪声：同样的输入永远得到同样的 [0, 1) 值。
///
/// 用于「要随机但要可复现」的画面细节（比如闪电的节奏抖动）：这类地方不能用
/// 带状态的随机源，否则同一帧重绘两次就会跳。
double hashUnit(int seed) {
  final double v = math.sin(seed * 12.9898) * 43758.5453;
  return v - v.floorToDouble();
}
