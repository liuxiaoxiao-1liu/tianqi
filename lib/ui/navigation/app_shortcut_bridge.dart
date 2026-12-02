// 1.8.0：把「点了桌面快捷方式」变成一次真实的页面跳转。
//
// 与 `notification_tap_bridge.dart` 的差别，正是把它们分成两个文件的原因：
// - 通知点击**可能落在任意时刻**（甚至冷启动时数据还没到），所以那边要
//   「暂存 pending + 等数据到了重试」的一套机制；
// - 快捷方式只是「用户此刻点了一下，我要去这一页」，没有 pending 状态，
//   数据没到也不该拦着——城市列表本身不依赖天气数据。
// 共用一个桥会让后者的简单逻辑背上前者的复杂度。
//
// 平台侧只递一个 id 字符串进来（`MainActivity.dispatchShortcut`），
// 语义全部由 `AppShortcut.fromId` 解释，所以这里只做「执行」。
import 'dart:async';

import 'package:flutter/services.dart';

import '../../domain/navigation/app_shortcut.dart';
import '../material.dart';
import '../screens/cities_screen.dart';

/// 监听平台下发的快捷方式意图并执行导航。
///
/// 必须包在 `MaterialApp.home` 之下（与通知桥同位置）：它需要根 `Navigator`，
/// 而本项目没有命名路由表，只能通过 context 拿。
class AppShortcutBridge extends StatefulWidget {
  const AppShortcutBridge({required this.child, super.key});

  final Widget child;

  @override
  State<AppShortcutBridge> createState() => _AppShortcutBridgeState();
}

class _AppShortcutBridgeState extends State<AppShortcutBridge> {
  static const MethodChannel _channel = MethodChannel(kAppShortcutChannel);

  /// 冷启动时平台可能在首帧前就下发了，先存起来、首帧后再执行：
  /// build/布局阶段 push 路由会撞上「markNeedsBuild during build」。
  AppShortcut? _pending;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler(_onCall);
    // 首帧后补跑（万一平台在 handler 注册前就发了，那是平台侧的丢包，
    // 这里不做重试——点一次没跳页比坏掉一个通道好排查）。
    WidgetsBinding.instance.addPostFrameCallback((_) => _flush());
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _onCall(MethodCall call) async {
    if (call.method != kAppShortcutMethod) return;
    final AppShortcut? shortcut = AppShortcut.fromId(call.arguments as String?);
    if (shortcut == null) return;
    _pending = shortcut;
    _flush();
  }

  void _flush() {
    final AppShortcut? shortcut = _pending;
    if (shortcut == null || !mounted) return;
    _pending = null;
    _navigate(shortcut);
  }

  void _navigate(AppShortcut shortcut) {
    switch (shortcut) {
      case AppShortcut.today:
        // 「今日天气」= 回到主屏根路由。用户长按图标时 App 可能正停在
        // 设置/城市/搜索页，只 push 一个空页面会让他说「点了没反应」。
        final NavigatorState navigator = Navigator.of(context);
        if (navigator.canPop()) {
          navigator.popUntil((Route<dynamic> route) => route.isFirst);
        }
      case AppShortcut.cities:
        // 先回根再 push：否则城市列表会叠在设置页上面，
        // 返回时回到的是一个用户没预期的页面。
        final NavigatorState navigator = Navigator.of(context);
        if (navigator.canPop()) {
          navigator.popUntil((Route<dynamic> route) => route.isFirst);
        }
        unawaited(
          navigator.push(
            MaterialPageRoute<void>(builder: (_) => const CitiesScreen()),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
