import '../../core/result.dart';

/// 用户可见动作（C-08）。
enum ErrorAction {
  /// 恢复后自动刷新（不打扰）。
  autoRefresh,

  /// 显示重试按钮。
  showRetry,

  /// 自动退避。
  backoff,

  /// 静默上报（Debug 日志），不提示用户。
  silent,

  /// 清该 key 缓存后重试一次。
  clearCacheAndRetry,

  /// 引导手动选城市。
  pickCityManually,
}

/// 一条错误分类结果。
class ErrorClassification {
  const ErrorClassification({
    required this.kind,
    required this.userMessage,
    required this.action,
    required this.retryable,
  });

  final ErrorKind kind;
  final String userMessage;
  final ErrorAction action;
  final bool retryable;

  /// 角标用的短文案（docs/02-前端.md：可见但克制，不弹窗）。
  ///
  /// P2-8：几类失败必须一眼能分开——
  /// - [ErrorKind.configMissing]：配置问题（「数据源未配置」），重试也没用；
  /// - [ErrorKind.offline] / [ErrorKind.timeout]：本机网络问题（「网络不可用」/「网络超时」）；
  /// - [ErrorKind.serverError]：本机网络正常但数据源不可达（「数据源不可达」）；
  /// - [ErrorKind.decodeError]：数据源可达但返回内容异常（「返回数据异常」）；
  /// - [ErrorKind.rateLimited]：请求过多被降频（「更新频率已降低」）。
  ///
  /// 这九条文案两两不同，由 `test/domain/error_wording_test.dart` 锁死。
  String get badgeText => switch (kind) {
    ErrorKind.offline => '网络不可用',
    ErrorKind.timeout => '网络超时',
    ErrorKind.rateLimited => '更新频率已降低',
    ErrorKind.serverError => '数据源不可达',
    ErrorKind.badRequest => '请求有误',
    ErrorKind.decodeError => '返回数据异常',
    ErrorKind.permissionDenied => '未获得定位权限',
    ErrorKind.configMissing => '数据源未配置',
    ErrorKind.unknown => '出错了',
  };
}

/// C-08 错误分类矩阵。
///
/// 不同错误要给不同用户动作，混为一谈会导致「断网了还让我重试」。
ErrorClassification classifyError(AppError error) {
  switch (error.kind) {
    case ErrorKind.offline:
      return const ErrorClassification(
        kind: ErrorKind.offline,
        userMessage: '网络不可用',
        action: ErrorAction.autoRefresh,
        retryable: false,
      );
    case ErrorKind.timeout:
      return const ErrorClassification(
        kind: ErrorKind.timeout,
        userMessage: '网络较慢',
        action: ErrorAction.showRetry,
        retryable: true,
      );
    case ErrorKind.rateLimited:
      return const ErrorClassification(
        kind: ErrorKind.rateLimited,
        userMessage: '请求过于频繁，稍后自动重试',
        action: ErrorAction.backoff,
        retryable: true,
      );
    case ErrorKind.serverError:
      return const ErrorClassification(
        kind: ErrorKind.serverError,
        userMessage: '服务暂时不可用',
        action: ErrorAction.showRetry,
        retryable: true,
      );
    case ErrorKind.badRequest:
      return const ErrorClassification(
        kind: ErrorKind.badRequest,
        userMessage: '请求有误',
        action: ErrorAction.silent,
        retryable: false,
      );
    case ErrorKind.decodeError:
      return const ErrorClassification(
        kind: ErrorKind.decodeError,
        userMessage: '数据异常',
        action: ErrorAction.clearCacheAndRetry,
        retryable: true,
      );
    case ErrorKind.permissionDenied:
      return const ErrorClassification(
        kind: ErrorKind.permissionDenied,
        userMessage: '未获得定位权限',
        action: ErrorAction.pickCityManually,
        retryable: false,
      );
    case ErrorKind.configMissing:
      return const ErrorClassification(
        kind: ErrorKind.configMissing,
        userMessage: '数据源未配置',
        action: ErrorAction.silent,
        retryable: false,
      );
    case ErrorKind.unknown:
      return const ErrorClassification(
        kind: ErrorKind.unknown,
        userMessage: '出错了',
        action: ErrorAction.showRetry,
        retryable: true,
      );
  }
}

/// 复合错误（超时后重试又 429）：以最后一次为准。
AppError lastErrorOf(List<AppError> errors) => errors.isEmpty
    ? const AppError(kind: ErrorKind.unknown)
    : errors.reduce((a, b) => b);
