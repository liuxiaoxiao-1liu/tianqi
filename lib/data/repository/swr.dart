import '../../core/result.dart';
import '../../domain/cache_policy/c02_ttl.dart';
import '../../domain/models/snapshot.dart';

/// C-03 的事件序列。
sealed class SwrEvent<T> {
  const SwrEvent();
}

class SwrFresh<T> extends SwrEvent<T> {
  const SwrFresh(this.section);

  final Section<T> section;
}

class SwrStale<T> extends SwrEvent<T> {
  const SwrStale(this.section);

  final Section<T> section;
}

class SwrLoading<T> extends SwrEvent<T> {
  const SwrLoading();
}

/// 后台刷新失败：**不改变**已展示的 stale 数据（只在角落更新「x 分钟前」）。
class SwrBackgroundError<T> extends SwrEvent<T> {
  const SwrBackgroundError(this.error);

  final AppError error;
}

/// 无缓存且失败（页面级错误）。
class SwrError<T> extends SwrEvent<T> {
  const SwrError(this.error);

  final AppError error;
}

/// C-03 stale-while-revalidate 状态机。
///
/// ```
/// 命中新鲜 → emit(FRESH) 结束（不发请求）
/// 有旧数据 → emit(STALE)，后台 fetch
///           成功 emit(FRESH)，失败 emit(ERROR_BG)
/// 无数据   → emit(LOADING)，fetch 成功 emit(FRESH)，失败 emit(ERROR)
/// ```
Stream<SwrEvent<T>> swrStream<T>({
  required Section<T>? cached,
  required TtlKind kind,
  required int now,
  required Future<Result<Section<T>>> Function() fetch,

  /// 用户显式刷新（下拉刷新 / 重试）：缓存即使仍在 TTL 内也要重新请求。
  bool force = false,
}) async* {
  if (!force &&
      cached != null &&
      isFresh(fetchedAt: cached.fetchedAt, kind: kind, now: now)) {
    yield SwrFresh<T>(cached);
    return;
  }

  if (cached != null) {
    yield SwrStale<T>(cached);
    final result = await fetch();
    final value = result.valueOrNull;
    if (value != null) {
      yield SwrFresh<T>(value);
    } else {
      yield SwrBackgroundError<T>(
        result.errorOrNull ?? const AppError(kind: ErrorKind.unknown),
      );
    }
    return;
  }

  yield SwrLoading<T>();
  final result = await fetch();
  final value = result.valueOrNull;
  if (value != null) {
    yield SwrFresh<T>(value);
  } else {
    yield SwrError<T>(
      result.errorOrNull ?? const AppError(kind: ErrorKind.unknown),
    );
  }
}
