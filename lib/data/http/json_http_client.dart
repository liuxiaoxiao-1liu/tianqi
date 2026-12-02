import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/result.dart';
import 'error_mapper.dart';

/// 极简 HTTP 客户端：GET + JSON，超时与错误统一收敛。
///
/// 为什么不用 dio（docs/01-架构与工程总览.md）：请求只有 GET + JSON，重试/超时我们已在 C-05 自己实现，
/// 引入拦截器库会出现双份重试打架。
class JsonHttpClient {
  JsonHttpClient({
    http.Client? client,
    this.timeout = const Duration(seconds: 10),
    this.userAgent = 'Tianqi/1.1.0 (Flutter; +https://www.qweather.com)',
  }) : _client = client ?? http.Client();

  final http.Client _client;

  /// C-08：TimeoutException > 10s 视为 timeout。
  final Duration timeout;
  final String userAgent;

  /// [headers] 用于需要自定义认证头的源（如和风 `X-QW-Api-Key`）；
  /// 不传时行为与之前完全一致。
  Future<Result<Map<String, dynamic>>> getJson(
    Uri uri, {
    Map<String, String>? headers,
  }) async {
    try {
      final response = await _client
          .get(
            uri,
            headers: {
              'User-Agent': userAgent,
              'Accept': 'application/json',
              ...?headers,
            },
          )
          .timeout(timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return Err(
          mapHttpStatus(
            response.statusCode,
            retryAfter: response.headers['retry-after'],
            body: response.body.length > 200
                ? response.body.substring(0, 200)
                : response.body,
          ),
        );
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        return const Err(
          AppError(kind: ErrorKind.decodeError, message: 'root is not object'),
        );
      }
      return Ok(decoded);
    } catch (e) {
      return Err(mapException(e));
    }
  }

  void close() => _client.close();
}

/// 允许注入的响应函数（测试用假 HTTP，不 mock 网络库内部 —— 契约测试要求）。
typedef FakeHttpGet = Future<Result<Map<String, dynamic>>> Function(Uri uri);
