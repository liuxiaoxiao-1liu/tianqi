// 二级页面统一壳：全屏写实场景 + 渐变雾面内容层。
//
// 透明显影：场景始终可见，内容靠「渐变雾面」而不是白色卡片托底；
// 只有弹窗/底部面板才是完整玻璃。雾面浓度按信息密度分三档。
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../material.dart';
import '../scene/scene_background.dart';
import '../scene/scene_types.dart';
import '../theme/tokens.dart';
import '../theme/u02_gradient.dart';
import '../u05_budget.dart';
import '../../state/providers.dart';

/// 内容层浓度：浏览页最轻，阅读页最重。
enum ScenePageSurface {
  /// 城市/搜索/关于：场景清晰，内容直接排在淡淡的雾面上。
  clear,

  /// 设置/关于：中等雾面，保证表单与分组可读。
  veil,

  /// 隐私/日志/预警详情：阅读浓度，长文稳定。
  paper,
}

class ScenePageScaffold extends ConsumerStatefulWidget {
  const ScenePageScaffold({
    required this.title,
    required this.body,
    super.key,
    this.actions = const <Widget>[],
    this.resizeToAvoidBottomInset = true,
    this.useScene = true,
    this.surface = ScenePageSurface.veil,
  });

  final String title;
  final Widget body;
  final List<Widget> actions;
  final bool resizeToAvoidBottomInset;

  /// 是否跟随主屏写实场景。
  ///
  /// P0-4：隐私政策页在**首启同意之前**也可能被打开，那里绝不能读 [weatherStateProvider]
  /// —— 读它会构建 WeatherNotifier，进而触发定位与网络请求，等于「先收集、后同意」。
  /// 这类页面传 `false`：用中性渐变 + 无场景层。
  final bool useScene;

  /// 内容层浓度；默认中等。
  final ScenePageSurface surface;

  @override
  ConsumerState<ScenePageScaffold> createState() => _ScenePageScaffoldState();
}

class _ScenePageScaffoldState extends ConsumerState<ScenePageScaffold> {
  final GradientCache _gradientCache = GradientCache();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // 关键：useScene=false 时**不** watch weatherStateProvider（见字段注释）。
    final state = widget.useScene ? ref.watch(weatherStateProvider) : null;
    final settings = ref.watch(settingsProvider);
    final view = state?.view;

    final colors = view == null
        ? kNeutralGradient
        : _gradientCache.resolve(
            base: view.gradientBase,
            isDay: view.isDay,
            localHour: view.localHour,
            cloudCover: view.cloudCover,
          );
    final sceneInput = widget.useScene && settings.sceneBackground
        ? SceneInput.from(
            view: view,
            current: state?.page.data?.forecast?.data.current,
          )
        : null;
    final ink = decideSceneInk(input: sceneInput, fallbackGradient: colors);
    final foreground = sceneInput == null
        ? UiForeground.fromGradient(colors)
        : UiForeground.fromScene(darkInk: ink.darkInk);

    final topInset = MediaQuery.paddingOf(context).top;
    final photoHeight = topInset + kSceneBandHeightDp;
    final sheetTop = topInset + kSceneSheetTopDp;
    final scrimColor = ink.darkInk ? Colors.white : Colors.black;

