# 历史缺陷档案（测试驱动发现）

> **本文是过程记录，不是现状。** 记录 1.0–1.7 交付期间的做法、取舍与被推翻的方案。
> 查现状看 [`docs/06`](../06-实现与验收.md)；查决策看 [`docs/decisions/`](../decisions/)。
> 对应版本：**1.0–1.7** · 归档日期：跨版本，不冻结

## 历史缺陷档案（测试驱动发现）

> **这张表是历史，不是现状。** 两列都要按「当时是什么问题 → 当时怎么修的」读。
> 其中第 23 条的修法**已被 [ADR-0007](../decisions/0007-scene-frame-driver-timer.md) 推翻**（表内另有标注），照它去实现会退回一个 763% CPU 的版本。
> 想知道某个机制**现在**是什么样，只看 [`docs/01`](../01-设计文档.md) 与 [`docs/04`](../04-算法手册-状态与交互.md) 的规格——本文整篇都是时间线。

| # | 位置 | 当时的缺陷 | 当时的影响与修法 |
|---|---|---|---|
| 1 | `data/health/request_budget.dart` | 首次请求 `?? const <int>[]` 后 `removeWhere` | **任何 key 的第一次抓取都抛异常**（预报/AQI/分钟级全挂）。改为可变列表 |
| 2 | `domain/format/t06_format.dart` | `fixed()` 先取整再 `toStringAsFixed` | 1 位小数样式全错（m/s、UV、距离、降水）。改为按小数位缩放后 half-away |
| 3 | `domain/weather/w15_prob_smooth.dart`（已移除：1.2.1 瘦身清理） | 循环从 1 到 n-2，首尾未平滑 | 与手册 W-15「边界用可用邻居加权」不一致（历史留档） |
| 4 | `domain/provider/s09_code_map.dart` | 102/103 与 501/503 指向同一 WMO 码 | 违反 S-09 反向唯一性；用 `composite:` 前缀显式声明同义码 |
| 5 | `domain/models/hour_point.dart` | 数组元素 `null` 未处理 | 契约 §4.2「元素级可空」下直接崩 |
| 6 | `state/city_notifier.dart` | `copyWith(lastMessage: null)` 无法清空 | 「已在列表中」提示永久残留 |
| 7 | `domain/time/t01_time_base.dart` | `secondsUntilDayEnd = dayStart + 86400 - t` | DST 春季跃变日**切换前**算错 1 小时。改为向前探索真实的「下一个当地 00:00」 |
| 8 | `domain/policy/c11_schedule.dart` | `30 * (1 << (k-1))` 大 k 溢出为 0 | 探测间隔变成 0 秒（热循环）。k ≥ 5 直接封顶 300s |
| 9 | `ui/widgets/section_title.dart` | `HintPill` 的 `Row` 内 `Text` 无 `Flexible` | 系统字号 2.0 时右侧溢出 136px（R8 风险）。Widget 测试捕获 |
| 10 | `data/repository/weather_repository.dart` | AQI 的健康度 key 用了 `forecast` 能力位 | 预报连续失败会把 AQI 一起打进降级域，违反 E-07 隔离。改用 `aqiCn` 维度 |
| 11 | `domain/weather/w12_daylight_uv.dart` / `w13_sun_progress.dart` | 按手册「sunrise == sunset → 极昼 86400」实现 | **真实接口实测：相等代表极夜**（特罗姆瑟/朗伊尔城 12-21：`sunrise == sunset == 当地 00:00`，`daylight_duration = 0`；极昼则是 `sunset = 次日 00:00` 且 duration 86400）。原实现会把极夜显示成「24小时00分 + 极昼」。改为优先用 `daily=daylight_duration`，缺失时才回退差值，两者都没有则 `unknown` 显示「—」 |
| 12 | `data/repository/swr.dart` / `weather_repository.dart` | `force` 没传进 `swrStream`：缓存仍在 TTL 内时直接 emit FRESH；`watchForecast` 里还留着 `if (!force && cached != null) {}` 空壳 | **下拉刷新 / 重试在缓存新鲜期完全不发请求**（真机实测：只有 minutely 分区重取）。`swrStream` 增加 `force` 参数，三个分区调用点全部透传；删掉空壳判断 |
| 13 | `state/weather_notifier.dart` | `buildViewData(settings: ref.read(settingsProvider))` 只读不监听 | **改单位要等下一次加载才生效**（真机实测：设置里选 °F，回首页仍是 °C）。改为记录合成输入并在 `settingsProvider` 变化时用 `_recompose()` 重算 ViewData，不发请求 |
| 14 | `ui/screens/home_screen.dart` | `if (state.page.showRetry)` 无条件渲染 `RetryBanner` | 无缓存的 FATAL 状态也显示「刷新失败，正在显示旧数据」，而页面里没有任何数据（C-09 的 `showRetry` 在 FATAL 下也为 true）。改为 `showRetry && view != null`，FATAL 只用 ErrorView 自己的重试按钮 |
| 15 | `ui/widgets/degraded_badge.dart` | `Semantics(label:)` 未排除子节点语义 | 降级角标被 TalkBack 连读两遍（真机 dump：`服务暂时不可用\n服务暂时不可用`，E-05）。加 `excludeSemantics: true` |
| 16 | `ui/widgets/hourly_strip.dart` / `daily_list.dart` | 表头/概率行/日期列/温度列全是固定高度与固定宽度 | **系统字号 1.7 / 2.0 时逐小时表头、曲线温度、概率行被裁切，7 天行左右两列互相挤压**（Widget 测试只断言「无异常」，绝对定位不会抛 overflow，所以没抓到）。改为按字号放大几何、按档位降低曲线标签密度、列宽按可用宽度比例封顶 |
| 17 | `data/api/qweather_api.dart` | 污染物单位只认 ASCII `μg/m3`，而和风真实返回 **`μg/m³`（上标 ³）** / CO 为 `mg/m³` | **换源后真机 AQI 只有官方数值、污染物全部 null（明细整段消失）**。冒烟发现，单位归一改为「³→3、µ→μ、去空格」，并补 `mg/m³ → ×1000` 用例；真机复验 pm25=28、CO=0.5mg/m³ |
| 18 | `ui/scene/scene_types.dart` / `scene_painter.dart` | 夜间压暗按「章节有没有夜景槽位」判断 | **雷夜被压两次**：`07_thunder_night` 本身就是夜景，却因为不在夜景表里又被乘 `0xFF3B4A6A ×0.78`（亮度整体 ≈×0.4），闪电之外几乎全黑。夜景表补上 thunder，白天 thunder 改用雨景 + 闪电叠加层 |
| 19 | `ui/scene/scene_types.dart` | 前景明暗只看整图平均亮度（`luma > 0.52`），没有对比度概念 | **U-03 在写实路径失效**：多云白天顶部文字区白字只有 **2.07:1**（叠 hero 压暗后 3.34:1 仍不达标），雨白天 2.88:1。改为采样素材「顶部 42% 文字区」平均色，走 U-03 同一个 `pickForeground`；12 种组合实测全部 ≥4.5:1（多云/雨/雪/雾选深墨 6.05–13.95，晴/夜景选白字 5.94–15.76） |
| 20 | `ui/screens/home_screen.dart` / `scene_page_scaffold.dart` | 前景色先按渐变估算，等素材解码完再按真实亮度翻转 | **首帧文字颜色跳变**（雾白天最明显：先白字、解码后变深墨，肉眼可见 200–400ms）。配色表改为构建期算好（`scene_palette.g.dart`），前景在解码前就定案，跳变消失 |
| 21 | `ui/scene/art_book.dart` | 先解整图，再 `rootBundle.load` 同一张图解 24px 缩略图算亮度 | 同一素材被读两次、解两次。亮度改在生成期算进配色表，运行时只解一次整图 |
| 22 | `ui/scene/art_book.dart` | 解码失败没有记忆 | 素材缺失/损坏时 30fps 画布会**每帧重新 load+decode**（每秒 30 次失败重试）。加 `_failed` 集合：失败一次就退到渐变，不再重试 |
| 23 | `ui/scene/scene_background.dart` | 30fps 用 `Timer.periodic(33ms)`，只受 reduceMotion 与「被二级页盖住」控制 | 定时器与 vsync 不对齐（120Hz 屏抖动），且**退后台照跑**、晴/多云也一直订阅加速度计。改 `Ticker`（vsync 对齐）+ `TickerMode`（路由盖住自动停）+ 生命周期观察；静态章节帧循环彻底停掉，视差加了静止噪声阈值。<br>⚠️ **本条「改 Ticker」的部分已被 [ADR-0007](../decisions/0007-scene-frame-driver-timer.md) 推翻**：Ticker 在每个 vsync 都排帧，节流只挡住时间轴、挡不住排帧，实际一直跑满 60/120fps（真机 CPU 763%）。现在保留的只有生命周期观察与 TickerMode 停帧，驱动本身是 `Timer.periodic` |
| 24 | `ui/screens/home_screen.dart` | 交叉淡化用 `AnimatedSwitcher` | 过渡期新旧两个子树同时渲染：主页约 7 个 `BackdropFilter(blur 18)` 齐跑，正是最容易掉帧的时刻。淡化移进绘制层（旧图垫底 + 新图按进度叠上），单图层、单 ticker |
| 25 | `ui/scene/scene_painter.dart` | 没重写 `CustomPainter.hitTest` | 默认返回 true：背景层会吞掉落在照片区域上的命中测试（当前被内容层盖住所以没发作）。改为恒返回 false |
| 26 | 素材管线 | 只存在于已删除的 `ui_demo/tool/`，主工程无法重建素材 | 管线迁到 `tool/build_assets.py`（`pack` / `palette` / `verify`），母版进 `design/source/`；顺带按屏宽重打包（1440→1280，q85）与叠加层（q88），**包体 24.4MB → 22.3MB**，画面 PSNR 40.6–44.5dB（肉眼无差） |


