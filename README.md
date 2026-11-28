# 晴岚天气（tianqi）

按 `docs/` 下设计文档实现的 Android 天气 App：**63 条在用算法**（v1.0 基线 71 条；S-01/S-03/S-05/S-08 四条单源下无调用者的路由算法按 P4-1 移除，S-04/C-10/U-07/W-15 四条在 1.2.1 瘦身中随死代码删除；另有 U-10 大屏响应式、L-09 城市分组两条 v1.2 扩展编号，不计入基线），Flutter 3.50 / Dart 3.14，本地优先、无账号、无广告、无遥测。

**状态（2026-11-28）**：版本 **1.7.0+10**。上架阻断项已落地——正式签名（自有证书）、包名
`com.qinglan.weather`、应用更名「晴岚天气」+ 自有图标、首启隐私同意与独立隐私政策页、
关闭系统云备份、依赖合规清单、API Key 改为和风官方「Android 应用限制」（绑定包名 + 签名
SHA-1，Key 即使被提取也无法在别人的 APK 里使用；转发层方案已停用，见 [docs/archive/11](docs/archive/11-API转发层（历史）.md)）；P1 的 7 个功能缺陷
（停刷/死开关/定位城市名/列表温度/数据丢失加固/预报天数固定 7 天）已修并有验收测试；新增搜索页「附近城市 / 最近搜索」、天气卡片分享、诊断包导出、AQI 24 小时趋势、每日天气通知、桌面小组件（4×2 / 2×2）与跟随系统的深色主题。
**v1.2.1 瘦身清理**：删掉对用户无意义的「数据预算」滑块与成本降频提示、重复的 LIVE 绿点与湿度、生活指数卡片（今日建议已覆盖）、空邮箱反馈入口与内部算法索引文案；同时清掉 4 个无调用的算法文件、1 个无引用的省略号算法和 2 个无用依赖（APK 不再申请 `ACCESS_NETWORK_STATE`）。
逐项状态见 [docs/07](docs/07-发布待办清单.md)（未完成项 + 决策 + 全项索引）；仍未做的是需要外部账号/真机或属于新功能的部分
（备案与商用授权、服务端推送、TalkBack 实测、多网络实测）。

**v1.5.0 可靠性补强（2026-11-26）**——按「三轮代码审查 + 社区方案调研」修掉一批
「纯函数写好了、生产没接上」的隐患：请求预算改为**跨重启持久化**（日界改东八区当地日、
月界改自然月，此前杀进程重开计数归零）；C-11 的**低电量降频**与**网络恢复重试**终于有数据源
（走原生通道，零新增依赖）；新增**三层全局错误捕获**写入本机环形缓冲（不上传，随诊断包导出）；
设置页新增「让提醒更可靠」——检测电池优化/后台限制并一键跳到对应系统页面（这是「杀后台后
收不到通知」的真因，任何插件都绕不过厂商电池管理）；提醒提前量下限抬到 15 分钟（原来 5/10
分钟比 inexact 闹钟的系统抖动还短）；缓存写入改为原子顺序并清理孤儿条目。

**v1.6.0 首启权限引导（2026-11-26）**——隐私同意之后加一页权限引导，把三个**会真正弹系统框**
的权限一次性走完（通知 → 定位 → 电池优化），每项写明用途、可「稍后再说」，三项全允许则自动进主屏。
项目共 12 条权限，另外 8 条（`INTERNET`/`ACCESS_NETWORK_STATE`/`VIBRATE`/`WAKE_LOCK`/
`RECEIVE_BOOT_COMPLETED`/`FOREGROUND_SERVICE` 等）是 Android 的普通权限，安装即授予、**系统不提供
任何弹框 API**，页面底部如实说明而不是假装「全都问过了」。老用户升级不会突然被塞这一页（无标记 = 已走过），
需要补开时走设置页「让提醒更可靠」。

