---
status: "accepted"
date: "2026-11-28"
supersedes: "ADR-0004"
---

# 场景帧驱动改用 Timer.periodic，不用 Ticker

## 背景与问题

真机上量 CPU 时发现：主屏静置、晴夜场景、不滚动不触摸，进程 CPU **763%**，
`top` 显示 82–86%，`1.raster` 单线程累计 55393 ticks。

对照组非常干净：同一个场景层，设置页把 `reduceMotion` 置 true 后 **0.0%**；
主屏关掉「写实场景背景」也是 **0.0%**。所以问题在场景层的帧驱动。

## 决策驱动

- **电量和发热**：这是唯一会体现在用户感知上、却不体现在任何测试产出上的质量指标
- **文档与实现必须一致**：文档写 8fps，实际跑 120fps，这本身就是缺陷
- **不要再留死人逻辑**：绕开 vsync 漂移的容差常量若不再需要就删掉

## 备选方案

- **A. 保留 Ticker，在回调里 `continue` 得更狠一些** —— 无效。节流只挡住时间推进，
  排帧仍发生，病根不动
- **B. 保留 Ticker，但用 `SchedulerBinding.instance.scheduleFrameCallback` 手动控制**
  —— 绕远路，仍在 vsync 体系内，不如直接不用 vsync
- **C. 换 `Timer.periodic` 按目标帧率直接驱动重绘**

## 决策

选择 **C**。

根因是 `Ticker` 在**每个 vsync 都申请一帧**（这是它的契约，不是 bug）。
[ADR-0004](0004-scene-frame-driver-ticker.md) 在回调里按 `frameIntervalUsFor()`
判断「该不该推进时间轴」——这只挡住了时间推进，**没挡住引擎合成**。120Hz 屏
就是每秒 120 次重新合成整个 1272×2800 场景层。

`Timer.periodic` 不参与 vsync 调度，周期就是声称的周期，重绘率真的落到 8/30fps。

**顺带作废一个东西**：为绕开 vsync 量化漂移加的 `kFrameAdvanceToleranceUs = 4200`
（120Hz 每拍 8333µs，4 拍 33332µs 差 1µs 不到 1/30 秒，严格 `>=` 会退到 24fps）。
定时器不对齐 vsync，没有这个问题，所以该常量与 `shouldAdvanceFrame` 一并删除，
不留死代码。

## 后果

- 好：静置 CPU **763% → 17–20%**，降约 40 倍
- 好：动画观感不变（两帧 diff 3.83，差异>8 的像素占 11.6%）
- 好：少了一个容差常量与一段节流逻辑
- 坏：不再 vsync 对齐。8fps 档每帧停 125ms，本来就与 vsync 无关；
  30fps 档若显示器是 120Hz，可能出现轻微不均匀。实测肉眼未察觉，接受
- 中性：`TickerMode` 仍然保留用于「路由盖住时停帧」，它不是 Ticker 实例本身

## 如何确认

**测试要往更严的方向改，而不是放宽。** 旧断言用 `tester.binding.hasScheduledFrame`
——那恰好是病征本身，`Ticker` 每个 vsync 都排帧所以恒为 true，等于没验。

现在读场景层 State 的 `debugAdvanceCount`（`@visibleForTesting`）：
推进次数 == 真实重绘次数。`test/ui/scene_layer_test.dart` 断言 1 秒内 **5–12 次**
（档位 8fps），旧实现在这条断言下会是 60+ 次。「被路由盖住」那条也从
「不排帧」改成「推进次数归零」。

**真机复验**：`/proc/<pid>/stat` 采样，三轮分别为 17% / 18% / 20%。

以后场景类改动必须带一次真机 CPU 采样——静态分析、单测、离屏出图三轮都抓不到
这类缺陷，因为它不体现在任何产出物上，只体现在电量和发热里。

## 更多信息

- 完整排查过程：[`journal/v1.7.0.md`](../journal/v1.7.0.md) §真机验证
- 被取代的决策：[ADR-0004](0004-scene-frame-driver-ticker.md)
- 代码：`lib/ui/scene/scene_background.dart`（`_timer` / `_onTimer`）
