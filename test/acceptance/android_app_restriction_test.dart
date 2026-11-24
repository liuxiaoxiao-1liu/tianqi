// P0-7 替代方案：和风「Android 应用限制」的请求头行为。
//
// 和风支持在控制台登记包名 + 签名证书 SHA-1，凭据只对匹配的应用放行。
// 这样即使 API KEY 被从 libapp.so 里 strings 提取，装进别人的 APK 也用不了。
// 验收口径：拿到身份时两个头都带；拿不到时只带 Key（不破坏直连）。
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tianqi/data/api/app_identity.dart';
import 'package:tianqi/data/api/qweather_api.dart';
import 'package:tianqi/data/http/json_http_client.dart';
import 'package:tianqi/domain/models/geo_point.dart';

const _kPkg = 'com.qinglan.weather';
const _kSha1 = 'A3:6A:9F:45:5B:2D:B6:62:77:11:12:0A:7F:12:61:CB:EE:5B:C2:36';

/// 抓一次请求头，返回 null-body 的成功响应（预警接口用 zeroResult 表达"没有"）。
Future<Map<String, String>> _headersFor(AppIdentity identity) async {
  late Map<String, String> seen;
  final client = MockClient((http.Request request) async {
    seen = request.headers;
    return http.Response(
      '{"metadata":{"zeroResult":true}}',
      200,
      headers: <String, String>{'content-type': 'application/json'},
    );
  });
  final api = QWeatherApi(
    host: 'abcxyz.qweatherapi.com',
    apiKey: 'SUPER-SECRET-KEY',
    appIdentity: identity,
    http: JsonHttpClient(client: client),
  );
  await api.fetchAlerts(const GeoPoint(30.294, 120.164));
  return seen;
}

void main() {
  group('和风 Android 应用限制', () {
    test('拿到包名与 SHA-1 时，请求头带 X-Android-Package-Name / X-Android-Cert', () async {
      final headers = await _headersFor(
        const AppIdentity(packageName: _kPkg, certSha1: _kSha1),
      );

      expect(headers['X-Android-Package-Name'], _kPkg);
      expect(headers['X-Android-Cert'], _kSha1);
      expect(headers['X-QW-Api-Key'], 'SUPER-SECRET-KEY', reason: '直连仍需要 Key');
    });

    test('取不到身份时只带 Key，不破坏直连', () async {
      final headers = await _headersFor(const AppIdentity.empty());

      expect(
        headers.keys.map((k) => k.toLowerCase()),
        isNot(contains('x-android-package-name')),
      );
      expect(
        headers.keys.map((k) => k.toLowerCase()),
        isNot(contains('x-android-cert')),
      );
      expect(headers['X-QW-Api-Key'], 'SUPER-SECRET-KEY');
    });

    test('走转发层时三个头都不出现（Key 与应用身份都留在服务端）', () async {
      late Map<String, String> seen;
      final client = MockClient((http.Request request) async {
        seen = request.headers;
        return http.Response(
          '{"metadata":{"zeroResult":true}}',
          200,
          headers: <String, String>{'content-type': 'application/json'},
        );
      });
      final api = QWeatherApi(
        host: 'abcxyz.qweatherapi.com',
        apiKey: 'SUPER-SECRET-KEY',
        proxyBase: 'https://proxy.example.com',
        appIdentity: const AppIdentity(packageName: _kPkg, certSha1: _kSha1),
        http: JsonHttpClient(client: client),
      );

      await api.fetchAlerts(const GeoPoint(30.294, 120.164));

      final lower = seen.keys.map((k) => k.toLowerCase()).toSet();
      expect(lower, isNot(contains('x-qw-api-key')));
      expect(lower, isNot(contains('x-android-package-name')));
      expect(lower, isNot(contains('x-android-cert')));
    });

    test('AppIdentity.isUsable 只认两个值都非空', () {
      expect(
        const AppIdentity(packageName: _kPkg, certSha1: _kSha1).isUsable,
        isTrue,
      );
      expect(
        const AppIdentity(packageName: _kPkg, certSha1: '').isUsable,
        isFalse,
        reason: '只有包名没有 SHA-1 时和风会拒绝，等于没配置',
      );
      expect(
        const AppIdentity(packageName: '', certSha1: _kSha1).isUsable,
        isFalse,
      );
      expect(const AppIdentity.empty().isUsable, isFalse);
    });

    test('authHeaders 的形状与和风示例一致（SHA-1 大写冒号分隔）', () {
      const id = AppIdentity(packageName: _kPkg, certSha1: _kSha1);
      expect(id.authHeaders, <String, String>{
        'X-Android-Package-Name': _kPkg,
        'X-Android-Cert': _kSha1,
      });
      expect(
        _kSha1,
        matches(RegExp(r'^([0-9A-F]{2}:){19}[0-9A-F]{2}$')),
        reason: '20 组两位大写十六进制，冒号分隔',
      );
    });
  });
}
