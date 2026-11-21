// 主屏（§4.1）：预警条 → 顶部城市名/更新时间/降级角标 → 当前天气 → 1 小时降水 →
// 逐小时（U-01 曲线）→ 7 天（U-08）→ AQI → 指标网格（U-06）→ 建议 → 背景（U-02/U-03）。
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../material.dart';
import '../gestures/u09_thresholds.dart';
import '../layout/u06_text_scale.dart';
import '../layout/u10_responsive.dart';
import '../motion/u04_transition.dart';
import '../navigation/app_route_observer.dart';
import '../scene/art_book.dart';
import '../scene/scene_background.dart';
import '../scene/scene_types.dart';
import '../strings.dart';
import '../theme/tokens.dart';
import '../theme/u02_gradient.dart';
import '../u05_budget.dart';
import '../../domain/policy/c08_error.dart';
import '../../domain/view/view_data.dart';
import '../../state/city_notifier.dart';
import '../../state/providers.dart';
import '../../state/weather_notifier.dart';
import 'cities_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';
import 'share_sheet.dart';
import '../widgets/advice_bar.dart';
import '../widgets/alert_banner.dart';
import '../widgets/aqi_card.dart';
import '../widgets/current_weather.dart';
import '../widgets/daily_list.dart';
import '../widgets/degraded_badge.dart';
import '../widgets/error_view.dart';
import '../widgets/glass_card.dart';
import '../widgets/hourly_strip.dart';
import '../widgets/metrics_grid.dart';
import '../widgets/minutely_bar.dart';
import '../widgets/section_title.dart';
import '../widgets/skeleton.dart';

