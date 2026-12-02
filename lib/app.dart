// 应用主壳：MaterialApp（Material 3）+ 刷新调度（C-11）+ 前后台生命周期。
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'data/health/request_budget.dart';
import 'domain/models/settings.dart';
import 'domain/policy/s02_weather_change.dart';
import 'domain/view/view_data.dart';
import 'domain/widgets/home_widget_data.dart';
import 'state/alert_poll_notifier.dart';
import 'state/change_alert_notifier.dart';
import 'state/notification_notifier.dart';
import 'state/permission_intro_notifier.dart';
import 'state/providers.dart';
import 'state/scheduler.dart';
import 'state/weather_notifier.dart';
import 'ui/layout/u06_text_scale.dart';
import 'ui/material.dart';
import 'ui/navigation/app_route_observer.dart';
import 'ui/navigation/app_shortcut_bridge.dart';
import 'ui/navigation/notification_tap_bridge.dart';
import 'ui/screens/consent_screen.dart';
import 'ui/screens/permission_intro_screen.dart';
import 'ui/screens/home_screen.dart';
import 'ui/strings.dart';
import 'ui/theme/app_theme.dart';

/// 应用根组件。
class WeatherApp extends ConsumerStatefulWidget {
  const WeatherApp({super.key});

  @override
  ConsumerState<WeatherApp> createState() => _WeatherAppState();
}

class _WeatherAppState extends ConsumerState<WeatherApp>
    with WidgetsBindingObserver {
  late final RefreshScheduler _scheduler;

  /// 预算对象的直接引用：`dispose()` 里不能再用 `ref`（widget 已卸载），
  /// 所以启动时就把它存下来，退出时直接 flush。
  late final RequestBudget _budget;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final interval = ref.read(settingsProvider).refreshIntervalMinutes;
    // P1-1：日预算上限必须跟着刷新间隔走，否则 15 分钟档半天就把额度烧完。
    final budget = ref.read(repositoryProvider).budget;
    _budget = budget;
    budget.configureForInterval(interval);
    // 1.5.0：把上次运行留下的日/月计数读回来。不 await——
    // 首帧不该等一次磁盘读；计数只是节流参考，晚几百毫秒生效没有影响。
    unawaited(budget.restore());
    _scheduler = RefreshScheduler(
      // P0-4 兜底：调度器从 App 启动就在跑，而同意页是它的子页面——
      // 「撤销同意 → 切后台 → 回前台」这条路上，age 早就超过 TTL，
      // 定时器也可能刚好走到点。无论谁触发，没有同意就一次请求都不发。
      refresh: ({bool force = true}) {
        if (!mounted) return Future<void>.value();
        if (!ref.read(consentProvider).isDecided) return Future<void>.value();
        return ref.read(weatherNotifierProvider.notifier).refresh(force: force);
      },
      intervalMinutes: interval,
      // 1.5.0：省电 / 网络状态走原生通道（零新增依赖）；
      // 此处注入 provider 实例，测试里可以整体替换成假实现。
      deviceState: ref.read(deviceStateSourceProvider),
    );
    _scheduler.start();
  }

  /// 把 E-04 计数写回本机（1.5.0）。
  void _flushBudget() {
    unawaited(_budget.flush());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scheduler.dispose();
    _flushBudget();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        // 优先用最近一次预报的 fetchedAt 计算 age（ViewData 不含 fetchedAt，
        // 但 PageState.data.forecast 有）；没有缓存时 age=0，不触发刷新。
        final fetchedAt = ref
            .read(weatherStateProvider)
            .page
            .data
            ?.forecast
            ?.fetchedAt;
        final now = ref.read(clockProvider).now();
        final age = fetchedAt == null ? 0 : now - fetchedAt;
        unawaited(
          _scheduler.onForegroundResume(
            ageSeconds: age < 0 ? 0 : age,
            ttlSeconds: 600,
          ),
        );
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        _scheduler.onBackground();
        // 进后台是写盘的好时机：此后进程随时可能被系统回收。
        _flushBudget();
      case AppLifecycleState.inactive:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AppSettings>(settingsProvider, (
      AppSettings? previous,
      AppSettings next,
    ) {
      if (previous?.refreshIntervalMinutes != next.refreshIntervalMinutes) {
        ref
            .read(repositoryProvider)
            .budget
            .configureForInterval(next.refreshIntervalMinutes);
        _scheduler.setIntervalMinutes(next.refreshIntervalMinutes);
      }
    });

    return MaterialApp(
      title: UiStrings.appTitle,
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(Brightness.light),
      darkTheme: buildAppTheme(Brightness.dark),
      // P3-6：二级页面/对话框跟随系统深浅色；主屏前景仍由写实背景决定。
      themeMode: ThemeMode.system,
      navigatorObservers: <NavigatorObserver>[appRouteObserver],
      // U-06：极端字号钳制到 3.0，避免布局完全不可用。
      builder: (BuildContext context, Widget? child) =>
          MediaQuery.withClampedTextScaling(
            maxScaleFactor: TextScalePolicy.maxScale,
            child: child ?? const SizedBox.shrink(),
          ),
      home: const ConsentGate(),
    );
  }
}

