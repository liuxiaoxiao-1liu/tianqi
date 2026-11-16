/// 预取优先级（C-10）。
enum TaskPriority {
  /// 当前城市。
  p0,

  /// 列表可见城市。
  p1,

  /// 其余预取。
  p2,
}

/// 一个可调度任务。
class PrefetchTask {
  const PrefetchTask({
    required this.key,
    required this.priority,
    required this.enqueuedAt,
    this.cancelled = false,
  });

  final String key;
  final TaskPriority priority;
  final int enqueuedAt;
  final bool cancelled;

  PrefetchTask cancel() => PrefetchTask(
    key: key,
    priority: priority,
    enqueuedAt: enqueuedAt,
    cancelled: true,
  );

  @override
  String toString() => 'PrefetchTask($key, ${priority.name}, $enqueuedAt)';
}

/// C-10 并发与取消。
///
/// - 并发上限 3；
/// - 切城时取消所有 `priority == P2 && key != newKey` 的任务；
/// - **不取消**已发出请求的网络层，只忽略其结果（避免断开连接的开销与竞态）；
/// - 取消后完成的结果必须丢弃而不是写入缓存（由仓库层的 `cancelled` 判定负责）。
class ConcurrencyPlan {
  const ConcurrencyPlan({required this.queue, required this.concurrency});

  final List<PrefetchTask> queue;
  final int concurrency;
}

/// 计算执行计划：按 优先级 → 入队时间 → key 排序，去掉取消与重复 key。
ConcurrencyPlan planConcurrent({
  required List<PrefetchTask> tasks,
  int concurrency = 3,
}) {
  final seen = <String>{};
  final live = <PrefetchTask>[];
  for (final t in tasks) {
    if (t.cancelled) continue;
    if (!seen.add(t.key)) continue; // 同一 key 只跑一次（去重）
    live.add(t);
  }
  live.sort((a, b) {
    final byPriority = a.priority.index.compareTo(b.priority.index);
    if (byPriority != 0) return byPriority;
    final byTime = a.enqueuedAt.compareTo(b.enqueuedAt);
    if (byTime != 0) return byTime;
    return a.key.compareTo(b.key);
  });
  return ConcurrencyPlan(queue: live, concurrency: concurrency);
}

/// 切城：取消其他城市的 P2 预取，保留 newKey 的在途请求（它正在为当前页面服务）。
List<PrefetchTask> cancelOnCitySwitch({
  required List<PrefetchTask> tasks,
  required String newKey,
}) {
  return tasks
      .map(
        (t) =>
            (t.priority == TaskPriority.p2 && t.key != newKey) ? t.cancel() : t,
      )
      .toList();
}

/// 结果是否应被丢弃（取消后完成的结果不能写缓存）。
bool shouldDiscardResult({
  required PrefetchTask task,
  required String currentKey,
}) =>
    task.cancelled ||
    (task.priority == TaskPriority.p2 && task.key != currentKey);