/// 主屏。
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> with RouteAware {
  final GradientCache _gradientCache = GradientCache();
  String? _lastCityId;
  bool _routeVisible = true;
  PageRoute<dynamic>? _subscribedRoute;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute<dynamic> && route != _subscribedRoute) {
      appRouteObserver.subscribe(this, route);
      _subscribedRoute = route;
    }
  }

  @override
  void dispose() {
    appRouteObserver.unsubscribe(this);
    super.dispose();
  }

  // 二级页面盖住主屏时停掉场景动画，返回后再继续（省电，避免后台空转）。
  @override
  void didPushNext() {
    if (mounted) setState(() => _routeVisible = false);
  }

  @override
  void didPopNext() {
    if (mounted) setState(() => _routeVisible = true);
  }

  Future<void> _refresh() async {
    await ref.read(weatherNotifierProvider.notifier).refresh(force: true);
  }

  Future<void> _retry() async {
    await ref.read(weatherNotifierProvider.notifier).retry();
  }

  void _openCities() {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const CitiesScreen()));
  }

  void _openSearch() {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const SearchScreen()));
  }

  /// 提示条上的「重新定位」：用户不用去搜索也能把城市拉回当前位置。
  Future<void> _relocate() async {
    final messenger = ScaffoldMessenger.of(context);
    final notifier = ref.read(cityListProvider.notifier);
    final ok = await notifier.relocalize();
    if (!mounted) return;
    final denied = ref.read(cityListProvider).locationPermissionDenied;
    final message = ok
        ? UiStrings.relocated
        : (ref.read(cityListProvider).lastMessage ?? UiStrings.relocate);
    if (!ok) notifier.clearMessage();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        // 失败时默认 4 秒太短、又贴在屏幕最底部，用户容易只看到一闪而过。
        duration: Duration(seconds: ok ? 4 : 7),
        action: ok
            ? null
            : SnackBarAction(
                label: denied ? UiStrings.openSettings : UiStrings.goSearch,
                onPressed: denied
                    ? () => ref.read(positionSourceProvider).openAppSettings()
                    : _openSearch,
              ),
      ),
    );
  }

  void _openSettings() {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(weatherStateProvider);
    final settings = ref.watch(settingsProvider);
    final cityState = ref.watch(cityListProvider);
    final view = state.view;

    // 关掉写实背景就立刻把常驻的 2–4 张图放掉，别让 40MB 挂在后台没人用。
    ref.listen<bool>(settingsProvider.select((s) => s.sceneBackground), (
      bool? was,
      bool now,
    ) {
      if (was == true && !now) ArtBook.instance.clear();
    });

    // U-02：渐变只在 (kind, isDay, hourBucket) 变化时重算（GradientCache）。
    final colors = view == null
        ? kNeutralGradient
        : _gradientCache.resolve(
            base: view.gradientBase,
            isDay: view.isDay,
            localHour: view.localHour,
            cloudCover: view.cloudCover,
          );

    // U-03：前景明暗由素材顶部文字区的平均色决定（scene_palette.g.dart，解码前就可用）。
    // 关闭写实背景时按渐变取前景，卡片回到低成本半透明。
    final sceneInput = settings.sceneBackground
        ? SceneInput.from(
            view: view,
            current: state.page.data?.forecast?.data.current,
          )
        : null;
    final ink = decideSceneInk(input: sceneInput, fallbackGradient: colors);
    final foreground = sceneInput == null
        ? UiForeground.fromGradient(colors)
        : UiForeground.fromScene(darkInk: ink.darkInk);
    final reduceMotion =
        settings.reduceMotion || MediaQuery.disableAnimationsOf(context);
    // U-06：字号档位决定间距/曲线高度/指标列数。
    final policy = TextScalePolicy.fromScale(
      MediaQuery.textScalerOf(context).scale(1.0),
    );
    // U-10：窗口宽度决定单列/双列，以及超宽屏的居中留白。
    final responsive = ResponsivePolicy.from(
      width: MediaQuery.sizeOf(context).width,
      textScale: policy.scale,
    );

    // U-04：城市切换时大温度整体淡入；同一城市刷新走数字过渡。
    final cityMode = _lastCityId == state.location?.id
        ? ValueChangeMode.refresh
        : ValueChangeMode.citySwitch;
    _lastCityId = state.location?.id;

    final cityName =
        cityState.current?.displayName ?? view?.cityName ?? UiStrings.appTitle;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: foreground.onLight
            ? Brightness.dark
            : Brightness.light,
        statusBarBrightness: foreground.onLight
            ? Brightness.light
            : Brightness.dark,
        systemNavigationBarColor: colors.last,
        systemNavigationBarIconBrightness: foreground.onLight
            ? Brightness.dark
            : Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: colors.last,
        body: Stack(
          children: <Widget>[
            // U-02 渐变兜底：素材解码完成前/加载失败时不留黑屏。
            Positioned.fill(child: _GradientBackground(colors: colors)),
            if (sceneInput != null)
              Positioned.fill(
                // 章节/昼夜切换的交叉淡化在场景层内部完成（单一 ticker、单一图层），
                // 不再用 AnimatedSwitcher —— 那会让新旧两个子树在过渡期同时渲染。
                child: WeatherSceneLayer(
                  input: sceneInput,
                  reduceMotion: reduceMotion || !_routeVisible,
                ),
              ),
            // 中下部轻压暗/提亮：给透明版面一个稳定的阅读底，但不盖住场景细节。
            if (sceneInput != null)
              Positioned(
                top: MediaQuery.sizeOf(context).height * 0.52,
                left: 0,
                right: 0,
                bottom: 0,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: <Color>[
                          (foreground.onLight ? Colors.white : Colors.black)
                              .withValues(alpha: 0),
                          (foreground.onLight ? Colors.white : Colors.black)
                              .withValues(alpha: 0.18),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            // hero 区局部压暗/提亮：只盖顶部文字区，保证对比度（U-03）。
            // 强度来自 decideSceneInk：白字压黑 0.22、深墨提白 0.14，中间调再加遮罩。
            if (sceneInput != null)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height:
                    MediaQuery.sizeOf(context).height * kSceneInkBandFraction,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: <Color>[
                          (ink.darkInk ? Colors.white : Colors.black)
                              .withValues(alpha: ink.bandScrimOpacity),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            if (foreground.maskOpacity > 0)
              Positioned.fill(
                child: IgnorePointer(
                  child: ColoredBox(color: foreground.maskColor),
                ),
              ),
            Positioned.fill(
              child: SafeArea(
                bottom: false,
                child: RefreshIndicator(
                  // U-09：阈值 80dp（RefreshIndicator 的位移基准）。
                  displacement: kPullRefreshThresholdDp,
                  color: Theme.of(context).colorScheme.primary,
                  backgroundColor: Theme.of(context).colorScheme.surface,
                  onRefresh: _refresh,
                  child: CustomScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: _buildSlivers(
                      context: context,
                      state: state,
                      cityState: cityState,
                      view: view,
                      foreground: foreground,
                      policy: policy,
                      responsive: responsive,
                      reduceMotion: reduceMotion,
                      cityMode: cityMode,
                      cityName: cityName,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildSlivers({
    required BuildContext context,
    required WeatherState state,
    required CityListState cityState,
    required ViewData? view,
    required UiForeground foreground,
    required TextScalePolicy policy,
    required ResponsivePolicy responsive,
    required bool reduceMotion,
    required ValueChangeMode cityMode,
    required String cityName,
  }) {
    final slivers = <Widget>[];
    final gap = policy.gap(UiSpacing.md);
    // U-10：超宽屏把多余宽度平分到两侧，页头与卡片用同一个留白，避免只有一处居中。
    final pad = responsive.sidePadding(UiSpacing.lg);

    // 预警条：有预警才渲染，无预警不占位（§4.1）。
    if (view != null && view.alerts.isNotEmpty) {
      slivers.add(
        SliverPadding(
          padding: EdgeInsets.fromLTRB(pad, UiSpacing.sm, pad, 0),
          sliver: SliverToBoxAdapter(
            child: AlertList(alerts: view.alerts, foreground: foreground),
          ),
        ),
      );
    }

    slivers.add(
      SliverToBoxAdapter(
        child: _HomeHeader(
          cityName: cityName,
          view: view,
          state: state,
          foreground: foreground,
          sidePad: pad,
          onOpenCities: _openCities,
          onOpenSearch: _openSearch,
          onOpenSettings: _openSettings,
          onShare: view == null ? null : () => showShareSheet(context, view),
        ),
      ),
    );

    // 只有「有旧数据可显示」时才给这条横幅：无缓存的致命错误由 ErrorView 自己的
    // 重试按钮负责，此时说「正在显示旧数据」是错的（页面里没有任何数据）。
    if (state.page.showRetry && view != null) {
      slivers.add(
        SliverPadding(
          padding: EdgeInsets.fromLTRB(pad, 0, pad, UiSpacing.sm),
          sliver: SliverToBoxAdapter(
            child: RetryBanner(foreground: foreground, onRetry: _retry),
          ),
        ),
      );
    }

    // P2-7：拒绝定位后给出「去设置」路径，而不是只留一句提示。
    if (cityState.locationPermissionDenied) {
      slivers.add(
        SliverPadding(
          padding: EdgeInsets.fromLTRB(pad, 0, pad, UiSpacing.sm),
          sliver: SliverToBoxAdapter(
            child: _PermissionDeniedBar(
              foreground: foreground,
              onOpenSettings: () async {
                await ref.read(positionSourceProvider).openAppSettings();
                ref.read(cityListProvider.notifier).dismissLocationDenied();
              },
              onDismiss: () =>
                  ref.read(cityListProvider.notifier).dismissLocationDenied(),
            ),
          ),
        ),
      );
    }

    if (cityState.showAddCityHint) {
      slivers.add(
        SliverPadding(
          padding: EdgeInsets.fromLTRB(pad, 0, pad, UiSpacing.sm),
          sliver: SliverToBoxAdapter(
            child: _AddCityHintBar(
              foreground: foreground,
              onSearch: _openSearch,
              onRelocate: _relocate,
              onDismiss: () =>
                  ref.read(cityListProvider.notifier).dismissAddCityHint(),
            ),
          ),
        ),
      );
    }

    if (state.isLoading && view == null) {
      slivers.add(
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: pad),
          sliver: SliverToBoxAdapter(
            child: HomeSkeleton(foreground: foreground),
          ),
        ),
      );
    } else if (state.isFatal) {
      slivers.add(
        SliverToBoxAdapter(
          child: FatalErrorView(
            foreground: foreground,
            error: state.error,
            isRetrying: state.isRefreshing,
            onRetry: _retry,
          ),
        ),
      );
    } else if (view == null) {
      slivers.add(
        SliverToBoxAdapter(child: HomeSkeleton(foreground: foreground)),
      );
    } else {
      // U-10：双列时左列放「现在/接下来」，右列放「空气/指标/建议」这类次要信息；
      // 单列时顺序与原来完全一致，不做任何重排。
      final primary = <Widget>[
        CurrentWeatherView(
          view: view,
          foreground: foreground,
          mode: cityMode,
          reduceMotion: reduceMotion,
        ),
        if (view.minutelyLabel != null)
          MinutelyBar(label: view.minutelyLabel!, foreground: foreground),
        HourlyStrip(view: view, foreground: foreground, policy: policy),
        DailyList(
          days: view.days,
          foreground: foreground,
          policy: policy,
          reduceMotion: reduceMotion,
        ),
      ];
      final secondary = <Widget>[
        if (view.aqi != null) AqiCard(aqi: view.aqi!, foreground: foreground),
        // 标题与网格是一个整体，双列时不能被拆到两列。
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            SectionTitle(title: UiStrings.metricsTitle, foreground: foreground),
            const SizedBox(height: UiSpacing.sm),
            MetricsGrid(
              metrics: view.metrics,
              foreground: foreground,
              policy: policy,
            ),
          ],
        ),
        AdviceBar(advice: view.advice, foreground: foreground),
      ];

      final cards = responsive.isTwoColumn
          ? <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: _VStack(items: primary, gap: gap),
                  ),
                  SizedBox(width: gap),
                  Expanded(
                    child: _VStack(items: secondary, gap: gap),
                  ),
                ],
              ),
            ]
          : _withGaps(<Widget>[...primary, ...secondary], gap);

      slivers.add(
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: pad),
          sliver: SliverList(
            delegate: SliverChildListDelegate(<Widget>[
              ...cards,
              SizedBox(height: policy.gap(UiSpacing.xxl)),
            ]),
          ),
        ),
      );
    }

    slivers.add(
      SliverToBoxAdapter(
        child: SizedBox(
          height: MediaQuery.paddingOf(context).bottom + UiSpacing.lg,
        ),
      ),
    );
    return slivers;
  }
}

