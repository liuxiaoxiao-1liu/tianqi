// 应用入口：初始化时区数据库（T-01 需要 tzdb）后启动 Riverpod + 应用。
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/data/latest.dart' as tz_data;

import 'app.dart';
import 'core/clock.dart';
import 'data/api/app_identity.dart';
import 'data/api/app_identity_cache.dart';
import 'data/cache/key_value_store.dart';
import 'data/diagnostics/error_log.dart';
import 'state/providers.dart';

Future<void> main() async {
  // 1.5.0：三层错误捕获。必须在任何可能抛异常的启动步骤**之前**装好，
  // 否则启动阶段的错误（取身份、初始化时区）依然是盲区。
  //
  // 只做本机落盘，不上传（项目定位「无遥测」）；由用户主动导出诊断包时带出。
  final errorLog = ErrorLogStore(
    store: PrefsKeyValueStore(),
    clock: const SystemClock(),
  );
  final errorHandler = GlobalErrorHandler(log: errorLog);
  errorHandler.install();

  // 最外层兜底：不在 Flutter 回调栈、也没被 PlatformDispatcher 接住的异步错误。
  runZonedGuarded<void>(
    () => _boot(errorHandler),
    errorHandler.handleZoneError,
  );
}

/// 真正的启动流程（被 zone 包住，任何逃逸的异步异常都会进错误记录）。
Future<void> _boot(GlobalErrorHandler errorHandler) async {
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
      overrides: [
        appIdentityProvider.overrideWithValue(appIdentity),
        errorLogProvider.overrideWithValue(errorHandler.log),
      ],
      child: const WeatherApp(),
    ),
  );
}
