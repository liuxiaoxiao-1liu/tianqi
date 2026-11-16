# 第三方 SDK / 依赖合规清单（P0-10）

> 生成时间：2026-11-16 ｜ 对应版本：1.2.0
> 用途：商店上架时填报《第三方 SDK 目录》与《权限说明》，也是隐私政策「第三方服务」一节的依据。
>
> **结论：本应用没有任何广告、统计、推送、崩溃上报类 SDK。** 运行时依赖只有 10 个知名基础库，
> 全部为 Flutter/Dart 官方或长期维护的开源包，均不收集个人信息、不含埋点。
> 这对同类天气 App 是结构性优势：商店的 SDK 目录几乎空白可填。

## 一、运行时依赖（10 个）

| # | 包 | 版本 | 用途 | 是否收集个人信息 | 官方地址 |
|---|---|---|---|---|---|
| 1 | `flutter_riverpod` | 3.5.0 | 状态管理（本地内存，无网络） | 否 | https://pub.dev/packages/flutter_riverpod |
| 2 | `http` | 1.6.0 | 访问和风天气 HTTP 接口 | 否（仅发出天气查询） | https://pub.dev/packages/http |
| 3 | `shared_preferences` | 2.5.6 | 本机键值存储（设置/城市/缓存） | 否（数据只在本机） | https://pub.dev/packages/shared_preferences |
| 4 | `timezone` | 0.11.2 | 时区数据库（T-01 时间基） | 否 | https://pub.dev/packages/timezone |
| 5 | `intl` | 0.20.3 | 数字/日期格式化 | 否 | https://pub.dev/packages/intl |
| 6 | `geolocator` | 14.0.1 | 粗略定位与权限申请 | **只取坐标**，不自带上报 | https://pub.dev/packages/geolocator |
| 7 | `connectivity_plus` | 7.3.2 | 网络状态（决定是否重试） | 否 | https://pub.dev/packages/connectivity_plus |
| 8 | `material_ui` | 1.11.0 | Flutter 3.50 起的官方 Material 库 | 否 | https://pub.dev/packages/material_ui |
| 9 | `sensors_plus` | 7.1.1 | 加速度计（仅背景视差，读数不落盘） | 否 | https://pub.dev/packages/sensors_plus |
| 10 | `share_plus` | 13.3.1 | 调系统分享面板发天气卡片 | 否（分享内容由用户主动选择） | https://pub.dev/packages/share_plus |

> `share_plus` 会带入 `url_launcher_*`、`cross_file`、`mime`、`win32` 等**传递依赖**（各平台调起实现）。
> 它们只负责「把图片交给系统分享面板」，不联网、不采集数据；不在本应用自己的网络链路上。

### 传输层第三方

| 第三方 | 用途 | 发送的数据 | 触发时机 |
|---|---|---|---|
| 和风天气 QWeather | 天气 / AQI / 预警 / 分钟级 / 城市搜索 / 生活指数 | 查询坐标或城市名 | 仅用户查看天气时 |
| 系统分享面板（share_plus） | 分享天气卡片图片 | 用户点「分享」后交给系统；图片**不含坐标** | 仅用户主动点击 |

> 和风天气是本应用**唯一的数据源**，也是唯一的对外网络目标。没有 CDN、没有日志上报、
> 没有配置中心、没有 A/B 服务。

## 二、开发/构建期依赖（不进安装包）

`flutter_test`、`flutter_lints`、`flutter` SDK 工具链。这些不随 APK 分发，不涉及数据收集。

## 三、权限清单（与 `AndroidManifest.xml` 一致）

| 权限 | 类型 | 用途 | 可拒绝 |
|---|---|---|---|
| `android.permission.INTERNET` | 普通 | 请求天气数据 | 必需 |
| `android.permission.ACCESS_COARSE_LOCATION` | 危险（运行时） | 取当前城市天气所必需的粗略位置 | 可拒绝，拒绝后手动选城市 |

**未申请**：精确位置、后台位置、读取/写入外部存储、相机、麦克风、通讯录、电话状态、
读取应用列表、通知（当前版本无通知功能）。

## 四、数据流向图（文字版）

```
用户 → 晴岚天气（设备内）
         ├── 设置 / 城市列表 / 天气缓存 → SharedPreferences（本机私有目录）
         └── 天气查询 ──(坐标或城市名)──> 和风天气 API ──(天气 JSON)──> 显示
```

没有任何反向链路：不上报崩溃、不上报使用行为、不上报设备信息。

## 五、商店填表要点

1. **收集个人信息**：仅「位置信息」一项，且仅在用户授权后，用于「提供天气服务」；
2. **第三方 SDK**：按上表 10 项填写，均标注「不收集个人信息」；传输层填和风天气；分享填「系统分享面板」；
3. **数据安全**：数据只存本机、不加密传输之外无额外传输、卸载即删除；
4. **账号与注销**：无账号体系，商店要求填「无账号」时直接说明；
5. **未成年人**：不面向儿童提供，不收集可识别信息。

## 六、复核命令

```bash
# 依赖数量与来源（应为 10 个 direct 运行时依赖）
flutter pub deps --style=compact | head -20

# 合并后的真实权限（打包后检查）
$ANDROID_HOME/build-tools/*/aapt2 dump permissions build/app/outputs/flutter-apk/app-release.apk
```
