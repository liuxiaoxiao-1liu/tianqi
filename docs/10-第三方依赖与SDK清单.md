# 第三方 SDK / 依赖合规清单（P0-10）

> 生成时间：2026-11-16 ｜ 对应版本：1.2.0
> 用途：商店上架时填报《第三方 SDK 目录》与《权限说明》，也是隐私政策「第三方服务」一节的依据。
>
> **结论：本应用没有任何广告、统计、推送（服务端）、崩溃上报类 SDK。**
> 运行时依赖 12 个（含图标字体包），全部为 Flutter/Dart 官方或长期维护的开源包，
> 均不收集个人信息、不含埋点。这对同类天气 App 是结构性优势。

## 一、运行时依赖（12 个）

| # | 包 | 版本 | 用途 | 是否收集个人信息 | 官方地址 |
|---|---|---|---|---|---|
| 1 | `flutter_riverpod` | 3.5.0 | 状态管理（本地内存，无网络） | 否 | https://pub.dev/packages/flutter_riverpod |
| 2 | `http` | 1.6.0 | 访问和风天气 HTTP 接口 | 否（仅发出天气查询） | https://pub.dev/packages/http |
| 3 | `shared_preferences` | 2.5.6 | 本机键值存储（设置/城市/缓存/通知开关） | 否（数据只在本机） | https://pub.dev/packages/shared_preferences |
| 4 | `timezone` | 0.11.2 | 时区数据库（T-01 时间基 + 每日通知的本地时间） | 否 | https://pub.dev/packages/timezone |
| 5 | `intl` | 0.20.3 | 数字/日期格式化 | 否 | https://pub.dev/packages/intl |
| 6 | `geolocator` | 14.0.1 | 粗略定位与权限申请 | **只取坐标**，不自带上报 | https://pub.dev/packages/geolocator |
| 7 | `connectivity_plus` | 7.3.2 | 网络状态（决定是否重试） | 否 | https://pub.dev/packages/connectivity_plus |
| 8 | `material_ui` | 1.11.0 | Flutter 3.50 起的官方 Material 库 | 否 | https://pub.dev/packages/material_ui |
| 9 | `sensors_plus` | 7.1.1 | 加速度计（仅背景视差，读数不落盘） | 否 | https://pub.dev/packages/sensors_plus |
| 10 | `share_plus` | 13.3.1 | 调系统分享面板发天气卡片 | 否（分享内容由用户主动选择） | https://pub.dev/packages/share_plus |
| 11 | `flutter_local_notifications` | 22.3.3 | 每日本地通知（纯本机排程） | 否（不联网、无推送服务端） | https://pub.dev/packages/flutter_local_notifications |
| 12 | `cupertino_icons` | 1.0.9 | iOS 风格图标字体（仅资源，不执行代码） | 否 | https://pub.dev/packages/cupertino_icons |

> 传递依赖说明：`share_plus` 带入 `url_launcher_*`、`cross_file`、`mime` 等平台调起实现；
> `flutter_local_notifications` 带入 `flutter_timezone` 等。它们只负责「交给系统」，不联网、
> 不在本应用自己的网络链路上。

### 传输层 / 系统能力

| 第三方 | 用途 | 发送的数据 | 触发时机 |
|---|---|---|---|
| 和风天气 QWeather | 天气 / AQI / 预警 / 分钟级 / 城市搜索 / 生活指数 / AQI 趋势 | 查询坐标或城市名 | 仅用户查看天气时 |
| 自建转发层（可选，见 docs/11） | 代 App 请求和风，隐藏 API Key | 同和风；转发层会看到请求 IP | 部署并启用代理构建时 |
| 系统分享面板（share_plus） | 分享天气卡片图片 | 用户点「分享」后交给系统；图片**不含坐标** | 仅用户主动点击 |
| 系统通知（flutter_local_notifications） | 每日天气提醒 | 无（内容在本机构造） | 用户开启开关后 |
| 桌面小组件（原生 RemoteViews） | 在桌面显示当前城市天气 | 无（只读本机 `weather_widget` 展示文案，不含坐标；不联网） | 用户添加小组件后 |

## 二、开发/构建期依赖（不进安装包）

`flutter_test`、`integration_test`、`fake_async`、`flutter_lints`、`flutter` SDK 工具链。
这些不随 APK 分发，不涉及数据收集。

## 三、权限清单（与合并后的 `AndroidManifest.xml` 一致）

| 权限 | 类型 | 用途 | 可拒绝 |
|---|---|---|---|
| `android.permission.INTERNET` | 普通 | 请求天气数据 | 必需 |
| `android.permission.ACCESS_NETWORK_STATE` | 普通 | 判断网络是否可用（connectivity_plus） | 无需用户授权 |
| `android.permission.ACCESS_COARSE_LOCATION` | 危险（运行时） | 取当前城市天气所必需的粗略位置 | 可拒绝，拒绝后手动选城市 |
| `android.permission.POST_NOTIFICATIONS` | 危险（Android 13+ 运行时） | 「每日天气通知」开关打开时才申请 | 可拒绝，拒绝后开关回滚 |
| `android.permission.RECEIVE_BOOT_COMPLETED` | 普通 | 重启后恢复本地定时通知（插件 receiver） | 无需用户授权 |
| `android.permission.VIBRATE` | 普通 | 通知震动（随插件合入） | 无需用户授权 |

**未申请**：精确位置、后台位置、读取/写入外部存储、相机、麦克风、通讯录、电话状态、
读取应用列表、精确闹钟（`SCHEDULE_EXACT_ALARM`，我们用非精确排程避开该权限）。

> 合并后还可能看到一条**应用内部**权限
> `com.qinglan.weather.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`（AndroidX 自动生成，
> 用于限制动态广播接收器，不是对外权限）。

## 四、数据流向图（文字版）

```
用户 → 晴岚天气（设备内）
         ├── 设置 / 城市列表 / 天气缓存 / 通知开关 → SharedPreferences（本机私有目录）
         ├── 桌面小组件展示文案 → SharedPreferences("weather_widget")（本机私有目录，不含坐标）
         ├── 天气查询 ──(坐标或城市名)──> 和风天气 API（或自建转发层）──> 显示
         └── 每日通知 ──> 系统通知栏（内容本机构造，无网络）
```

没有任何反向链路：不上报崩溃、不上报使用行为、不上报设备信息。

## 五、商店填表要点

1. **收集个人信息**：仅「位置信息」一项，且仅在用户授权后，用于「提供天气服务」；
2. **第三方 SDK**：按上表 12 项填写，均标注「不收集个人信息」；传输层填和风天气（若启用转发层，另填自建服务与 IP 处理）；分享填「系统分享面板」；通知填「系统通知」；
3. **数据安全**：数据只存本机、卸载即删除、关闭了系统云备份与换机迁移；
4. **账号与注销**：无账号体系，商店要求填「无账号」时直接说明；
5. **未成年人**：不面向儿童提供，不收集可识别信息。

## 六、复核命令

```bash
# 依赖数量与来源（应为 12 个 direct 运行时依赖，另加 flutter SDK）
python3 - <<'PY'
import re
s = open('pubspec.yaml').read()
block = s.split('dependencies:')[1].split('dev_dependencies:')[0]
print(len(re.findall(r'^  ([a-z_0-9]+):', block, re.M)))
PY

# 合并后的真实权限（打包后检查）
$ANDROID_HOME/build-tools/*/aapt2 dump permissions build/app/outputs/flutter-apk/app-release.apk
```
