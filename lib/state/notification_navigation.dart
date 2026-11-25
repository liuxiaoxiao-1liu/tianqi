import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/notifications/notification_service.dart';
import '../domain/models/page_state.dart';
import '../domain/models/weather_alert.dart';
import '../domain/notifications/notification_tap.dart';
import 'providers.dart';

/// S-5：通知点击的**导航意图**。
///
/// 这里只保存「用户点了一条通知、还没处理」这个事实（[pending]），以及一个
/// 处理计数（[handled]，便于测试与排查）。真正的页面跳转由 ui 层执行——
/// state 层不认识任何页面，E-08 分层才不会破口。
class NotificationNavState {
  const NotificationNavState({this.pending, this.handled = 0});

  /// 尚未处理的点击；null = 没有待办。
  final NotificationTap? pending;

  /// 已处理（导航已执行）的点击次数。
  final int handled;

  bool get hasPending => pending != null;

  NotificationNavState copyWith({NotificationTap? pending, int? handled}) =>
      NotificationNavState(
        pending: pending ?? this.pending,
        handled: handled ?? this.handled,
      );

  /// 清掉待办并记一次已处理。
  NotificationNavState consumed() =>
      NotificationNavState(handled: handled + 1);

  @override
  bool operator ==(Object other) =>
      other is NotificationNavState &&
      other.pending == pending &&
      other.handled == handled;

  @override
  int get hashCode => Object.hash(pending, handled);

  @override
  String toString() => 'NotificationNavState(pending=$pending, handled=$handled)';
}

/// 点击 → 导航决策的编排（S-5）。
///
/// 两条来源都要接住：
/// 1. **热点击**：App 已在前台，插件回调 → `NotificationService.taps` 推一条；
/// 2. **冷启动**：App 是被点通知拉起来的，那时还没有订阅者，点击只存在于
///    平台侧的 launch details 里 → 必须主动 `takeLaunchTap()` 补取一次。
///
/// 为什么决策要「延迟到数据就绪」：
/// 官方预警的详情页需要那条 `WeatherAlert` 的正文，而冷启动时缓存里的预警
/// 还没读出来。若在这一瞬间就判定，会把「能定位到」误判成「定位不到」，
/// 用户点预警却停在主屏。因此 [pendingDecision] 在首屏数据未就绪时返回 null
/// （= 再等等），由 ui 层在天气状态变化时重试。
class NotificationNavNotifier extends Notifier<NotificationNavState> {
  StreamSubscription<NotificationTap>? _subscription;
  bool _disposed = false;
  bool _launchPullStarted = false;

  @override
  NotificationNavState build() {
    final NotificationService service = ref.read(notificationServiceProvider);
    ref.onDispose(() {
      _disposed = true;
      unawaited(_subscription?.cancel());
      _subscription = null;
    });

    // 广播流：provider 重建（重新订阅）不会抛 "already listened to"。
    _subscription = service.taps.listen(_receive);

    if (!_launchPullStarted) {
      _launchPullStarted = true;
      // 不 await：冷启动路径不能阻塞首帧；点击先落在 pending 里，
      // ui 层的协调器会在下一帧处理。
      unawaited(_pullLaunchTap(service));
    }
    return const NotificationNavState();
  }

  /// 冷启动补跳转：取一次「拉起 App 的那次点击」。
  Future<void> _pullLaunchTap(NotificationService service) async {
    try {
      // 先 init：确保插件的点击回调已注册（这也是 takeLaunchTap 的前提）。
      await service.init();
      final NotificationTap? tap = await service.takeLaunchTap();
      if (tap != null) _receive(tap);
    } catch (_) {
      // 启动路径上任何异常都不能挡住首屏：拿不到就当没有冷启动点击。
    }
  }

  void _receive(NotificationTap tap) {
    if (_disposed) return;
    state = state.copyWith(pending: tap);
  }

  /// 用**当前**数据算一次导航决策。
  ///
  /// 返回 null 表示「还不能决定」（官方预警但首屏数据尚未就绪），
  /// 调用方应在天气状态变化后再问一次。
  NotificationNavDecision? pendingDecision() {
    final NotificationTap? tap = state.pending;
    if (tap == null) return null;

    final weather = ref.read(weatherStateProvider);
    final data = weather.page.data;
    // 官方预警要定位到具体那条预警，而冷启动时缓存还在读（PageMode.loading）。
    // 此刻就判定会把「马上就能定位到」误判成「定位不到」，用户点预警却停在主屏。
    // 判据用**页面模式**而不是 `data == null`：`PageData` 在合并阶段就可能已经
    // 存在（只含部分的 forecast 分区），那时候 alerts 还没到。
    // 只有 fatal（无缓存且请求失败）不再等：没有数据可等，只能给用户重试。
    final bool waitingForAlerts =
        tap.destination == NotificationDestination.alertDetail &&
        weather.page.mode == PageMode.loading;
    if (waitingForAlerts) return null;

    final List<WeatherAlert> alerts =
        data?.alerts?.data ?? const <WeatherAlert>[];
    final cityState = ref.read(cityListProvider);
    return decideNotificationNavigation(
      tap: tap,
      alerts: alerts,
      currentCityId: cityState.current?.id ?? '',
      availableCityIds: <String>{
        for (final record in cityState.records) record.location.id,
      },
    );
  }

  /// 标记这次点击已处理（导航已执行/已决定回主屏）。
  void consume() {
    if (_disposed) return;
    if (state.pending == null) return;
    state = state.consumed();
  }

  /// 丢弃待办（例如用户在同意页之前就点了通知、随后又被别的路径处理）。
  void discard() {
    if (_disposed) return;
    if (state.pending == null) return;
    state = state.consumed();
  }
}

/// 通知点击的导航意图（ui 层 watch/read 这里）。
final notificationNavProvider =
    NotifierProvider<NotificationNavNotifier, NotificationNavState>(
      NotificationNavNotifier.new,
    );
