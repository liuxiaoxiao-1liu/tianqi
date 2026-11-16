import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../../core/result.dart';

/// 把底层异常/状态码收敛成 [AppError]（C-08 的判定输入）。
///
/// 这一步必须在 data 层做：domain 不允许 import `dart:io`（E-08）。
AppError mapHttpStatus(int statusCode, {String? retryAfter, String? body}) {
  if (statusCode == 429) {
    return AppError(
      kind: ErrorKind.rateLimited,
      statusCode: statusCode,
      retryAfterSeconds: int.tryParse(retryAfter ?? ''),
      message: body ?? '',
    );
  }
  if (statusCode >= 500 && statusCode < 600) {
    return AppError(
      kind: ErrorKind.serverError,
      statusCode: statusCode,
      message: body ?? '',
    );
  }
  if (statusCode == 400 ||
      statusCode == 401 ||
      statusCode == 403 ||
      statusCode == 404) {
    return AppError(
      kind: ErrorKind.badRequest,
      statusCode: statusCode,
      message: body ?? '',
    );
  }
  return AppError(
    kind: ErrorKind.unknown,
    statusCode: statusCode,
    message: body ?? '',
  );
}

AppError mapException(Object error) {
  if (error is TimeoutException) {
    return const AppError(kind: ErrorKind.timeout, message: 'TimeoutException');
  }
  if (error is SocketException) {
    return AppError(
      kind: ErrorKind.offline,
      message: error.message,
      cause: error,
    );
  }
  if (error is http.ClientException) {
    final m = error.message;
    final offline =
        m.contains('SocketException') ||
        m.contains('Failed host lookup') ||
        m.contains('Connection refused') ||
        m.contains('Connection closed');
    return AppError(
      kind: offline ? ErrorKind.offline : ErrorKind.serverError,
      message: m,
      cause: error,
    );
  }
  if (error is FormatException) {
    return AppError(
      kind: ErrorKind.decodeError,
      message: error.message,
      cause: error,
    );
  }
  if (error is TlsException) {
    return AppError(
      kind: ErrorKind.offline,
      message: 'TlsException',
      cause: error,
    );
  }
  return AppError(
    kind: ErrorKind.unknown,
    message: error.toString(),
    cause: error,
  );
}
