import 'dart:convert';

import '../cache/key_value_store.dart';
import 'app_identity.dart';

/// 本机身份的**本机缓存**（P0-7 + S-6）。
///
/// 为什么需要缓存：包名与签名 SHA-1 是通过 `MethodChannel` 问原生要的
/// （`PlatformAppIdentitySource`），而那个通道是在 `MainActivity` 里手写的
/// `configureFlutterEngine` 注册的。**后台 isolate 不经过 MainActivity**，
/// 那里调 `invokeMethod` 只会拿到 `MissingPluginException`。
///
/// 后果很具体：和风控制台一旦开启「Android 应用限制」，请求头缺少
/// `X-Android-Package-Name` / `X-Android-Cert` 就会 401 —— 而且只在后台失败，
/// 前台一切正常，排查起来极费时间。所以在主 isolate 拿到真值后落一份到
/// SharedPreferences，后台读这份缓存。
///
/// 缓存里只有本机包名与公开的证书指纹，不含任何用户数据。
class AppIdentityCache {
  AppIdentityCache(this.store);

  final KeyValueStore store;

  static const String key = 'appIdentity:cached';

  /// 读缓存；没有/损坏时返回空身份（请求头退回只有 API KEY）。
  Future<AppIdentity> read() async {
    final String? raw = await store.getString(key);
    if (raw == null || raw.isEmpty) return const AppIdentity.empty();
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) return const AppIdentity.empty();
      return AppIdentity(
        packageName: (decoded['packageName'] as String?) ?? '',
        certSha1: (decoded['certSha1'] as String?) ?? '',
      );
    } catch (_) {
      return const AppIdentity.empty();
    }
  }

  /// 写缓存。只在取到真实身份时才写，避免把空值覆盖掉上次的好值。
  Future<void> write(AppIdentity identity) async {
    if (!identity.isUsable) return;
    await store.setString(
      key,
      jsonEncode(<String, String>{
        'packageName': identity.packageName,
        'certSha1': identity.certSha1,
      }),
    );
  }
}
