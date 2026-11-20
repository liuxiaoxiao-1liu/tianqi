// 二级页面统一壳：顶部写实场景带 + 圆角浅色内容面板。
// 城市/搜索/设置共用，避免从照片主屏进入纯白页面时视觉断裂。
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../material.dart';
import '../scene/scene_background.dart';
import '../scene/scene_types.dart';
import '../theme/tokens.dart';
import '../theme/u02_gradient.dart';
import '../u05_budget.dart';
import '../../state/providers.dart';

class ScenePageScaffold extends ConsumerStatefulWidget {
  const ScenePageScaffold({
    required this.title,
    required this.body,
    super.key,
    this.actions = const <Widget>[],
    this.resizeToAvoidBottomInset = true,
    this.useScene = true,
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
        backgroundColor: theme.scaffoldBackgroundColor,
        body: Stack(
          children: <Widget>[
            // 顶部场景带：静态图，不跑动画。
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: photoHeight,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: colors,
                        stops: const <double>[0, 0.55, 1],
                      ),
                    ),
                  ),
                  if (sceneInput != null)
                    WeatherSceneLayer(
                      input: sceneInput,
                      reduceMotion: true,
                      topAnchored: true,
                    ),
                  // 标题区局部压暗/提亮，保证返回键和标题可读。
                  DecoratedBox(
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
                  // 场景带溶进内容面板。
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: <Color>[
                          Colors.transparent,
                          theme.scaffoldBackgroundColor,
                        ],
                        stops: const <double>[0.55, 1],
                      ),
                    ),
                  ),
                ],
              ),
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
                            color: foreground.cardColor,
                            shape: BoxShape.circle,
                            border: Border.all(color: foreground.borderColor),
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
                            ),
                          ),
                        ),
                        for (final action in widget.actions)
                          Container(
                            width: kMinTouchTarget,
                            height: kMinTouchTarget,
                            decoration: BoxDecoration(
                              color: foreground.cardColor,
                              shape: BoxShape.circle,
                              border: Border.all(color: foreground.borderColor),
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

            // 内容面板：浅色圆角，保证表单/列表可读性。
            Positioned(
              top: sheetTop,
              left: 0,
              right: 0,
              bottom: 0,
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(UiRadius.xl),
                ),
                child: ColoredBox(
                  color: theme.scaffoldBackgroundColor,
                  child: SafeArea(top: false, child: widget.body),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
