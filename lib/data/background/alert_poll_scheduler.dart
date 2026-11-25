import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:workmanager/workmanager.dart';

import '../../domain/notifications/alert_poll.dart';
import 'alert_poll_worker.dart';

/// 周期任务的注册/取消（**平台调用集中在这里**）。
///
/// 只在主 isolate 里被调用（设置层/启动时）；后台 isolate 不需要它。
/// 所有平台异常都被吞掉：注册失败最坏是「后台不轮询」，
/// 不能因为它在应用启动路径上抛异常而拖垮整个 App。
///
/// 频率固定 **1 小时**（[kAlertPollFrequency]）：
/// - WorkManager 的周期任务下限是 15 分钟，但官方预警不是每分钟都发，
///   1 小时已经能让用户在发布后一小时内收到；
/// - 更密只会多烧和风额度（每月 5 万次免费）与电量，换不来可感知的收益。
class AlertPollScheduler {
  AlertPollScheduler({Workmanager? workmanager})
    : _workmanager = workmanager ?? Workmanager();

  final Workmanager _workmanager;

  /// 记住「本进程内已经注册过」，避免设置每变一次就打一次平台通道。
  ///
  /// 只是省一次 IPC，不是正确性依赖：真正幂等的是
  /// `ExistingPeriodicWorkPolicy.update`（同名任务原地更新，不会堆多份）。
  bool? _registered;

  bool _initialized = false;

  /// 只在 Android 上生效：本项目只发 Android 包，其他平台（桌面调试）
  /// 没有 WorkManager，调用会抛 MissingPluginException。
  bool get _supported => !kIsWeb && Platform.isAndroid;

  /// 注册（或原地更新）周期任务。
  ///
  /// 返回是否成功；失败时**不抛**，调用方不需要 try/catch。
  Future<bool> ensureRegistered() async {
    if (!_supported) return false;
    if (_registered == true) return true;
    try {
      await _ensureInitialized();
      await _workmanager.registerPeriodicTask(
        kAlertPollTaskName,
        kAlertPollTaskName,
        frequency: kAlertPollFrequency,
        // 需要网络：离线时系统干脆不唤醒，比醒来发现没网再退出更省电。
        constraints: Constraints(networkType: NetworkType.connected),
        // 同名任务原地更新：改了频率/约束会生效，也不会堆出第二份。
        existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
        // 首次不立刻跑：用户刚打开过应用，前台已经是最新的了，
        // 拖 10 分钟再说，避免「打开 App 就多一次后台请求」。
        initialDelay: kAlertPollInitialDelay,
      );
      _registered = true;
      return true;
    } catch (e) {
      _registered = false;
      if (kDebugMode) debugPrint('[S-6] 注册周期任务失败：$e');
      return false;
    }
  }

  /// 取消周期任务（总开关或「灾害预警」分类被关掉时调用）。
  Future<bool> cancel() async {
    if (!_supported) return false;
    if (_registered == false) return true;
    try {
      await _ensureInitialized();
      await _workmanager.cancelByUniqueName(kAlertPollTaskName);
      _registered = false;
      return true;
    } catch (e) {
      if (kDebugMode) debugPrint('[S-6] 取消周期任务失败：$e');
      return false;
    }
  }

  /// `initialize()` 只需成功一次；它做的事是记录回调 dispatcher 的 handle。
  Future<void> _ensureInitialized() async {
    if (_initialized) return;
    await _workmanager.initialize(callbackDispatcher);
    _initialized = true;
  }
}

/// 周期任务频率：1 小时。
const Duration kAlertPollFrequency = Duration(hours: 1);

/// 首次执行延迟：10 分钟（应用刚启动时前台数据已经是新的）。
const Duration kAlertPollInitialDelay = Duration(minutes: 10);
