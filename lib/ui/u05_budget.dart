// U-05 渲染预算
// 规格（验收硬指标）：有缓存首帧 ≤ 400ms；无缓存首帧 ≤ 1500ms（骨架可见）；稳定帧间隔 ≤ 16.6ms；
// 首屏阻塞 HTTP 并发 ≤ 2；稳定态内存 ≤ 150MB（渐变）/ ≤ 170MB（写实场景）；
// 背景重算 ≤ 1 次/小时（渐变层，静态不逐帧）；曲线重绘 ≤ 1 次/数据变化。
//
// 本文件只放「可被评审与测试引用」的常量，不承载逻辑。
// 其中纯评审规格（帧/内存预算）由 docs/06-测试与质量.md 的实测记录对照，测试不逐条引用；
// kScene*/kMaxForecastDays 等则被运行时真实消费。
// 落实手段散落在页面里：
// - 背景：GradientCache（U-02）+ RepaintBoundary 静态层；写实场景层按需 30fps 逐帧（见 kScene*）
// - 列表：CustomScrollView + SliverList / ListView.builder，只建可视区；
// - 曲线：RepaintBoundary + 数据不变不重建 Path；
// - 图标：IconData 常量（E-02），不走大图；
// - 首屏：缓存预热先出屏（C-03），AQI 与分钟级并行（≤ 2）。
//
// 内存口径（真机 OnePlus PLR110 / 1272×2800，release 冷启动 10s 后 PSS，见 docs/06-测试与质量.md）：
// 渐变背景 140.5MB、写实背景 147.4MB（晴夜，单张场景常驻）；差值 ≈ 7MB。
// 过渡期会多驻一张场景（≈+10MB），所以写实口径给到 170MB。
// 场景层自身有独立上限，超出会把最久未用的图关掉，不靠整机预算兜底。
import 'material.dart';

/// 有缓存时的首帧预算（ms）。
const int kFirstFrameWithCacheMs = 400;

/// 无缓存时的首帧预算（ms）——骨架屏必须在这个时间内可见。
const int kFirstFrameColdMs = 1500;

/// 稳定帧间隔预算（ms）。
const double kFrameBudgetMs = 16.6;

/// 滚动掉帧判定阈值：单帧超过该值即记为掉帧。
const double kJankFrameMs = 32;

/// 首屏阻塞首帧的 HTTP 并发上限。
const int kMaxFirstScreenConcurrency = 2;

/// 稳定态内存预算（MB）：渐变背景口径（实测 140.5MB）。
const int kMaxMemoryMb = 150;

/// 稳定态内存预算（MB）：写实场景背景口径（实测 147.4MB，过渡期峰值给余量）。
const int kMaxMemoryWithSceneMb = 170;

/// 写实场景层常驻图片的内存上限（MB）。
/// 一屏是 1 场景 + 1 叠加层（≈16MB）；过渡期要同时留住旧场景与旧叠加层，
/// 再来一章就是 3 场景 + 2 叠加层 ≈42MB —— 上限给到 44MB，跨章过渡才不会把旧图挤掉。
const int kSceneArtMemoryMb = 44;

/// 场景整图解码宽度（px）。屏宽 1272、绘制时再放大 6%，解码到 1272 已 1:1；
/// 取 1080 是为了把常驻内存从 2×14MB 压到 2×10MB，肉眼差别只在极细纹理上。
const int kSceneDecodeWidthPx = 1080;

/// 叠加层解码宽度（px）：叠加层是低频噪声，画大一点也不会糊。
const int kOverlayDecodeWidthPx = 810;

/// 场景逐帧绘制目标帧率。
///
/// **这是硬上限，不是建议值**，而且它现在是真的生效的：`scene_background.dart`
/// 用 `Timer.periodic` 按 [kSceneFrameIntervalUs] 触发重绘，所以重绘率就等于
/// 本值。用定时器而不是 `Ticker` 是 1.7.0 真机实测后的结论——`Ticker` 跟随
/// vsync 排帧，节流只挡住时间轴、挡不住引擎合成，60/120Hz 屏会跑满 60/120fps
/// （主屏静置实测 CPU 763%），改定时器后降到 18%。
/// 只对「需要逐帧」的章节生效：雨/雪/雾/雷，以及带 Ken Burns 的静默缓推。
const double kSceneAnimationFps = 30;

/// 两帧之间的最小间隔（微秒）。由 [kSceneAnimationFps] 推导，直接当作定时器周期。
/// 用字面量而不是 `round()`：const 表达式不允许调用方法。
const int kSceneFrameIntervalUs = 33333;

