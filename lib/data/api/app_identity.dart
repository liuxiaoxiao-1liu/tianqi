import 'package:flutter/services.dart';

/// 本机安装包的身份：包名 + 签名证书 SHA-1（P0-7 替代方案）。
///
/// 为什么需要它：和风支持「Android 应用限制」——在控制台登记包名与签名证书
/// SHA-1 后，凭据只能被这两个值都匹配的应用使用。这样即使 API KEY 被从
/// `libapp.so` 里 `strings` 提取出来，别人装进自己的 APK 也用不了。
/// 相比自建转发层：不需要服务器、没有额外限流、没有可用性依赖。
///
/// 官方要求第三方 SDK/API 在请求头里带：
/// - `X-Android-Package-Name`：包名
/// - `X-Android-Cert`：签名证书 SHA-1 指纹
/// 见 https://dev.qweather.com/docs/best-practices/security-guidelines/#android-apps
class AppIdentity {
  const AppIdentity({required this.packageName, required this.certSha1});

  /// 未取到身份时的空值：此时不带这两个头（直连仍可工作，只是没有应用绑定）。
  const AppIdentity.empty() : packageName = '', certSha1 = '';

  /// `com.qinglan.weather`（debug 包为 `com.qinglan.weather.dev`）。
  final String packageName;

  /// 形如 `A3:6A:9F:45:...`（大写、冒号分隔），与和风控制台登记的格式一致。
  final String certSha1;

  /// 两个值都非空才算出「可用于和风应用限制」。
  bool get isUsable => packageName.isNotEmpty && certSha1.isNotEmpty;

  /// 需要并入请求头的部分；取不到身份时返回空表，行为与加这个功能之前一致。
  Map<String, String> get authHeaders => isUsable
      ? <String, String>{
          'X-Android-Package-Name': packageName,
          'X-Android-Cert': certSha1,
        }
      : const <String, String>{};

  @override
  String toString() => 'AppIdentity($packageName, $certSha1)';

  @override
  bool operator ==(Object other) =>
      other is AppIdentity &&
      other.packageName == packageName &&
      other.certSha1 == certSha1;

  @override
  int get hashCode => Object.hash(packageName, certSha1);
}

/// 读取本机身份的桥。抽成接口是为了测试能注入固定值，不在测试里碰真签名。
abstract class AppIdentitySource {
  Future<AppIdentity> resolve();
}

/// 走 MethodChannel 读原生 `PackageManager` 的实现。
///
/// 原生侧见 `android/app/src/main/kotlin/com/qinglan/weather/AppIdentity.kt`。
class PlatformAppIdentitySource implements AppIdentitySource {
  const PlatformAppIdentitySource();

  static const MethodChannel _channel = MethodChannel(kAppIdentityChannel);

  @override
  Future<AppIdentity> resolve() async {
    try {
      final Map<Object?, Object?>? raw = await _channel
          .invokeMethod<Map<Object?, Object?>>('get');
      if (raw == null) return const AppIdentity.empty();
      return AppIdentity(
        packageName: (raw['packageName'] as String?) ?? '',
        certSha1: (raw['certSha1'] as String?) ?? '',
      );
    } on PlatformException {
      return const AppIdentity.empty();
    } on MissingPluginException {
      // 单元测试/桌面环境没有原生实现：静默降级，不影响直连。
      return const AppIdentity.empty();
    }
  }
}

/// 平台通道名（Dart 与 Kotlin 两处必须一致）。
const String kAppIdentityChannel = 'com.qinglan.weather/app_identity';
