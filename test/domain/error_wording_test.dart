// P2-8 数据源可达性文案：
//
// 主屏角标（DegradedBadge）直接取 `classifyError(...).badgeText`，所以这里锁死两件事：
// 1. 九类 ErrorKind 的角标文案两两不同，且语义不能串（「数据源不可达」≠「网络不可用」）；
// 2. configMissing 不引导重试（配置问题重试无用）。
//
// 同时从底层异常/状态码出发验证映射：断网 → offline，5xx/TLS → serverError，
// 解码失败 → decodeError，429 → rateLimited。
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:tianqi/core/result.dart';
import 'package:tianqi/data/http/error_mapper.dart';
import 'package:tianqi/domain/policy/c08_error.dart';

void main() {
  group('C-08 角标文案可区分（P2-8）', () {
    test('九类 kind 的角标文案两两不同', () {
      final badges = <ErrorKind, String>{
        for (final kind in ErrorKind.values)
          kind: classifyError(AppError(kind: kind)).badgeText,
      };

      expect(badges, hasLength(ErrorKind.values.length));
      expect(
        badges.values.toSet(),
        hasLength(ErrorKind.values.length),
        reason: '用户必须能从角标区分失败原因：$badges',
      );
      for (final entry in badges.entries) {
        expect(entry.value, isNotEmpty, reason: '${entry.key.name} 缺角标文案');
      }
    });

    test('语义正确：配置 / 网络 / 数据源 / 数据 / 频率 各归其位', () {
      String badge(ErrorKind kind) =>
          classifyError(AppError(kind: kind)).badgeText;

      // 配置问题：明确是「未配置」，不能写成网络问题。
      expect(badge(ErrorKind.configMissing), '数据源未配置');
      expect(badge(ErrorKind.configMissing), isNot(contains('网络')));

      // 本机网络问题：不可用 / 超时。
      expect(badge(ErrorKind.offline), '网络不可用');
      expect(badge(ErrorKind.timeout), allOf(contains('网络'), contains('超时')));
      expect(badge(ErrorKind.timeout), isNot(badge(ErrorKind.offline)));

      // 单源不可达：本机有网但数据源连不上，不能报成「网络不可用」。
      expect(
        badge(ErrorKind.serverError),
        allOf(contains('数据源'), contains('不可达')),
      );
      expect(badge(ErrorKind.serverError), isNot(badge(ErrorKind.offline)));
      expect(
        badge(ErrorKind.serverError),
        isNot(badge(ErrorKind.configMissing)),
      );

      // 数据源可达但内容不合法 / 请求过频。
      expect(badge(ErrorKind.decodeError), contains('数据'));
      expect(badge(ErrorKind.decodeError), isNot(badge(ErrorKind.serverError)));
      expect(badge(ErrorKind.rateLimited), contains('频率'));

      // 其余兜底类。
      expect(badge(ErrorKind.badRequest), '请求有误');
      expect(badge(ErrorKind.permissionDenied), contains('定位'));
      expect(badge(ErrorKind.unknown), isNotEmpty);
    });

    test('configMissing 的 action 不重试（配置问题重试无用）', () {
      final c = classifyError(const AppError(kind: ErrorKind.configMissing));

      expect(c.retryable, isFalse);
      expect(c.action, ErrorAction.silent);
      expect(c.action, isNot(ErrorAction.showRetry));
      expect(c.action, isNot(ErrorAction.autoRefresh));
    });

    test('底层异常 → 角标：断网 / 超时 / 数据源不可达 / 数据异常 / 限频', () {
      String badgeOf(AppError error) => classifyError(error).badgeText;

      // 数据源可达性问题。
      expect(badgeOf(mapHttpStatus(503)), '数据源不可达');
      expect(badgeOf(mapHttpStatus(429)), '更新频率已降低');
      expect(
        badgeOf(mapException(const TlsException('handshake failed'))),
        '数据源不可达',
        reason: '能走到 TLS 说明本机有网，失败在数据源那一跳',
      );
      expect(
        badgeOf(mapException(http.ClientException('unexpected end of stream'))),
        '数据源不可达',
      );

      // 本机网络问题。
      expect(badgeOf(mapException(TimeoutException('slow'))), '网络超时');
      expect(
        badgeOf(mapException(const SocketException('no network'))),
        '网络不可用',
      );
      expect(
        badgeOf(mapException(http.ClientException('Connection refused'))),
        '网络不可用',
      );
      expect(
        badgeOf(mapException(http.ClientException('Connection reset by peer'))),
        '网络不可用',
      );

      // 数据内容问题。
      expect(
        badgeOf(mapException(const FormatException('bad json'))),
        '返回数据异常',
      );
    });
  });
}
