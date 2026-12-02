/// 可注入时钟（时钟一律注入，见 docs/03-算法.md）。
///
/// domain 层禁止调用 `DateTime.now()`，一切「现在」由 [Clock] 提供，
/// 测试用 [FixedClock] 把时间钉死。
abstract class Clock {
  /// 当前时刻，epoch 秒（UTC）。
  int now();
}

/// 生产实现。
class SystemClock implements Clock {
  const SystemClock();

  @override
  int now() => DateTime.now().millisecondsSinceEpoch ~/ 1000;
}

/// 测试实现：可手动推进。
class FixedClock implements Clock {
  FixedClock(this._now);

  int _now;

  @override
  int now() => _now;

  void set(int epochSeconds) => _now = epochSeconds;

  void advance(int seconds) => _now += seconds;
}
