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
    final double baseAlpha = switch (widget.surface) {
      ScenePageSurface.clear => 0.45,
      ScenePageSurface.veil => 0.72,
      ScenePageSurface.paper => 0.86,
    };
    final double veilAlpha = theme.brightness == Brightness.dark
        ? (baseAlpha < 0.62 ? 0.62 : baseAlpha)
        : baseAlpha;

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
            // 渐变雾面：从内容顶部开始，0 → 目标浓度，背景仍然透出来。
            Positioned(
              top: sheetTop,
              left: 0,
              right: 0,
              bottom: 0,
              child: IgnorePointer(child: _PageVeil(alpha: veilAlpha)),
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

/// 渐变雾面：顶部完全透明，约 16% 处达到目标浓度，向下保持一致。
class _PageVeil extends StatelessWidget {
  const _PageVeil({required this.alpha});

  final double alpha;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).scaffoldBackgroundColor;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            color.withValues(alpha: 0),
            color.withValues(alpha: alpha),
          ],
          stops: const <double>[0, 0.16],
        ),
      ),
      child: const SizedBox.expand(),
    );
  }
}
