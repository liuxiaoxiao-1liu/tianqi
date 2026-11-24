// 应用入口：初始化时区数据库（T-01 需要 tzdb）后启动 Riverpod + 应用。
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/data/latest.dart' as tz_data;

import 'app.dart';
import 'data/api/app_identity.dart';
import 'state/providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  tz_data.initializeTimeZones();

  // P0-7：启动时取一次本机包名 + 签名 SHA-1，供和风「Android 应用限制」使用。
  // 取不到（桌面/测试环境）时为空值，请求头退回只有 API KEY，不影响启动。
  final appIdentity = await const PlatformAppIdentitySource().resolve();

  runApp(
    ProviderScope(
      overrides: [appIdentityProvider.overrideWithValue(appIdentity)],
      child: const WeatherApp(),
    ),
  );
}
