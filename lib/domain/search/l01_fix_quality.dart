/// L-01：定位结果的接受规则（纯函数，便于单测）。
///
/// 隐私设计只申请**粗略定位**（`ACCESS_COARSE_LOCATION`，见 §5.3）。Android 12+
/// 对只授粗略定位的 App 会把坐标按 ~2km 栅格模糊，系统回报的 accuracy 常见
/// **2000m**（2026-11-20 真机实测：`lastKnown hAcc=2000`）。
///
/// 原先的「精度 <= 1000m 才接受」在这套权限模型下**必然拒绝自己的定位结果**，
/// 于是每次启动都会掉到默认城市（上海）——这是「开局锁不到地点」的直接原因。
///
/// 天气按城市/区县取值，1–5km 的误差对结果没有实质影响，因此门限放宽到
/// [kMaxFixAccuracyM]；真正的城市名由坐标反查（L-02）决定，不依赖精度。
library;

/// 可接受的最大定位精度（米）。
///
/// 5km ≈ 一个区县的尺度：和风按坐标返回的是区县级天气，再准也没有更多信息量。
const double kMaxFixAccuracyM = 5000;

/// 是否接受这个定位结果。
///
/// - `(0,0)` 哨兵（模拟器假定位）与非法经纬度 → 拒绝；
/// - accuracy 为 NaN / 无穷 → 拒绝（数据不可用）；
/// - accuracy 为 0 视为「未知精度」（部分网络定位会这么报）→ 接受；
/// - 其余按 [kMaxFixAccuracyM] 判定。
bool acceptFix({
  required double accuracyM,
  required bool isNullIsland,
  required bool isValid,
}) {
  if (isNullIsland || !isValid) return false;
  if (accuracyM.isNaN || accuracyM.isInfinite) return false;
  return accuracyM <= kMaxFixAccuracyM;
}

/// 重新定位失败时给用户看的话术（state 层直接塞进 `lastMessage`，UI 弹 SnackBar）。
///
/// 放在 domain 而不是 ui：L-08 的「已在列表中/最多 20 个城市」也是同样的做法，
/// 避免 state 反向依赖 ui。
const String kRelocateDeniedMessage = '定位权限被拒绝，可在系统设置里开启';
const String kRelocateFailedMessage = '定位失败，请检查系统定位开关，或直接搜索城市';