/// 首启三段门（P0-4 + 1.6.0 权限引导）。
///
/// ```
/// 隐私同意页 → 权限引导页 → 主屏
/// ```
///
/// **顺序不能反**：权限引导里要申请定位，而 P0-4 的验收断言是
/// 「同意前 positionCalls == 0」。同意前弹定位框等于「先收集后同意」，
/// 是隐私合规红线（也踩了项目自己的测试）。
///
/// 权限引导只在**首启走一次**：走完（含跳过）就记标记，之后政策改版
/// 只重放同意页，不重放权限引导——权限系统自己记得授权结果，重放只会打扰用户。
class ConsentGate extends ConsumerWidget {
  const ConsentGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final consent = ref.watch(consentProvider);
    if (!consent.isLoaded) return const _LaunchPlaceholder();
    if (!consent.isDecided) return const ConsentScreen();

    final intro = ref.watch(permissionIntroProvider);
    if (!intro.isLoaded) return const _LaunchPlaceholder();
    // 「仅浏览」不上定位，但仍会走权限引导（通知与电池优化一样需要问）；
    // 定位那一项在页面内部会因为未同意而直接判为跳过（见 grant 实现）。
    if (intro.isPending) return const PermissionIntroScreen();

    return const _HomeShell();
  }
}

/// 同意之后的一层接线壳（P2-2 每日通知）。
///
/// 放在 ConsentGate 之后而不是 WeatherApp.build 里：这两个 provider 一旦被读取
/// 就会初始化天气/城市层（定位与网络），不能发生在隐私同意之前。
class _HomeShell extends ConsumerWidget {
  const _HomeShell();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 初始化通知状态：本地已开启时重排一次（重启/换设备后恢复；插件自带 boot receiver）。
    ref.watch(notificationProvider.select((NotificationState s) => s.isLoaded));

    // S-6：初始化后台轮询的注册状态。build() 里会按当前设置同步一次
    // （用户上次可能已经关掉了提醒，进程重启后要把周期任务撤掉）。
    ref.watch(alertPollProvider.select((AlertPollState s) => s.isLoaded));

    // 1.8.0：启动时做一次渠道迁移（把 1.7 的两个旧渠道删掉）。
    //
    // 为什么必须在启动时做而不是等用户拨开关：旧渠道的重要性已被系统锁死，
    // 不删掉它，系统设置里会同时出现「天气提醒」与「天气提醒(旧)」两行，
    // 用户很可能关掉的是新的那个。迁移本身幂等，每次启动都跑也无副作用。
    ref.listen<NotificationState>(notificationProvider, (
      NotificationState? previous,
      NotificationState next,
    ) {
      // 只在「本地设置读完」那一刻跑一次：!isLoaded → isLoaded。
      if (previous?.isLoaded == true || !next.isLoaded) return;
      unawaited(
        ref.read(notificationProvider.notifier).migrateLegacyChannels(),
      );
    });

    // 天气刷新成功（view 变化）→ 用最新数据覆盖每日通知内容；开关关闭时状态层直接忽略。
    // P2-3：同一次变化也同步到桌面小组件（只写城市/温度/天气文案，不含坐标）。
    ref.listen<WeatherState>(weatherStateProvider, (
      WeatherState? previous,
      WeatherState next,
    ) {
      final ViewData? view = next.view;
      if (view == null || identical(previous?.view, view)) return;
      ref.read(notificationProvider.notifier).onWeatherUpdated(view);
      unawaited(
        ref
            .read(homeWidgetServiceProvider)
            .update(HomeWidgetData.fromView(view)),
      );
      // S-3：同一次刷新成功后跑突变判定并预排系统闹钟。
      // 不 await：判定/排程是本地计算 + 平台通道，晚几十毫秒不影响首帧。
      unawaited(ref.read(changeAlertProvider.notifier).onWeatherUpdated(next));
    });