/// U-10：按固定间距纵向堆叠，双列时每列各自用一份。
class _VStack extends StatelessWidget {
  const _VStack({required this.items, required this.gap});

  final List<Widget> items;
  final double gap;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: _withGaps(items, gap),
  );
}

/// 在条目之间插入间距（不在首尾加）。
List<Widget> _withGaps(List<Widget> items, double gap) {
  final out = <Widget>[];
  for (var i = 0; i < items.length; i++) {
    if (i > 0) out.add(SizedBox(height: gap));
    out.add(items[i]);
  }
  return out;
}

/// U-02 背景静态层：不参与滚动，单独 RepaintBoundary（U-05）。
class _GradientBackground extends StatelessWidget {
  const _GradientBackground({required this.colors});

  final List<Color> colors;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: colors,
            stops: const <double>[0, 0.55, 1],
          ),
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _HomeHeader extends StatelessWidget {
  const _HomeHeader({
    required this.cityName,
    required this.view,
    required this.state,
    required this.foreground,
    required this.sidePad,
    required this.onOpenCities,
    required this.onOpenSearch,
    required this.onOpenSettings,
    this.onShare,
  });

  final String cityName;
  final ViewData? view;
  final WeatherState state;
  final UiForeground foreground;

  /// U-10：与卡片同一份左右留白（超宽屏居中）。
  final double sidePad;
  final VoidCallback onOpenCities;
  final VoidCallback onOpenSearch;
  final VoidCallback onOpenSettings;

  /// 有数据时才有分享入口（骨架/错误页没有可分享的内容）。
  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final errorText = state.error == null
        ? null
        : classifyError(state.error!).badgeText;
    // 日期只在天气卡里显示一次（current_weather.dart 的 dateHeader），
    // 湿度等指标统一由「指标」网格承载，头部只放更新时间与过期标记。
    final metaItems = <String>[
      if (view != null) view!.updatedLabel,
      if (view != null && view!.isStale) UiStrings.staleData,
    ];

    return Padding(
      padding: EdgeInsets.fromLTRB(
        sidePad,
        UiSpacing.xs,
        // 右侧只留半档：设置图标自带内边距。
        sidePad > UiSpacing.lg ? sidePad : UiSpacing.sm,
        UiSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Semantics(
                  button: true,
                  label: '${UiStrings.citiesEntrySemantics}，$cityName',
                  excludeSemantics: true,
                  child: InkWell(
                    onTap: onOpenCities,
                    borderRadius: BorderRadius.circular(UiRadius.md),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minHeight: kMinTouchTarget,
                      ),
                      child: Row(
                        children: <Widget>[
                          Icon(
                            Icons.location_on,
                            size: 18,
                            color: foreground.primary,
                          ),
                          const SizedBox(width: UiSpacing.xs),
                          Flexible(
                            child: Text(
                              cityName,
                              style: theme.textTheme.titleLarge?.copyWith(
                                color: foreground.primary,
                                fontWeight: FontWeight.w600,
                                shadows: foreground.textShadow,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Icon(
                            Icons.chevron_right,
                            size: 18,
                            color: foreground.secondary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              _GlassHeaderButton(
                tooltip: UiStrings.searchTitle,
                icon: Icons.search,
                foreground: foreground,
                onPressed: onOpenSearch,
              ),
              if (onShare != null) ...<Widget>[
                const SizedBox(width: UiSpacing.xs),
                _GlassHeaderButton(
                  tooltip: UiStrings.share,
                  icon: Icons.ios_share,
                  foreground: foreground,
                  onPressed: onShare!,
                ),
              ],
              const SizedBox(width: UiSpacing.xs),
              _GlassHeaderButton(
                tooltip: UiStrings.settingsTitle,
                icon: Icons.settings,
                foreground: foreground,
                onPressed: onOpenSettings,
              ),
            ],
          ),
          MetaRow(
            items: metaItems,
            foreground: foreground,
            trailing: Wrap(
              spacing: UiSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                if (state.isRefreshing)
                  HintPill(
                    text: UiStrings.refreshing,
                    foreground: foreground,
                    icon: Icons.refresh,
                  ),
                if (errorText != null ||
                    (view?.degradedNotes.isNotEmpty ?? false))
                  DegradedBadge(
                    foreground: foreground,
                    notes: view?.degradedNotes ?? const <String>[],
                    errorText: errorText,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 头部圆形玻璃按钮：48dp 触达面积，图标继承前景色。
class _GlassHeaderButton extends StatelessWidget {
  const _GlassHeaderButton({
    required this.tooltip,
    required this.icon,
    required this.foreground,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final UiForeground foreground;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: kMinTouchTarget,
      height: kMinTouchTarget,
      decoration: BoxDecoration(
        color: foreground.frostColor,
        shape: BoxShape.circle,
        border: Border.all(color: foreground.dividerColor),
      ),
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        padding: EdgeInsets.zero,
        iconSize: 20,
        color: foreground.primary,
        icon: Icon(icon),
      ),
    );
  }
}

class _AddCityHintBar extends StatelessWidget {
  const _AddCityHintBar({
    required this.foreground,
    required this.onSearch,
    required this.onRelocate,
    required this.onDismiss,
  });

  final UiForeground foreground;
  final VoidCallback onSearch;
  final VoidCallback onRelocate;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      variant: GlassVariant.frosted,
      foreground: foreground,
      padding: const EdgeInsets.symmetric(
        horizontal: UiSpacing.md,
        vertical: UiSpacing.xs,
      ),
      child: Row(
        children: <Widget>[
          Icon(Icons.add_location, size: 18, color: foreground.primary),
          const SizedBox(width: UiSpacing.sm),
          Expanded(
            child: Text(
              UiStrings.addYourCityHint,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: foreground.primary),
            ),
          ),
          TextButton(
            onPressed: onRelocate,
            style: _barButtonStyle(foreground),
            child: const Text(UiStrings.relocate),
          ),
          TextButton(
            onPressed: onSearch,
            style: _barButtonStyle(foreground),
            child: const Text(UiStrings.goSearch),
          ),
          IconButton(
            tooltip: UiStrings.close,
            icon: const Icon(Icons.close, size: 18),
            color: foreground.secondary,
            onPressed: onDismiss,
          ),
        ],
      ),
    );
  }
}

/// 主屏提示条上的文字按钮：颜色跟本页 U-03 选出的前景色走。
///
/// 用主题 primary 的话，浅色主题下（深色写实背景）按钮几乎是黑的，直接消失。
ButtonStyle _barButtonStyle(UiForeground foreground) =>
    TextButton.styleFrom(foregroundColor: foreground.primary);

/// 定位被拒后的引导条（P2-7）。
class _PermissionDeniedBar extends StatelessWidget {
  const _PermissionDeniedBar({
    required this.foreground,
    required this.onOpenSettings,
    required this.onDismiss,
  });

  final UiForeground foreground;
  final VoidCallback onOpenSettings;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      variant: GlassVariant.frosted,
      foreground: foreground,
      padding: const EdgeInsets.symmetric(
        horizontal: UiSpacing.md,
        vertical: UiSpacing.xs,
      ),
      child: Row(
        children: <Widget>[
          Icon(
            Icons.location_off_outlined,
            size: 18,
            color: foreground.primary,
          ),
          const SizedBox(width: UiSpacing.sm),
          Expanded(
            child: Text(
              UiStrings.locationDeniedBody,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: foreground.primary),
            ),
          ),
          TextButton(
            onPressed: onOpenSettings,
            style: _barButtonStyle(foreground),
            child: const Text(UiStrings.openSettings),
          ),
          IconButton(
            tooltip: UiStrings.close,
            icon: const Icon(Icons.close, size: 18),
            color: foreground.secondary,
            onPressed: onDismiss,
          ),
        ],
      ),
    );
  }
}
