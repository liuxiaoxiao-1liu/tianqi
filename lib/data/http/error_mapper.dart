import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../../core/result.dart';

/// 把底层异常/状态码收敛成 [AppError]（C-08 的判定输入）。
///
/// 这一步必须在 data 层做：domain 不允许 import `dart:io`（E-08）。
///
/// P2-8 的判定边界（词面会直接落到主屏角标）：
/// - 本机网络不可用（SocketException / DNS 解析失败 / 连接被拒）→ [ErrorKind.offline]；
/// - 网络在但数据源不可达（5xx、TLS 握手失败、无法归类的 HTTP 客户端异常）
///   → [ErrorKind.serverError]；
/// - 数据源可达但响应内容不合法 → [ErrorKind.decodeError]。
/// 这个区分让「单源和风不可达」不再被误报成用户断网。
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
    final offline = _isOfflineClientMessage(m);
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
    // 能走到 TLS 说明本机有网络，失败在「到数据源的那一跳」（证书/中间设备），
    // 归为数据源不可达而不是用户断网。
    return AppError(
      kind: ErrorKind.serverError,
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

/// 这些字样代表「本机到网络这一层就失败了」，其余 HTTP 客户端异常按数据源不可达处理。
bool _isOfflineClientMessage(String message) {
  const offlineMarkers = <String>[
    'SocketException',
    'Failed host lookup',
    'Failed to connect',
    'Connection refused',
    'Connection closed',
    'Connection reset by peer',
    'Network is unreachable',
    'No route to host',
    'Temporary failure in name resolution',
  ];
  return offlineMarkers.any(message.contains);
}