**v1.7.0 场景动起来（2026-11-28）**——背景图 40 秒一个周期在 1.00↔1.03 之间呼吸缩放（Ken Burns），
晴夜叠 90 颗程序化星空 + 每 20–44 秒一颗流星，晴天在真实高光位置画一圈缓慢呼吸的光晕。
补齐「多云夜景」「白天雷暴」两张素材后 **6 章节 × 昼夜 = 12 格全部有真图**，不再有「白天图压暗当夜景」。
帧率分档（雨/雪/雾/雷 30fps、晴/多云 8fps）——此前 Ticker 跟随 vsync 实际跑满 60/120fps，纯属白烧电。
顺带修掉 v1.1 遗留的一个缺陷：视差被错误地与逐帧动画绑死，导致最常看的晴/多云反而没有视差。

**v1.1 新增：写实场景背景**——主屏背景是 6 个天气章节 × 昼夜的实拍感整图 + 雨/雪/雾/雷叠加层，
章节与浓度由已采集数据驱动（降水量、湿度、风向、昼夜）；前景明暗由素材「顶部文字区」的平均色算对比度
决定（U-03），静态章节不跑动画，关闭开关即退回渐变。素材母版在 `design/source/`，用 `tool/build_assets.py`
一键重建（`pack` 打包 / `palette` 生成配色表 / `verify` 校验）。

> 文档索引：[`docs/README.md`](docs/README.md)（01–14 各是什么、该读哪份）
> 设计文档：产品边界与架构 [`docs/01-设计文档.md`](docs/01-设计文档.md) · 接口契约 [`docs/02-接口与数据契约.md`](docs/02-接口与数据契约.md) · 算法手册上 [`docs/03-算法手册-数据与天气.md`](docs/03-算法手册-数据与天气.md) · 算法手册下 [`docs/04-算法手册-状态与交互.md`](docs/04-算法手册-状态与交互.md) · 数据源 [`docs/05-数据源选型与替换.md`](docs/05-数据源选型与替换.md)
> 实现索引与验收记录：[`docs/06-实现与验收.md`](docs/06-实现与验收.md)

## 数据源：和风天气（唯一）

2026-11-15 决定**全量切换和风天气、不做第二源兜底**：预报（实况/逐小时/7 天）、官方中国国标 AQI、官方预警、分钟级降水、城市搜索全部来自和风。Open-Meteo 及其调试代理链路已删除。

构建必须注入开发者专属 API Host 与 KEY（公共域名 `geoapi.qweather.com` 自 2026 年起已停用）：

```bash
cp tool/qweather.env.example tool/qweather.env   # 填 QWEATHER_HOST / QWEATHER_KEY（不入库）
source tool/qweather.env
flutter build apk --debug \
  --dart-define=QWEATHER_HOST="$QWEATHER_HOST" \
  --dart-define=QWEATHER_KEY="$QWEATHER_KEY"
```

未注入时 App 仍可启动，但角标显示「数据源未配置」——这是刻意 fail-fast，不再伪装成网络错误。

真实接口冒烟（不参与 CI，会联网、消耗免费额度）：

```bash
dart run tool/smoke_qweather.dart
```

## 快速开始

本机环境（已配置 `scripts/env.sh`，含国内镜像）：

```bash
source scripts/env.sh      # Flutter/Android PATH、PUB_HOSTED_URL=https://pub.flutter-io.cn
flutter pub get
flutter run                # 需要已连接的 Android 设备
```

质量门禁（对应设计文档 §8.4）：

```bash
scripts/check.sh           # E-08 层次检测 + 文档一致性 + analyze 零告警 + flutter test
scripts/coverage.sh        # 分层覆盖率（state/domain/data/ui），--check 可卡下限
scripts/screenshot.sh      # 真机截图管线（--check 可无设备自检）
flutter test integration_test  # 端到端（需真机/模拟器，CI 不跑）
scripts/build_release.sh   # release APK，按 ABI 拆分（E-01），自动读取 tool/qweather.env
```

发布构建（P0-7：Key 用和风「Android 应用限制」保护，**不需要服务器**）：