    // 内容层浓度：浅色页用浅雾面，深色页用深雾面；阅读页更浓。
    // 浅色主题的浓度不能太低：白雾面压不住明亮的天空，主题蓝按钮文字会掉到 1.8:1。
    // 真机实测：浅色 0.86 时该文字对背景约 4.6:1（达标），照片仍以 14% 透出来做质感；
    // 深色主题白字本身就够，不需要这么浓，0.72 保留场景的可见度。
    final bool dark = theme.brightness == Brightness.dark;
    final double veilAlpha = switch (widget.surface) {
      ScenePageSurface.clear => dark ? 0.62 : 0.70,
      ScenePageSurface.veil => dark ? 0.72 : 0.86,
      ScenePageSurface.paper => dark ? 0.86 : 0.92,
    };

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: foreground.onLight
            ? Brightness.dark
            : Brightness.light,
        statusBarBrightness: foreground.onLight
            ? Brightness.light
            : Brightness.dark,
        systemNavigationBarColor: theme.scaffoldBackgroundColor,
        // P3-6：深色页底配浅色导航栏图标，否则图标与背景同色。
        systemNavigationBarIconBrightness: theme.brightness == Brightness.dark
            ? Brightness.light
            : Brightness.dark,
      ),
      child: Scaffold(
        resizeToAvoidBottomInset: widget.resizeToAvoidBottomInset,
        backgroundColor: Colors.transparent,
        body: Stack(
          children: <Widget>[
            // 全屏场景：二级页也能看见天气，而不是从照片主屏掉进一块纯白。
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: colors,
                    stops: const <double>[0, 0.55, 1],
                  ),
                ),
              ),
            ),
            if (sceneInput != null)
              Positioned.fill(
                child: WeatherSceneLayer(
                  input: sceneInput,
                  // 二级页只做静态场景，不跑逐帧动画。
                  reduceMotion: true,
                  // 顶部对齐，标题区与配色表（素材 0–42%）保持一致。
                  topAnchored: true,
                ),
              ),
            // 标题区局部压暗/提亮，保证返回键和标题可读。
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: photoHeight,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[
                        scrimColor.withValues(alpha: ink.bandScrimOpacity),
                        Colors.transparent,
                      ],
                      stops: const <double>[0, 0.75],
                    ),
                  ),
                ),
              ),
            ),
            // 雾面：从内容顶部开始按恒定浓度铺满，背景仍然透出来（上沿另有过渡层）。
            Positioned(
              top: sheetTop,
              left: 0,
              right: 0,
              bottom: 0,
              child: IgnorePointer(child: _PageVeil(alpha: veilAlpha)),
            ),
            // 雾面上沿的柔和过渡：单独一层，只盖在「标题带 → 内容」的交界，
            // 内容区本身浓度恒定，对比度才可预测（见上面的浓度注释）。
            Positioned(
              top: sheetTop - kSceneVeilFadeDp,
              left: 0,
              right: 0,
              height: kSceneVeilFadeDp,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[
                        theme.scaffoldBackgroundColor.withValues(alpha: 0),
                        theme.scaffoldBackgroundColor.withValues(
                          alpha: veilAlpha,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            // 页底再压一层很淡的渐变：列表滚到底时，最后几行落在城市灯光/亮云上，
            // 只靠雾面读不清。与主屏的底部渐变同一强度（0.18 封顶）。
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: kSceneBottomScrimDp,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[
                        scrimColor.withValues(alpha: 0),
                        scrimColor.withValues(alpha: 0.18),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            // 内容：直接落在雾面上，不再套一层白色面板。
            Positioned(
              top: sheetTop,
              left: 0,
              right: 0,
              bottom: 0,
              child: SafeArea(top: false, child: widget.body),
            ),

            // 顶栏：透明返回 + 标题 + 页面动作。
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                child: SizedBox(
                  height: kToolbarHeight,
                  child: IconTheme(
                    data: IconThemeData(color: foreground.primary),
                    child: Row(
                      children: <Widget>[
                        Container(
                          width: kMinTouchTarget,
                          height: kMinTouchTarget,
                          decoration: BoxDecoration(
                            color: foreground.frostColor,
                            shape: BoxShape.circle,
                            border: Border.all(color: foreground.dividerColor),
                          ),
                          child: BackButton(color: foreground.primary),
                        ),
                        const SizedBox(width: UiSpacing.sm),
                        Expanded(
                          child: Text(
                            widget.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleLarge?.copyWith(
                              color: foreground.primary,
                              fontWeight: FontWeight.w600,
                              shadows: foreground.textShadow,
                            ),
                          ),
                        ),
                        for (final action in widget.actions)
                          Container(
                            width: kMinTouchTarget,
                            height: kMinTouchTarget,
                            decoration: BoxDecoration(
                              color: foreground.frostColor,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: foreground.dividerColor,
                              ),
                            ),
                            child: action,
                          ),
                        const SizedBox(width: UiSpacing.xs),
                      ],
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
}

/// 雾面：浓度恒定（上沿的过渡由调用处的渐变层负责），保证对比度可预测。
class _PageVeil extends StatelessWidget {
  const _PageVeil({required this.alpha});

  final double alpha;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Theme.of(
        context,
      ).scaffoldBackgroundColor.withValues(alpha: alpha),
      child: const SizedBox.expand(),
    );
  }
}
