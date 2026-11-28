---
status: "accepted"
date: "2026-11-26"
---

# 1.6.0 不开启 R8 混淆与裁剪

## 背景与问题

release 包 23.9MB / arm64，预算 25MB。开 R8 能再省几 MB，还能让类名不可读。
看起来是个「顺手做掉」的优化。

## 决策驱动

- **不能引入静默失败**：这是自用 + 国内商店分发，出问题没人帮我 debug 日志
- **必须回归的范围很大**：改 R8 要重跑通知、桌面小组件、分享、WorkManager 全链路真机回归
- **Kotlin 侧没有敏感逻辑**：Key 的保护靠和风的「包名 + 签名白名单」，不靠混淆
- **收益小**：包体还有 1.1MB 余量

## 备选方案

- **A. 开启 R8，新建 `proguard-rules.pro` 保住 `flutter_local_notifications`（GSON 反射）等插件**
- **B. 保持 `isMinifyEnabled = false`，本轮不做**

## 决策

选择 **B**。

`flutter_local_notifications` 依赖 GSON 反射，R8 裁剪掉反射用到的类会在**运行时**
才炸——而且往往只在特定路径（比如某个通知类型、某个厂商 ROM）才触发。
这类缺陷单测抓不到，静态分析也抓不到，只能靠真机全链路回归。

收工前引入一类新的静默失败不值当。记进 `docs/07 §3` 决策表，留到下次专门做。

## 后果

- 好：包体与类名保持现状，没有任何新的失败面
- 好：省下「全链路真机回归」这一整轮工作
- 坏：包体比理论最小值大几 MB；类名可读（但 Kotlin 侧无敏感逻辑）
- 中性：`isMinifyEnabled = false` 是 Android 的默认值，不做等于不写。**保持现状的成本是 0**

## 如何确认

`scripts/check_docs.sh` 有一段专门的断言：

```bash
if grep -q "workmanager.enableDataSyncForegroundService=true" android/gradle.properties; then
  bad "打开了 dataSync 前台服务（Play 特殊类型，需要声明表+视频）"
```

同类思路：`docs/07 §3` 记录了这条决策，`docs/06 §5` 的 E-01 门槛记录当前包体。
若将来真的开 R8，必须同时更新这两处，并补一轮真机回归记录到 `journal/`。

## 更多信息

- 决策原文：`docs/07 §3`（2026-11-26 行）
- 包体实测：`docs/06 §3`（arm64 23.9MB / armv7 21.8MB）