```bash
cp tool/qweather.env.example tool/qweather.env     # 填 QWEATHER_HOST + QWEATHER_KEY
scripts/build_release.sh                           # 自动 source tool/qweather.env
```

Key 会被编译进 `libapp.so`，但和风控制台已按**包名 + 签名证书 SHA-1** 做了白名单：请求头
`X-Android-Package-Name` / `X-Android-Cert` 不匹配就拒绝，所以别人提取出 Key 装进自己的 APK 也用不了。
（历史备份方案「API 转发层」已停用，见 [docs/archive/11](docs/archive/11-API转发层（历史）.md)。）

签名凭据放 `android/key.properties`（不入库）；`scripts/build_release.sh` 缺它会直接失败，
不静默回落到 debug 签名（裸 `flutter build apk --release` 才会回落并告警）。

## 素材管线（写实背景）

```bash
python3 tool/build_assets.py pack      # design/source/*.{webp,png} → assets/{scenes,overlays}/*.webp
python3 tool/build_assets.py palette   # 采样顶部文字区平均色 → lib/ui/scene/scene_palette.g.dart
python3 tool/build_assets.py verify    # 素材 / 配色表 一致性
```

改了素材就必须重跑 `pack` + `palette`：`flutter test` 里有三条对应用例（存在性、实际尺寸、平均色 ±6/255），
漏跑会直接红。带水印的 AI 原始导出留在 `design/raw-export/`（已 gitignore）。

## 目录结构

```
lib/
├── core/        L0 零依赖：Clock / RandomProvider / Result / 单位类型 / SHA-1 / 启动埋点
├── domain/      L1 纯函数算法（禁止 IO、Flutter、系统时钟）
│   ├── models/  数据模型（不可变，带单位后缀字段名）
│   ├── time/    T-01
│   ├── weather/ W-01…W-16（W-15 已移除）
│   ├── aqi/     Q-01…Q-04
│   ├── cache_policy/ C-01 C-02 C-06 C-07
│   ├── policy/  C-05 C-08 C-09 C-11
│   ├── search/  L-02 L-03 L-04 L-05 L-06 L-07 L-08
│   ├── provider/ S-02/S-06/S-07/S-09（能力位、映射、预警、码表）
│   ├── advice/  W-16 规则表
│   ├── merge/   T-04
│   ├── view/    ViewData 与一次性派生（渲染前算好，UI 不自算）
│   └── geo/     haversine（L-02/L-03/L-08 共用一份实现）
├── data/        L2 HTTP / 校验(T-03) / 缓存 / 仓库（SWR+去重+重试）/ 健康度 / 定位 / 设置
│   ├── api/     qweather_api（v1 天气 + 空气质量 + 预警 + v7 分钟级 + GeoAPI）
│   └── provider/ qweather_provider（唯一实现的 WeatherProvider）
├── state/       L3 Riverpod Notifier：页面状态合成、城市、搜索、设置、刷新调度
└── ui/          L4 主题（U-02/U-03）、绘制（U-01）、动效（U-04/U-08）、布局（U-06/U-10）、手势（U-09）
    ├── theme/      令牌（W-03）、渐变（U-02）、对比度（U-03）
    ├── paint/ motion/ layout/ gestures/    U-01/U-04/U-06/U-08/U-09/U-10
    ├── scene/      写实场景层：素材索引 / 解码缓存 / 配色表（生成）/ 绘制 / 动画生命周期
    ├── navigation/ 路由观察者（页面被盖住时停掉场景动画）
    ├── strings.dart / material.dart / u05_budget.dart
    ├── screens/    home / cities / search / settings / about
    └── widgets/    预警条、AQI 卡、逐小时、7 天、建议、骨架、二级页统一壳…
```

依赖方向只能向下（core → domain → data → state → ui），由 `tool/layer_check.dart`（E-08）在 `scripts/check.sh` 本地门禁中强制（项目未接远端 CI）。

## 数据源与合规

