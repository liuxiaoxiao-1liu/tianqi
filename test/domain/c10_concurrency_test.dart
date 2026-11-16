// C-10 并发与取消（04 §C-10）。
//
// 断言：并发上限 3；切城 P2 取消；同 key 去重；取消结果丢弃。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/policy/c10_concurrency.dart';

const int kNow = 1794671100;

PrefetchTask task(String key, TaskPriority p, {int at = kNow, bool cancelled = false}) =>
    PrefetchTask(key: key, priority: p, enqueuedAt: at, cancelled: cancelled);

void main() {
  group('C-10 调度计划', () {
    test('并发上限默认 3', () {
      final plan = planConcurrent(tasks: [task('a', TaskPriority.p0)]);
      expect(plan.concurrency, 3);
    });

    test('按 优先级 → 入队时间 → key 排序', () {
      final plan = planConcurrent(tasks: [
        task('p2-a', TaskPriority.p2, at: 3),
        task('p0-b', TaskPriority.p0, at: 2),
        task('p1-c', TaskPriority.p1, at: 1),
        task('p1-a', TaskPriority.p1, at: 1),
        task('p0-a', TaskPriority.p0, at: 5),
      ]);
      expect(plan.queue.map((t) => t.key), ['p0-b', 'p0-a', 'p1-a', 'p1-c', 'p2-a']);
    });

    test('同一 key 重复入队只留一次（去重）', () {
      final plan = planConcurrent(tasks: [
        task('x', TaskPriority.p0, at: 1),
        task('x', TaskPriority.p2, at: 2),
      ]);
      expect(plan.queue, hasLength(1));
      expect(plan.queue.single.key, 'x');
      expect(plan.queue.single.priority, TaskPriority.p0);
    });

    test('已取消任务不进队列', () {
      final plan = planConcurrent(tasks: [
        task('a', TaskPriority.p0),
        task('b', TaskPriority.p0, cancelled: true),
      ]);
      expect(plan.queue.map((t) => t.key), ['a']);
    });

    test('空任务列表 → 空队列', () {
      expect(planConcurrent(tasks: const []).queue, isEmpty);
    });
  });

  group('C-10 切城取消', () {
    test('取消所有 P2 且 key != newKey 的任务', () {
      final out = cancelOnCitySwitch(
        tasks: [
          task('old', TaskPriority.p2),
          task('new', TaskPriority.p2),
          task('p0', TaskPriority.p0),
          task('p1', TaskPriority.p1),
        ],
        newKey: 'new',
      );
      expect(out.firstWhere((t) => t.key == 'old').cancelled, isTrue);
      expect(out.firstWhere((t) => t.key == 'new').cancelled, isFalse);
      expect(out.firstWhere((t) => t.key == 'p0').cancelled, isFalse);
      expect(out.firstWhere((t) => t.key == 'p1').cancelled, isFalse);
    });

    test('不取消 newKey 的在途请求（它正为当前页面服务）', () {
      final out = cancelOnCitySwitch(tasks: [task('new', TaskPriority.p2)], newKey: 'new');
      expect(out.single.cancelled, isFalse);
    });

    test('切城后 planConcurrent 不再调度被取消的 key（不发请求）', () {
      final after = cancelOnCitySwitch(
        tasks: [task('old', TaskPriority.p2), task('new', TaskPriority.p0)],
        newKey: 'new',
      );
      final plan = planConcurrent(tasks: after);
      expect(plan.queue.map((t) => t.key), ['new']);
    });
  });

  group('C-10 结果丢弃', () {
    test('已取消任务的结果必须丢弃', () {
      expect(
        shouldDiscardResult(
          task: task('old', TaskPriority.p0, cancelled: true),
          currentKey: 'old',
        ),
        isTrue,
      );
    });

    test('P2 且非当前城市 → 丢弃（不写缓存）', () {
      expect(
        shouldDiscardResult(task: task('other', TaskPriority.p2), currentKey: 'now'),
        isTrue,
      );
    });

    test('P0/P1 或当前城市 → 保留', () {
      expect(shouldDiscardResult(task: task('now', TaskPriority.p0), currentKey: 'now'), isFalse);
      expect(shouldDiscardResult(task: task('visible', TaskPriority.p1), currentKey: 'now'), isFalse);
      expect(shouldDiscardResult(task: task('now', TaskPriority.p2), currentKey: 'now'), isFalse);
    });
  });
}
