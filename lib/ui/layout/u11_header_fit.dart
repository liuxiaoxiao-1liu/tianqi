/// U-11 首页标题适配：长城市名时给标题让位。
///
/// 真实案例（2026-11-20 真机）：反查出来的城市名是「福建省·湖里」（5 字以上），
/// 标题行还要塞 LIVE 胶囊 + 箭头 + 三个圆形按钮，结果被省略成「福建…」——
/// 用户看到的是「定位没锁上」，实际是**名字被挤断了**。
///
/// 规则：名字不超过 [kLivePillMaxCityChars] 字时保留 LIVE 胶囊（新鲜度信号）；
/// 超过就把胶囊让给名字（新鲜度另由「刚刚/9 分钟前」那行承载，信息不丢）。
library;

/// 城市名超过这个字数，就让 LIVE 胶囊给标题让位。
///
/// 取 5：「浙江·杭州」= 5 字正好放得下；「福建省·湖里」= 6 字已经放不下。
const int kLivePillMaxCityChars = 5;

/// 首页标题是否还显示 LIVE 胶囊。
bool shouldShowLivePill(String cityName) =>
    cityName.runes.length <= kLivePillMaxCityChars;
