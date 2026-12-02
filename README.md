# 晴岚天气（tianqi）

按 `docs/` 下文档实现的 Android 天气 App：算法层（`lib/domain/`）为纯函数层，**73 条算法登记 / 8 个前缀组**（T/W/Q/C/L/S/U/E，清单、函数名与阈值见 [`docs/03-算法.md`](docs/03-算法.md)），Flutter 3.50 / Dart 3.14，本地优先、无账号、无广告、无遥测。

**状态（2026-11-30）**：文档基线 **v1.0**。上架阻断项已落地——正式签名（自有证书）、包名
`com.qinglan.weather`、应用更名「晴岚天气」+ 自有图标、首启隐私同意与独立隐私政策页、
关闭系统云备份、依赖合规清单、API Key 改为和风官方「Android 应用限制」（绑定包名 + 签名
SHA-1，Key 即使被提取也无法在别人的 APK 里使用）。P1 的 7 个功能缺陷
（停刷/死开关/定位城市名/列表温度/数据丢失加固/预报天数固定 7 天）已修并有验收测试；新增搜索页「附近城市 / 最近搜索」、天气卡片分享、诊断包导出、AQI 24 小时趋势、每日天气通知、桌面小组件（4×2 / 2×2）与跟随系统的深色主题。构建号以 `pubspec.yaml` 的 `version:` 为唯一真相（不在此重复）。

> 文档索引：[`docs/README.md`](docs/README.md)（01–07 各是什么、该读哪份）

> 文档索引：[`docs/README.md`](docs/README.md)（01–07 各是什么、该读哪份）

> 历次能力（桌面小组件后台刷新、通知渠道重建、快捷方式、首启权限引导、请求预算跨重启持久化、
> 三层错误捕获、场景动效、写实背景、可靠性补强等）均**含在当前 v1.0 基线的现状描述**中，
> 详见各分册；历史版本故事不再单独罗列。
> 架构与工程总览 [`docs/01-架构与工程总览.md`](docs/01-架构与工程总览.md) · 前端 [`docs/02-前端.md`](docs/02-前端.md) · 算法 [`docs/03-算法.md`](docs/03-算法.md) · 后端（转发层）[`docs/04-后端.md`](docs/04-后端.md)
> 接口与数据契约 [`docs/05-接口与数据契约.md`](docs/05-接口与数据契约.md) · 测试与质量 [`docs/06-测试与质量.md`](docs/06-测试与质量.md) · 发布与合规 [`docs/07-发布与合规.md`](docs/07-发布与合规.md)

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

质量门禁（详见 [`docs/06-测试与质量.md`](docs/06-测试与质量.md)）：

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
（凭据隐藏备选方案——API 转发层 `tool/proxy/`——代码保留、可启用，见 [`docs/04-后端.md`](docs/04-后端.md)。）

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
| 隐私 | 权限只有 7 个：`INTERNET` / `ACCESS_NETWORK_STATE`（读连通性，C-11）/ `ACCESS_COARSE_LOCATION`（大致）/ `ACCESS_FINE_LOCATION`（精确，可选）/ `POST_NOTIFICATIONS`（开通知才申请）/ `RECEIVE_BOOT_COMPLETED`（开机重排通知）/ `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`（引导用户关电池优化）。均为普通权限，安装即授予；没有后台位置、没有精确闹钟、无 `VIBRATE`/`WAKE_LOCK`/`FOREGROUND_SERVICE`。坐标只保存在本机（缓存快照 + `location:lastKnown` 48h，过期即删），**不上传、不参与系统云备份**；加速度计只用于背景视差、不落盘；无远程上报。文案与实现一致（权限以 [`docs/07-发布与合规.md`](docs/07-发布与合规.md) 与 release 合并清单为准） |
| 地理数据红线 | 不做本地城市库/索引（docs/05-接口与数据契约.md）；搜索只按用户查询实时请求，L-07 缓存 ≤50 条 |

> ⚠️ 和风免费额度 5 万次/月，但**一轮刷新约 7 次 HTTP**（预报拆 3 个端点 + 预警 + AQI + AQI 趋势 + 分钟级）→ 1,000 DAU 的月成本需按实际轮次估算，刷新间隔调档见 [`docs/05-接口与数据契约.md`](docs/05-接口与数据契约.md)。
> `RequestBudget` 的日上限按「刷新间隔 × 分区数 + 手动余量」推导（15 分钟档 = 520 分区请求/天），**不会再出现 15 分钟档半天就静默停刷**（P1-1，有 24h 模拟测试）。

## 质量门禁现状

> **数字只在一处维护**：测试门禁数据在 [`docs/06-测试与质量.md`](docs/06-测试与质量.md)。这里只留结论，避免多处抄写漂移

- `dart analyze` 零告警；`tool/layer_check.dart` 分层检查通过（层数 core→domain→data→state→ui）
- `scripts/check_docs.sh` 全绿（规则 R1–R15：引用一致性、双向覆盖、规则对账、数字口径）；`--self-test` 验证门禁自身仍有效
- `flutter test` 全绿；用例数、覆盖率、包体、冷启动与帧时数字见 `docs/06-测试与质量.md`
- 真机（OnePlus PLR110 / Android 16）已验证：端到端 4/4、分享面板、定位锁定（福建省·湖里）、
  桌面小组件真实数据、深色模式与隐私文案一致

验收细节与真机记录见 [`docs/06-测试与质量.md`](docs/06-测试与质量.md)；发布与合规见 [`docs/07-发布与合规.md`](docs/07-发布与合规.md)。
