/// L-01：定位结果的可用性判定（纯函数，便于单测）。
///
/// 隐私设计里位置是**可选**的：用户可以只给「大致位置」（`ACCESS_COARSE_LOCATION`）。
/// Android 12+ 对只授粗略定位的 App 会把坐标按 ~2km 栅格模糊，系统回报的 accuracy 常见
/// **2000m**（2026-11-20 真机实测：`lastKnown hAcc=2000`）。
///
/// **不按精度丢弃**（2026-11-21 决策）：天气按城市/区县取值，粗定位完全够用；
/// 而精度门限只会把真实定位判死——这正是「开局锁不到地点」的根因。所以这里只保留
/// 两条硬边界：模拟器的 `(0,0)` 哨兵、非法经纬度。
library;

/// 这个定位结果是否可用。
///
/// 只判两件事：
/// - `(0,0)` 哨兵（模拟器/错误数据）→ 不可用；
/// - 经纬度非法（越界、NaN）→ 不可用。
///
/// 精度（accuracy）**不参与判定**：粗定位 2000m、甚至几公里的偏差都接受，
/// 城市名由坐标反查（L-02）决定，天气也只到区县粒度。
bool isUsableFix({required bool isNullIsland, required bool isValid}) =>
    !isNullIsland && isValid;

/// 重新定位失败时给用户看的话术（state 层直接塞进 `lastMessage`，UI 弹 SnackBar）。
///
/// 放在 domain 而不是 ui：L-08 的「已在列表中/最多 20 个城市」也是同样的做法，
/// 避免 state 反向依赖 ui。
const String kRelocateDeniedMessage = '定位权限被拒绝，可在系统设置里开启';
const String kRelocateFailedMessage = '定位失败，请检查系统定位开关，或直接搜索城市';