    // S-3：设置变化（总开关 / 敏感度 / 分类型）→ 立即按新设置重判一次，
    // 让用户拨完开关就能看到效果，而不必等下一次天气刷新。
    ref.listen<AppSettings>(settingsProvider, (
      AppSettings? previous,
      AppSettings next,
    ) {
      if (previous == null) return;

      // P0-2 兜底：总开关从关拨到开时申请一次通知权限。突变提醒默认是开的，
      // 但「默认开」不等于「系统已授权」——不申请的话，排程会静默成功却
      // 永远不展示，用户只会觉得功能坏了。被拒则把开关回滚并留下错误原因。
      //
      // 主路径在设置页（先要权限、拿到才落设置，避免开关亮一下又弹回去）；
      // 这里兜住「非 UI 途径改了设置」的情况。已授权时重复申请是空操作，
      // 系统直接返回 true 不弹窗，因此两条路径并存不会骚扰用户。
      if (!previous.changeAlertsEnabled && next.changeAlertsEnabled) {
        unawaited(_enableChangeAlertsWithPermission(ref));
      }

      final bool changed =
          previous.changeAlertsEnabled != next.changeAlertsEnabled ||
          previous.alertSensitivity != next.alertSensitivity ||
          !_sameKinds(previous.disabledChangeKinds, next.disabledChangeKinds);
      if (!changed) return;
      unawaited(
        ref
            .read(changeAlertProvider.notifier)
            .onWeatherUpdated(ref.read(weatherStateProvider)),
      );

      // S-6：开关（总开关或「灾害预警」分类）变化 → 注册/取消后台周期任务。
      // 只在这两个设置真变时调，纯粹比较敏感度不会白打一次平台通道。
      final bool pollChanged =
          previous.changeAlertsEnabled != next.changeAlertsEnabled ||
          previous.disabledChangeKinds.contains(
                WeatherChangeKind.officialAlert,
              ) !=
              next.disabledChangeKinds.contains(
                WeatherChangeKind.officialAlert,
              );
      if (pollChanged) {
        unawaited(ref.read(alertPollProvider.notifier).syncWith(next));
      }
    });

    // S-5：包一层导航桥。点通知（热点击或冷启动补取）后由它执行跳转，
    // 主屏本身不需要知道通知的存在。
    // 1.8.0：再包一层快捷方式桥。两个桥互不相干（通知可能 pending，
    // 快捷方式不会），所以各占一层，不合并成一个「事件总线」。
    return const NotificationTapBridge(
      child: AppShortcutBridge(child: HomeScreen()),
    );
  }

  /// 打开突变提醒：先要权限，被拒就回滚开关。
  ///
  /// 回滚放在这里而不是 state 层：`AppSettings` 由设置层持有，
  /// 通知调度只负责报告「授权失败」这件事。
  Future<void> _enableChangeAlertsWithPermission(WidgetRef ref) async {
    final bool granted = await ref
        .read(changeAlertProvider.notifier)
        .requestPermissionForChangeAlerts();
    if (granted) return;
    await ref.read(settingsProvider.notifier).setChangeAlertsEnabled(false);
  }
}

/// 两个「被关闭的突变类型」集合是否相同。
///
/// `Set` 没有内容相等的运算符（默认是引用比较），而这里的集合每次 copyWith
/// 都会新建，直接比较恒为 false，会让设置一有风吹草动就重跑判定。
bool _sameKinds(Set<WeatherChangeKind> a, Set<WeatherChangeKind> b) {
  if (a.length != b.length) return false;
  for (final WeatherChangeKind k in a) {
    if (!b.contains(k)) return false;
  }
  return true;
}

/// 读取本地同意状态的那一瞬间（通常 <1 帧）：给一个安静的启动占位，
/// 避免先闪一下主屏骨架再弹同意页。
class _LaunchPlaceholder extends StatelessWidget {
  const _LaunchPlaceholder();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.cloud_outlined,
              size: 48,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 12),
            Text(UiStrings.appTitle, style: theme.textTheme.titleMedium),
          ],
        ),
      ),
    );
  }
}