/// 只有缓推（无叠加层）时的帧率。
///
/// 晴/多云没有雨雪要滚，唯一的变化是 40 秒一轮的缓慢缩放——这种变化在
/// 8fps 下看起来和 30fps 完全一样（每帧只挪 1/320 画面），而功耗只有 1/4。
/// 这一条是「让晴天也有呼吸感」不牺牲续航的关键。
const double kSceneKenBurnsFps = 8;

/// 缓推帧间隔（微秒）。
const int kSceneKenBurnsIntervalUs = 125000;

/// Ken Burns 缓推周期（秒）：一整轮「放大 → 回到起点」的时长。
///
/// 取 40 秒：慢到不像动画（不会让人盯着看），快到能察觉画面在呼吸。
/// 周期与天气数据刷新无关，纯视觉，因此不需要可注入时钟。
const double kSceneKenBurnsPeriodS = 40;

/// Ken Burns 放大量（相对基准缩放）。
///
/// 上限由 `kSceneOverscan`（1.06）决定：缓推把画面放大到 `1 + 0.03 = 1.03`，
/// 仍在过扫余量内，所以**不会露出边缘**。改大这个值必须同步加大 overscan。
const double kSceneKenBurnsZoom = 0.03;

/// 场景交叉淡化时长（ms）：章节或昼夜切换时新旧素材叠化。
const int kSceneFadeMs = 350;

/// 顶部文字区高度占比：0 → 0.42 屏高。
/// 与 `tool/build_assets.py` 的 `INK_BAND_FRACTION` 必须一致（测试会核对配色表）。
const double kSceneInkBandFraction = 0.42;

/// 夜间「没有夜景素材」时把白天图压暗偏蓝的色与强度。
const Color kSceneNightDimColor = Color(0xFF3B4A6A);
const double kSceneNightDimAlpha = 0.78;

/// 顶部文字区局部压暗（U-03）：白字场景压黑，深墨场景提白。
const double kSceneBandScrimForInk = 0.14;
const double kSceneBandScrimForWhite = 0.22;

/// 二级页顶部场景带高度与内容面板起始位置（dp，均不含状态栏）。
const double kSceneBandHeightDp = 156;
const double kSceneSheetTopDp = 118;

/// 二级页底部渐变高度（dp）：列表滚到底时托住最后几行文字。
const double kSceneBottomScrimDp = 160;

/// 二级页雾面上沿的过渡高度（dp）：只柔化「标题带 → 内容」这一道边。
const double kSceneVeilFadeDp = 72;

/// 重力感应视差：静止噪声阈值，低于它不触发重绘。
const double kSceneTiltEpsilon = 0.0015;

/// 整图缩放的过扫系数：留出重力感应视差的余量。
const double kSceneOverscan = 1.06;

/// 叠加层平铺前的过扫系数（保证镜像平铺时不留缝）。
const double kOverlayOverscan = 1.2;

/// 视差最大位移（dp）。
const double kSceneParallaxDp = 16;
const double kSceneParallaxYDp = 14;

/// 闪电节奏周期（秒）。
const double kSceneLightningCycleS = 4.6;

/// 逐小时单元格宽度（dp）。24 点横向滚动只建可视区（Row 的 widget 数固定 24，量级可控）。
const double kHourCellWidth = 56;

/// 未来天气列表最多渲染条数（与 QWeatherApi.forecastDays、W-08、C-06 对齐；套餐上限见 qweather_api.dart 注释）。
const int kMaxForecastDays = 7;

// ---- 叠加层映射系数（强度/湿度/风 → alpha 与滚动速度）----
// 集中在这里是为了能一条命令调参（改完跑 `flutter run` 看效果），不要让公式散在 paint 里。

/// 雨：alpha = base + span × 降水强度，下限 floor。
const double kRainAlphaBase = 0.22;
const double kRainAlphaSpan = 0.78;
const double kRainAlphaMin = 0.15;

/// 雪：alpha = base + span × 相对湿度。
const double kSnowAlphaBase = 0.24;
const double kSnowAlphaSpan = 0.18;
const double kSnowAlphaMin = 0.18;
const double kSnowAlphaMax = 0.55;

/// 雾：alpha = base + span × 相对湿度。
const double kFogAlphaBase = 0.10;
const double kFogAlphaSpan = 0.42;
const double kFogAlphaMin = 0.12;
const double kFogAlphaMax = 0.55;

/// 叠加层滚动速度（屏高/秒）：基础值 + 每 km/h 增量。
const double kRainScrollBase = 0.85;
const double kRainScrollPerKmh = 0.04;
const double kSnowScrollBase = 0.11;
const double kSnowScrollPerKmh = 0.010;

/// 雪的叠加层额外缩放（平铺后雪花会显得过密）。
const double kSnowOverlayZoom = 0.62;

/// 横向漂移（dp）：基础值 + 每 km/h 增量，方向由风向决定。
const double kOverlayDriftBase = 8;
const double kOverlayDriftPerKmh = 0.6;
