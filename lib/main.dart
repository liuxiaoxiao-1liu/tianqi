// 应用入口：初始化时区数据库（T-01 需要 tzdb）后启动 Riverpod + 应用。
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/data/latest.dart' as tz_data;

import 'app.dart';
import 'data/api/app_identity.dart';
import 'data/api/app_identity_cache.dart';
import 'data/cache/key_value_store.dart';
import 'state/providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  tz_data.initializeTimeZones();

  // P0-7：启动时取一次本机包名 + 签名 SHA-1，供和风「Android 应用限制」使用。
  // 取不到（桌面/测试环境）时为空值，请求头退回只有 API KEY，不影响启动。
  final appIdentity = await const PlatformAppIdentitySource().resolve();

  // S-6：把身份落到本机缓存，给**后台 isolate** 用。
  //
  // 后台 isolate 不经过 MainActivity，`PlatformAppIdentitySource` 那条手工注册的
  // MethodChannel 在那里根本不存在（只会抛 MissingPluginException）。不开「应用限制」
  // 时缺这两个头无所谓；一旦开启，后台请求全部 401，而前台一切正常——
  // 这种「只在后台坏」的问题极难排查，所以宁可在启动路径上多写一次键值。
  //
  // 包一层 try/catch：写缓存失败绝不能拖垮启动。
  if (appIdentity.isUsable) {
    try {
      await AppIdentityCache(PrefsKeyValueStore()).write(appIdentity);
    } catch (_) {
      // 忽略：最坏结果是后台请求少两个头。
    }
  }

  runApp(
    ProviderScope(
      overrides: [appIdentityProvider.overrideWithValue(appIdentity)],
      child: const WeatherApp(),
    ),
  );
}
