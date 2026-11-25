// S-5：把「点了一条通知」这件事变成一次真实的页面跳转。
//
// 职责边界：
// - 决策（去哪一页、能不能定位到那条预警）在 domain 的纯函数
//   `decideNotificationNavigation` 里，state 层只负责「谁点了、处理没处理」；
// - 这个 widget 是唯一碰 `Navigator` 的地方——ui 层往下只依赖 domain/state，
//   data 层（通知实现）完全不知道世界上有页面这回事。
//
// 为什么用 widget 而不是全局 navigatorKey：本项目的路由都是
// `Navigator.of(context).push(MaterialPageRoute(...))`，没有命名路由表。
// 挂在 `MaterialApp.home` 之下随主屏一起构建的 widget 天然拿得到正确的
// Navigator；用全局 key 反而要多维护一处生命周期。
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/weather_alert.dart';
import '../../domain/notifications/notification_tap.dart';
import '../../domain/view/view_data.dart';
import '../../state/city_notifier.dart';
import '../../state/notification_navigation.dart';
import '../../state/providers.dart';
import '../../state/weather_notifier.dart';
import '../material.dart';
import '../screens/alert_detail_screen.dart';

/// 监听通知点击并执行导航。
///
/// 放在 `_HomeShell` 里包住 `HomeScreen`：它需要 `Navigator`（由 MaterialApp
/// 提供），而 `_HomeShell` 自己就在 home 链路上，拿到的正是根 Navigator。
class NotificationTapBridge extends ConsumerStatefulWidget {
  const NotificationTapBridge({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<NotificationTapBridge> createState() =>
      _NotificationTapBridgeState();
}

class _NotificationTapBridgeState extends ConsumerState<NotificationTapBridge> {
  /// 同一帧里可能被多个事件同时触发（pending 变化 + 数据到达 + 城市切换），
  /// 用一个标志保证一帧只排一次导航尝试。
  bool _navigationScheduled = false;

  /// 显式订阅（而不是只靠 build 里的 watch）。
  ///
  /// 导航是**副作用**：它必须在「pending 出现」「预警数据到达」这些事件发生时
  /// 执行，而不是「恰好这一帧重建了」才执行。用 [ref.listenManual] 显式接住
  /// 这些事件，逻辑就不依赖父组件的重建时机（主屏被二级页覆盖时更稳）。
  final List<ProviderSubscription<Object?>> _subs =
      <ProviderSubscription<Object?>>[];

  @override
  void initState() {
    super.initState();
    _subs.add(
      ref.listenManual<NotificationNavState>(notificationNavProvider, (
        NotificationNavState? previous,
        NotificationNavState next,
      ) {
        if (next.pending != null) _scheduleAttempt();
      }),
    );
    // 冷启动时预警数据可能晚于点击到达：数据一到就重试一次决策。
    _subs.add(
      ref.listenManual<WeatherState>(weatherStateProvider, (
        WeatherState? previous,
        WeatherState next,
      ) {
        if (ref.read(notificationNavProvider).hasPending) _scheduleAttempt();
      }),
    );
    _subs.add(
      ref.listenManual<CityListState>(cityListProvider, (
        CityListState? previous,
        CityListState next,
      ) {
        if (ref.read(notificationNavProvider).hasPending) _scheduleAttempt();
      }),
    );
    // 挂载前就已经有待办（冷启动那次点击可能比本 widget 更早到达）：
    // 补一次尝试，否则订阅之后再也没有「变化」事件把它推起来。
    if (ref.read(notificationNavProvider).hasPending) _scheduleAttempt();
  }

  @override
  void dispose() {
    for (final ProviderSubscription<Object?> sub in _subs) {
      sub.close();
    }
    _subs.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 本身不渲染任何东西：真正的驱动是上面三个 listenManual 订阅，
    // 这样导航时机与父组件的重建节奏解耦。child 直接透传。
    return widget.child;
  }

  void _scheduleAttempt() {
    if (_navigationScheduled) return;
    _navigationScheduled = true;
    // 导航必须发生在 build/布局之外：build 阶段 push 路由会撞上
    // 「setState() or markNeedsBuild() called during build」。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _navigationScheduled = false;
      if (!mounted) return;
      unawaited(_attemptNavigate());
    });
  }

  Future<void> _attemptNavigate() async {
    final NotificationNavNotifier notifier = ref.read(
      notificationNavProvider.notifier,
    );
    // 决策可能是 null（官方预警但首屏数据还没到）：这次什么都不做，
    // 等下一次天气状态变化再重试——绝不能在这时候退回主屏。
    final NotificationNavDecision? decision = notifier.pendingDecision();
    if (decision == null) return;

    // 先消耗再导航：导航过程是异步的（push 要等一帧），期间若再收到
    // 同一个 pending 的重入，就会推出两个一模一样的页面。
    notifier.consume();
    if (!mounted) return;

    if (decision.destination == NotificationDestination.alertDetail) {
      final WeatherAlert? alert = decision.alert;
      if (alert != null) {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => AlertDetailScreen(alert: _viewOf(alert)),
          ),
        );
        return;
      }
    }

    // 主屏：先切城（如果有必要），再退回根路由。
    final String? cityId = decision.switchToCityId;
    if (cityId != null) {
      unawaited(ref.read(cityListProvider.notifier).select(cityId));
    }
    _popToHome();
  }

  /// 回到主屏根路由（用户可能正停在设置/城市/搜索页）。
  void _popToHome() {
    final NavigatorState navigator = Navigator.of(context);
    if (!navigator.canPop()) return;
    navigator.popUntil((Route<dynamic> route) => route.isFirst);
  }

  /// `WeatherAlert` → 详情页要的渲染对象。
  ///
  /// 为什么不从 `ViewData.alerts` 里取：主屏只保留最上面一条（W-16 让位策略），
  /// 而通知点的那条可能是第二条。所以这里直接用原始模型构建，
  /// `colorKey` 与 `buildViewData` 的映射保持一致（只有 4 个取值）。
  static AlertView _viewOf(WeatherAlert alert) => AlertView(
    title: alert.title,
    severity: alert.severity,
    colorKey: _colorKeyOf(alert.severity),
    source: alert.source,
    description: alert.description,
    endAt: alert.endAt,
    issuedAt: alert.issuedAt,
    eventCode: alert.eventCode,
  );

  static String _colorKeyOf(AlertSeverity severity) => switch (severity) {
    AlertSeverity.red => 'alert.red',
    AlertSeverity.orange => 'alert.orange',
    AlertSeverity.yellow => 'alert.yellow',
    AlertSeverity.blue => 'alert.blue',
  };
}
