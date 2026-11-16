/// 错误分类（C-08）与 Result 包装。
///
/// 约定：仓库层**不抛异常**，失败一律返回 [Err]，UI 只读 Result。
enum ErrorKind {
  /// SocketException —— 网络不可用。
  offline,

  /// TimeoutException > 10s。
  timeout,

  /// 429。
  rateLimited,

  /// 5xx。
  serverError,

  /// 400/401/403/404。
  badRequest,

  /// FormatException 或 T-03 校验失败。
  decodeError,

  /// 定位权限被拒。
  permissionDenied,

  /// 数据源未配置（如漏注入 QWEATHER_HOST/KEY）——不是网络问题，重试也没用。
  configMissing,

  /// 其它未分类。
  unknown,
}

/// 错误载荷：kind 决定用户提示与是否重试（C-05/C-08）。
class AppError {
  const AppError({
    required this.kind,
    this.message = '',
    this.statusCode,
    this.retryAfterSeconds,
    this.cause,
  });

  final ErrorKind kind;
  final String message;
  final int? statusCode;
  final int? retryAfterSeconds;
  final Object? cause;

  AppError copyWith({ErrorKind? kind, String? message}) => AppError(
    kind: kind ?? this.kind,
    message: message ?? this.message,
    statusCode: statusCode,
    retryAfterSeconds: retryAfterSeconds,
    cause: cause,
  );

  @override
  String toString() =>
      'AppError(${kind.name}${statusCode == null ? '' : ', $statusCode'}${message.isEmpty ? '' : ': $message'})';
}

/// 成功 / 失败的封闭结果。
sealed class Result<T> {
  const Result();

  bool get isOk => this is Ok<T>;
  bool get isErr => this is Err<T>;

  T? get valueOrNull => this is Ok<T> ? (this as Ok<T>).value : null;
  AppError? get errorOrNull => this is Err<T> ? (this as Err<T>).error : null;

  R fold<R>(R Function(T value) onOk, R Function(AppError error) onErr) {
    final self = this;
    return self is Ok<T> ? onOk(self.value) : onErr((self as Err<T>).error);
  }

  Result<R> map<R>(R Function(T value) f) {
    final self = this;
    return self is Ok<T>
        ? Ok<R>(f(self.value))
        : Err<R>((self as Err<T>).error);
  }

  Result<T> mapError(AppError Function(AppError error) f) {
    final self = this;
    return self is Err<T> ? Err<T>(f(self.error)) : self;
  }
}

class Ok<T> extends Result<T> {
  const Ok(this.value);

  final T value;

  @override
  String toString() => 'Ok($value)';
}

class Err<T> extends Result<T> {
  const Err(this.error);

  final AppError error;

  @override
  String toString() => 'Err($error)';
}
