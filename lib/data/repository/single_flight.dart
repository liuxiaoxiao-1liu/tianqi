/// C-04 请求去重（single-flight）。
///
/// 进入页面时「下拉刷新 + 预取 + 定时刷新」可能同时触发同一 key 的请求：
/// 并发 3 次只应打一次网络。
class SingleFlight {
  SingleFlight();

  final Map<String, Future<dynamic>> _inflight = {};

  int get inflightCount => _inflight.length;

  bool isInflight(String key) => _inflight.containsKey(key);

  Future<T> run<T>(String key, Future<T> Function() fetch) {
    final existing = _inflight[key];
    if (existing != null) {
      return existing.then((value) => value as T);
    }

    late Future<T> future;
    try {
      future = fetch();
    } catch (e) {
      // fetch 同步抛异常也要清理，避免 key 永久占用（C-04 边界）。
      return Future<T>.error(e);
    }

    _inflight[key] = future;
    return future.whenComplete(() => _inflight.remove(key));
  }

  void clear() => _inflight.clear();
}
