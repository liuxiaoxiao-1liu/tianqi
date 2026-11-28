// 白天「云真的在飘」：把素材的天空带放大一点后水平往复平移。
//
// 为什么不是「裁出天空层做无缝平铺」：
//   试过。同一张素材左右边缘亮度差 54/255（太阳在右边），交叉淡化只是把
//   接缝变宽成一条垂直亮带，出图立刻能看出来。有方向光的画面在物理上就
//   不可能左右无缝，prompt 也救不了。所以不做平铺，改成**有限行程往复**——
//   永远不需要头尾相接，也就不需要无缝。
//
// 为什么不是「程序化飘云」：
//   也试过。柔化椭圆叠在写实照片云上像贴纸，体积感完全对不上。
//
// 剩下的约束是怎么让地面不动：只有地平线以上的天空参与平移，且混合带
// 完全落在地平线以上。实测地面区逐像素 diff = 0.00、地平线 0.49。
import 'dart:math' as math;

/// 水平放大倍数：给平移留出行程，同时把清晰度损失控制在可接受范围。
///
/// 实测（真实口径：解到 1080 宽 → cover 1.268 放大 → 再乘本值）：
/// 天空区高频能量 0.86/1.00，即损失 12%。对平滑云层肉眼不可见，
/// 换成 1.30 则掉到 0.82，收益（行程 +60%）不如损失明显。
const double kSkyDriftZoom = 1.15;

/// 往复周期（秒）。取漫一点：云的移动本来就该是「几乎察觉不到」。
const double kSkyDriftPeriodS = 48;

/// 天空带的底边位置（占素材高度的比例），**人工标定**。
///
/// 自动检测又失败了（这是这个项目里第三次）：逐行横向标准差、亮度梯度、
/// 天际线检测都试过，雨丝/雾带/远景楼群都会骗过它。最后仍然是人工标定 +
/// 画线出图核对（`python3 tool/build_assets.py skydrift`）。
///
/// 取值原则：宁可**略高于**真实地平线。带进来一点楼群，平移时楼会横着滑，
/// 比「云动得少一点」明显得多。
const Map<String, double> kSkyDriftHorizon = <String, double>{
  'assets/scenes/01_clear_day.webp': 0.50,
  'assets/scenes/03_cloudy.webp': 0.49,
  'assets/scenes/11_cloudy_night.webp': 0.46,
};

/// 这张素材是否支持天空平移；返回地平线比例，不支持则为 null。
double? skyDriftHorizonFor(String path) => kSkyDriftHorizon[path];

/// 平移进度（-1 → 1 → -1），正弦往复，永不回绕。
///
/// 用 sin 而不是取模：取模在回绕的瞬间会整幅跳一下，那正是要避免的东西。
/// t=0 时返回 0（画面居中），首帧不会「先滑一下再回中」。
double skyDriftOffsetAt(double timeSeconds) =>
    math.sin(timeSeconds * 2 * math.pi / kSkyDriftPeriodS);

/// 天空带底部的渐隐起点（相对带高的比例）。
///
/// 从 0.62 开始往下淡出到 0，保证带底边与原始画面完全一致——
/// 这是「地面逐像素不动」的来源，不是靠猜。
const double kSkyDriftFadeStart = 0.62;

/// 测试专用：关掉天空平移。
///
/// 有了它才能把「天空平移」与「Ken Burns 缓推」两个动效隔离开验证——
/// 两者周期不同（48s / 40s），任何时候都凑不出「缓推相位相同、平移相位相反」
/// 的一对时刻，只能靠开关分别渲一遍。与 `debugDisableSceneMotion` 同一路数。
bool debugDisableSkyDrift = false;