| 项 | 现状 |
|---|---|
| 数据源 | 和风天气 QWeather（`data/provider/qweather_provider.dart` + `data/api/qweather_api.dart`），按量计费、明确可商用 |
| 接入版本 | 天气/空气质量/预警用 **v1**（字段带单位与概率），分钟级用 **v7**（`/v7/minutely/5m`），城市搜索用 **GeoAPI v2** |
| 能力位 | forecast/hourly/daily/minutely/alert/aqiCn/geocode 全部实现；预警/官方 AQI 不再降级 |
| 署名 | 设置页/关于页按《注明来源》条款标注和风天气并附链接；预警保留原始发布机构与时间 |
| 隐私 | 权限只有 `INTERNET` / `ACCESS_COARSE_LOCATION`（大致）/ `ACCESS_FINE_LOCATION`（精确，可选）/ `POST_NOTIFICATIONS`（开通知才申请）/ `RECEIVE_BOOT_COMPLETED` / `VIBRATE` / `WAKE_LOCK` + `ACCESS_NETWORK_STATE` + `FOREGROUND_SERVICE(_SHORT_SERVICE)`（其中 `ACCESS_NETWORK_STATE` 自 1.5.0 起由本应用 manifest 显式声明——C-11 读连通性要用；其余随后台预警轮询的 `workmanager` 合入。均为普通权限，安装即授予；没有后台位置、没有精确闹钟）；坐标只保存在本机（缓存快照 + `location:lastKnown` 48h，过期即删），**不上传、不参与系统云备份**；加速度计只用于背景视差、不落盘；无远程上报。文案与实现一致（2026-11-16 修正；权限以 `docs/10` 与 release 合并清单为准） |
| 地理数据红线 | 不做本地城市库/索引（05 §9）；搜索只按用户查询实时请求，L-07 缓存 ≤50 条 |

> ⚠️ 和风免费额度 5 万次/月，但**一轮刷新约 7 次 HTTP**（预报拆 3 个端点 + 预警 + AQI + AQI 趋势 + 分钟级）→ 1,000 DAU 的月成本需按实际轮次估算，刷新间隔调档见 `docs/05` §5.2b。
> `RequestBudget` 的日上限按「刷新间隔 × 分区数 + 手动余量」推导（15 分钟档 = 520 分区请求/天），**不会再出现 15 分钟档半天就静默停刷**（P1-1，有 24h 模拟测试）。

## 质量门禁现状

> **数字只在一处维护**：[`docs/06` §3](docs/06-实现与验收.md)。这里只留结论，避免多处抄写漂移
> （2026-11 曾出现 README / docs/06 / docs/07 / CHANGELOG 四处数字不一致）。

- `dart analyze` 零告警；`tool/layer_check.dart` 分层检查通过（层数 core→domain→data→state→ui）
- `scripts/check_docs.sh` 38 条断言全绿（包名/签名/隐私承诺/常量/依赖/规模）
- `flutter test` 全绿；用例数、覆盖率、包体、冷启动与帧时数字见 `docs/06` §3 与 §7
- 真机（OnePlus PLR110 / Android 16）已验证：端到端 4/4、分享面板、定位锁定（福建省·湖里）、
  桌面小组件真实数据、深色模式与隐私文案一致

验收细节与真机记录见 [`docs/06`](docs/06-实现与验收.md)；发布待办见 [`docs/07`](docs/07-发布待办清单.md)；
历史归档（多源架构、逐屏验收记录、发布执行记录）在 [`docs/archive/`](docs/archive/)。

界面截图：[`docs/screenshots/`](docs/screenshots)——`86`–`96` 是现行透明显影基线（2026-11-21，含分享卡片与桌面小组件），
`55`–`65` 是 v1.2 基线，`01`–`54` 是 v1.0/v1.1 的历史基线（逐屏手记见 [`docs/archive/06`](docs/archive/06-真机验收记录（历史）.md)）。

![透明显影：主屏（摄于 OnePlus PLR110，1272×2800）](docs/screenshots/86-v130-transparent-home.png)
