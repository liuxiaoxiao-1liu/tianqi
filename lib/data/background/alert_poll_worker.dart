import 'package:workmanager/workmanager.dart';

import '../../domain/notifications/alert_poll.dart';
import 'alert_poll_assembly.dart';
import 'alert_poll_runner.dart';

/// WorkManager 的**后台入口**（S-6）。
///
/// 这个函数的地址会被插件用 `PluginUtilities.getCallbackHandle` 取到并写进
/// SharedPreferences，系统每小时在一个**全新的引擎/isolate** 里从它开始执行。
/// 因此：
/// - 必须标 `@pragma('vm:entry-point')`，否则 release 包做 AOT 裁剪时
///   会把它当成无用代码删掉，后台任务就再也不会执行（debug 下完全正常，
///   这是这类功能最常见的「只在 release 坏掉」的坑）；
/// - 函数体内**不能**依赖任何「启动时才初始化」的全局状态。
@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((String task, Map<String, dynamic>? inputData) async {
    // 只认自己的任务名。别的库/别的模块注册的 task 一律当成功放行，
    // 不能让它们在这里被标记成失败（那会连累整条任务链的重试策略）。
    if (task != kAlertPollTaskName) return true;

    try {
      final AlertPollAssembly assembly = AlertPollAssembly();
      final AlertPollRunResult result = await assembly.runner().run();
      logAlertPoll(result);
      // 无论结果如何都返回 true：
      // - 失败（离线/401/超时）已经在本轮静默处理，重试没有意义（一小时后自然重试）；
      // - 返回 false 会让 WorkManager 按退避策略反复重排，反而放大请求量。
      return true;
    } catch (_) {
      // 兜底：连装配都炸了也不能让异常冒出去（后台 isolate 里未捕获异常 = 任务失败）。
      return true;
    }
  });
}
