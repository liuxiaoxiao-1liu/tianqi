import 'package:workmanager/workmanager.dart';

import '../../domain/notifications/alert_poll.dart';
import 'alert_poll_assembly.dart';
import 'alert_poll_runner.dart';
import 'widget_refresh_runner.dart';

/// WorkManager 的**后台入口**（S-6 + 1.8.0 小组件刷新）。
///
/// 这个函数的地址会被插件用 `PluginUtilities.getCallbackHandle` 取到并写进
/// SharedPreferences，系统每小时在一个**全新的引擎/isolate** 里从它开始执行。
/// 因此：
/// - 必须标 `@pragma('vm:entry-point')`，否则 release 包做 AOT 裁剪时
///   会把它当成无用代码删掉，后台任务就再也不会执行（debug 下完全正常，
///   这是这类功能最常见的「只在 release 坏掉」的坑）；
/// - 函数体内**不能**依赖任何「启动时才初始化」的全局状态。
///
/// ## 一轮做两件事
///
/// 1. **预警轮询**（S-6，1.4.0 起）：拉官方灾害预警，新的就弹通知；
/// 2. **小组件刷新**（1.8.0）：拉当前城市的实况+预报，写进小组件 prefs。
///
/// 合并进同一个任务而不是注册两个周期任务，是因为 WorkManager 的每次唤醒
/// 都要冷启一个 Flutter 引擎（约 100–200ms + 几十 MB）。两个任务会唤醒两次，
/// 而两者要的网络请求可以完全并行共用同一次唤醒。
///
/// **两件事互不牵连**：预警那边失败不能拖累小组件刷新，反之亦然——
/// 各自 try/catch，各自返回，绝不让一个的异常把另一个跳过。
@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((String task, Map<String, dynamic>? inputData) async {
    // 只认自己的任务名。别的库/别的模块注册的 task 一律当成功放行，
    // 不能让它们在这里被标记成失败（那会连累整条任务链的重试策略）。
    if (task != kAlertPollTaskName) return true;

    final AlertPollAssembly assembly = AlertPollAssembly();

    // 1. 预警轮询。独立 try/catch：它炸了也不影响下面小组件刷新。
    try {
      final AlertPollRunResult result = await assembly.runner().run();
      logAlertPoll(result);
    } catch (_) {
      // 装配或执行异常：吞掉，继续做小组件刷新。
    }

    // 2. 小组件刷新。
    try {
      final WidgetRefreshResult result = await assembly.refreshWidget();
      logWidgetRefresh(result);
    } catch (_) {
      // 同上：后台 isolate 里未捕获异常 = 任务失败。
    }

    // 无论结果如何都返回 true：
    // - 失败（离线/401/超时）已经在本轮静默处理，重试没有意义（一小时后自然重试）；
    // - 返回 false 会让 WorkManager 按退避策略反复重排，反而放大请求量。
    return true;
  });
}
