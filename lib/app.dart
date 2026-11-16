// 应用主壳：MaterialApp（Material 3）+ 刷新调度（C-11）+ 前后台生命周期。
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'domain/models/settings.dart';
import 'state/providers.dart';
import 'state/scheduler.dart';
import 'ui/layout/u06_text_scale.dart';
import 'ui/material.dart';
import 'ui/navigation/app_route_observer.dart';
import 'ui/screens/home_screen.dart';
import 'ui/strings.dart';
import 'ui/theme/tokens.dart';

/// 应用根组件。
class WeatherApp extends ConsumerStatefulWidget {
  const WeatherApp({super.key});

  @override
  ConsumerState<WeatherApp> createState() => _WeatherAppState();
}

class _WeatherAppState extends ConsumerState<WeatherApp>
    with WidgetsBindingObserver {
  late final RefreshScheduler _scheduler;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduler = RefreshScheduler(
      refresh: ({bool force = true}) =>
          ref.read(weatherNotifierProvider.notifier).refresh(force: force),
      intervalMinutes: ref.read(settingsProvider).refreshIntervalMinutes,
    );
    _scheduler.start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scheduler.dispose();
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
        _scheduler.setIntervalMinutes(next.refreshIntervalMinutes);
      }
    });

    return MaterialApp(
      title: UiStrings.appTitle,
      debugShowCheckedModeBanner: false,
      theme: _buildTheme(),
      navigatorObservers: <NavigatorObserver>[appRouteObserver],
      // U-06：极端字号钳制到 3.0，避免布局完全不可用。
      builder: (BuildContext context, Widget? child) =>
          MediaQuery.withClampedTextScaling(
            maxScaleFactor: TextScalePolicy.maxScale,
            child: child ?? const SizedBox.shrink(),
          ),
      home: const HomeScreen(),
    );
  }

  static ThemeData _buildTheme() {
    return ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: kSeedColor),
      scaffoldBackgroundColor: const Color(0xFFF7F9FC),
    );
  }
}
