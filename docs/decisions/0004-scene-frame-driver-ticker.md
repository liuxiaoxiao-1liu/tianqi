---
status: "superseded by ADR-0007"
date: "2026-11-27"
---

# 场景帧驱动用 Ticker 并按章节档位节流

> ⚠️ **本文描述的做法已被 [ADR-0007](0007-scene-frame-driver-timer.md) 取代，不要照着实现。**
> 保留本文是为了记住当时的推理链——它每一步看起来都合理，错在了一个没人验证的前提上。

## 背景与问题

场景层需要按章节分档驱动动画：雨/雪/雾/雷要 30fps（叠加层在滚动），晴/多云只有
40 秒一轮的极慢 Ken Burns 缩放，8fps 就够。问题是：怎么让重绘率落在这两个档位上？

v1.1 的实现在 `scene_background.dart` 里用 `Timer.periodic(33ms)` 固定跑 30fps，
只受 `reduceMotion` 与「被二级页盖住」控制。当时有三个不满：

1. 定时器与 vsync 不对齐，120Hz 屏上看起来抖
2. 退后台照跑
3. 晴/多云也一直订阅加速度计

## 决策驱动

- **省电**：8fps 档的功耗应当明显低于 30fps 档
- **对齐 vsync**：视觉上不能抖
- **自动停**：退后台、被路由盖住时要停
- **可测**：帧率档位要能单测，不能只靠肉眼

## 备选方案

- **A. 继续用 `Timer.periodic`，只修生命周期问题**
- **B. 换 `Ticker`（vsync 对齐）+ `TickerMode`（路由盖住自动停）+ 生命周期观察，
  在 Ticker 回调里按 `frameIntervalUsFor()` 判断该不该推进时间轴**
- **C. 用 `AnimationController` 配 `vsync`，靠 `Duration` 控制**

## 决策

选择 **B**。理由：`Ticker` 天然对齐 vsync，`TickerMode` 能由 Navigator 自动关掉
「被路由盖住」这条路径（省掉自己写路由观察），生命周期用 `WidgetsBindingObserver`
补齐。三个不满都解决了。

档位判断写成纯函数 `shouldAdvanceFrame(now, last, minInterval)` 放进
`scene_types.dart`，与 `decideSceneInk` 同级，这样 8fps / 30fps 档位可以单测。

## 后果

- 好：vsync 对齐、路由盖住自动停、退后台能停、档位可单测
- **坏（当时没意识到，见 ADR-0007）**：`Ticker` 在**每个 vsync 都申请下一帧**。
  回调里的档位判断只挡住了「推进时间轴」，挡不住「引擎合成这一帧」。
  所以重绘率实际一直是屏幕刷新率（60/120fps），8fps 档位从未生效
- 中性：为绕开 vsync 量化漂移加了一个容差常量 `kFrameAdvanceToleranceUs = 4200`

## 如何确认

**这个决策的验证方式本身是有缺陷的，这也是它活了一个版本才被发现的原因：**

测试断言用的是 `tester.binding.hasScheduledFrame`。但 `Ticker` 每个 vsync 都排帧，
所以这个标志恒为 `true`——断言写成了「病征本身」，等于什么都没验。

正确的验证方式见 ADR-0007：读 State 的 `debugAdvanceCount`，断言 1 秒内推进
5–12 次（档位 8fps）。旧实现在这条断言下会是 60+ 次，立刻失败。

## 更多信息

- 执行过程、当时的测试改动：[`journal/v1.7.0.md`](../journal/v1.7.0.md) §场景动画一期
- 取代它的决策：[ADR-0007](0007-scene-frame-driver-timer.md)
- 当时的代码位置：`lib/ui/scene/scene_background.dart`（现已重写）
