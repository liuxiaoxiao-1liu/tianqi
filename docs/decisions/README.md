# 架构决策记录（ADR）

这里记录**一次选择及其取舍**：为什么选 A 不选 B，被什么推翻。

格式取 [MADR](https://adr.github.io/madr/) 精简版。不追求流程仪式，只用它的核心构件——
**`status` 字段与取代链**——这正是 1.7.0 出事时缺的东西。

## 索引

| # | 标题 | 状态 |
|---|---|---|
| [0001](0001-single-weather-provider.md) | 唯一数据源用和风天气，删除多源路由层 | accepted |
| [0002](0002-location-manager.md) | 定位强制走 AOSP LocationManager，不用 fused provider | accepted |
| [0003](0003-privacy-page-generated.md) | 隐私政策公开页由应用内正文生成，不手写第二份 | accepted |
| [0004](0004-scene-frame-driver-ticker.md) | 场景帧驱动用 Ticker 并按章节档位节流 | **superseded by [0007](0007-scene-frame-driver-timer.md)** |
| [0005](0005-sky-drift-pingpong.md) | 天空带放大 1.15 后正弦往复平移，而非裁层平铺 | accepted |
| [0006](0006-no-r8-minify.md) | 1.6.0 不开启 R8 混淆与裁剪 | accepted |
| [0007](0007-scene-frame-driver-timer.md) | 场景帧驱动改用 Timer.periodic，不用 Ticker | accepted（supersedes 0004） |

## 取代链

```
0004 场景帧驱动 = Ticker + 档位节流   (2026-11-27)
  └─ superseded by ─>  0007 改用 Timer.periodic   (2026-11-28)
                       原因：Ticker 每个 vsync 都排帧，节流只挡住时间轴、
                       挡不住引擎合成。真机 CPU 763% → 18%
```

**为什么不删掉 0004**：它的推理链每一步都合理，错在一个没人验证的前提
（「节流能控制重绘率」）。删掉它，下次就会有人重新走一遍这条路。
保留它、标注推翻理由，才是有效的组织记忆。

## 什么时候该写一条 ADR

写，当满足**任一条**：

- 这个选择**否掉了**另一个看起来合理的方案（未来会有人重新提）
- 涉及成本、性能、合规等难以回退的约束
- 有点违反直觉，新人看到代码会问「为什么不那样做」

不写：能直接从代码读出来的实现细节、纯风格约定、一次性调试手法。

## 写作要求

1. **`status` 与 `date` 必须有**（门禁会校验）。`status` 取值：
   `proposed` / `accepted` / `rejected` / `deprecated` / `superseded by ADR-NNNN`
2. **被取代时双向标注**：新 ADR 写 `supersedes: ADR-NNNN`，旧 ADR 的 `status`
   改为 `superseded by ADR-NNNN`，并在正文顶部加一行警告「不要照着实现」。
   门禁会校验这条链的双向一致性。
3. **必须有「如何确认」**：写清哪个测试、哪条命令、哪次真机测量在验证这个决策。
   没有确认方式的 ADR 等于没写——它会悄悄失效而没人知道（0004 就是这样）。
4. **「后果」里必须写坏处**。只写优点的 ADR 是宣传材料，不是决策记录。
5. **在索引表的对应行更新状态**，门禁会校验索引与目录一致。

## 与另外三处的关系

| 位置 | 回答 |
|---|---|
| `docs/01`–`04`、`06` | **现在**是什么样 |
| **本目录** | **为什么**这么选、被谁取代 |
| [`docs/journal/`](../journal/) | 当时**先后做了什么**、试错过程 |
| [`docs/archive/`](../archive/) | 已彻底失效、仅留追溯 |

编号习惯：`NNNN-短横线标题.md`，四位序号，不复用。
