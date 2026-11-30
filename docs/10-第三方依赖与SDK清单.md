# 第三方 SDK / 依赖合规清单（P0-10）

> 生成时间：2026-11-16 ｜ 最近更新：2026-11-30（依赖未变，仅校正版本口径）｜ 对应版本：1.7.0
> 用途：商店上架时填报《第三方 SDK 目录》与《权限说明》，也是隐私政策「第三方服务」一节的依据。
>
> **结论：本应用没有任何广告、统计、推送（服务端）、崩溃上报类 SDK。**
> 运行时依赖 11 个，全部为 Flutter/Dart 官方或长期维护的开源包，
> 均不收集个人信息、不含埋点。这对同类天气 App 是结构性优势。

## 一、运行时依赖（11 个）

| # | 包 | 版本 | 用途 | 是否收集个人信息 | 官方地址 |
|---|---|---|---|---|---|
| 1 | `flutter_riverpod` | 3.5.0 | 状态管理（本地内存，无网络） | 否 | https://pub.dev/packages/flutter_riverpod |
| 2 | `http` | 1.6.0 | 访问和风天气 HTTP 接口 | 否（仅发出天气查询） | https://pub.dev/packages/http |
| 3 | `shared_preferences` | 2.5.6 | 本机键值存储（设置/城市/缓存/通知开关） | 否（数据只在本机） | https://pub.dev/packages/shared_preferences |
| 4 | `timezone` | 0.11.2 | 时区数据库（T-01 时间基 + 每日通知的本地时间） | 否 | https://pub.dev/packages/timezone |
| 5 | `intl` | 0.20.3 | 数字/日期格式化 | 否 | https://pub.dev/packages/intl |
| 6 | `geolocator` | 14.0.1 | 定位（大致/精确可选）与权限申请 | **只取坐标**，不自带上报 | https://pub.dev/packages/geolocator |
| 7 | `material_ui` | 1.11.0 | Flutter 3.50 起的官方 Material 库 | 否 | https://pub.dev/packages/material_ui |
| 8 | `sensors_plus` | 7.1.1 | 加速度计（仅背景视差，读数不落盘） | 否 | https://pub.dev/packages/sensors_plus |
| 9 | `share_plus` | 13.3.1 | 调系统分享面板发天气卡片 | 否（分享内容由用户主动选择） | https://pub.dev/packages/share_plus |
| 10 | `flutter_local_notifications` | 22.3.3 | 每日通知 + 天气突变提醒（纯本机排程） | 否（不联网、无推送服务端） | https://pub.dev/packages/flutter_local_notifications |
| 11 | `workmanager` | 0.10.10 | 每小时后台轮询和风官方灾害预警（仅在后台短暂联网查询，不上报任何数据） | 否（只发出天气预警查询，结果只留本机） | https://pub.dev/packages/workmanager |

> 传递依赖说明：`share_plus` 带入 `url_launcher_*`、`cross_file`、`mime` 等平台调起实现；
> `flutter_local_notifications` 带入 `flutter_timezone` 等；`workmanager` 是 federated 包，
> 带入 `workmanager_android`（内含 **AndroidX WorkManager 2.11.2**）与 `workmanager_*` 的
> 其它平台实现（本项目只发 Android 包，其余平台实现不参与打包）。
> AndroidX WorkManager 是 Google 官方库，只做「按系统策略唤醒本进程」，
> 不联网、不含埋点，也不向 Google 上报任何数据。
> 这些传递依赖只负责「交给系统」，不联网、不在本应用自己的网络链路上。

### 传输层 / 系统能力

| 第三方 | 用途 | 发送的数据 | 触发时机 |
|---|---|---|---|
| 和风天气 QWeather | 天气 / AQI / 预警 / 分钟级 / 城市搜索 / AQI 趋势 | 查询坐标或城市名 | 仅用户查看天气时 |
| 系统分享面板（share_plus） | 分享天气卡片图片 | 用户点「分享」后交给系统；图片**不含坐标** | 仅用户主动点击 |
| 系统通知（flutter_local_notifications） | 每日天气提醒 / 天气突变提醒 | 无（内容在本机构造） | 用户开启开关后 |
| 和风天气 QWeather（后台，经 AndroidX WorkManager 唤醒） | 官方灾害预警轮询（`/weatheralert/v1/current`） | 当前城市的查询坐标（约 1 次/小时，仅在联网且提醒开关打开时） | 后台周期任务（Doze 下会被系统延迟） |
| 桌面小组件（原生 RemoteViews） | 在桌面显示当前城市天气 | 无（只读本机 `weather_widget` 展示文案，不含坐标；不联网） | 用户添加小组件后 |

## 二、开发/构建期依赖（不进安装包）

`flutter_test`、`integration_test`、`fake_async`、`flutter_lints`、`flutter` SDK 工具链。
这些不随 APK 分发，不涉及数据收集。

## 三、权限清单（与合并后的 `AndroidManifest.xml` 一致）

| 权限 | 类型 | 用途 | 可拒绝 |
|---|---|---|---|
| `android.permission.INTERNET` | 普通 | 请求天气数据 | 必需 |
| `android.permission.ACCESS_COARSE_LOCATION` | 危险（运行时） | 取当前城市天气（大致位置） | 可拒绝，拒绝后手动选城市 |
| `android.permission.ACCESS_FINE_LOCATION` | 危险（运行时） | 把当前城市精确到区县（系统弹窗选「精确」时才生效） | 可拒绝，选「大致」自动降级 |
| `android.permission.POST_NOTIFICATIONS` | 危险（Android 13+ 运行时） | 「每日天气通知」开关打开时才申请 | 可拒绝，拒绝后开关回滚 |
| `android.permission.RECEIVE_BOOT_COMPLETED` | 普通 | 重启后恢复本地定时通知（插件 receiver） | 无需用户授权 |
| `android.permission.VIBRATE` | 普通 | 通知震动（随插件合入） | 无需用户授权 |
| `android.permission.WAKE_LOCK` | 普通 | 后台每小时轮询官方预警时短暂唤醒 CPU（随 `workmanager` → AndroidX WorkManager 合入）；只在任务执行期持有，任务结束即释放 | 无需用户授权 |
| `android.permission.ACCESS_NETWORK_STATE` | 普通 | 「现在有没有网」——WorkManager 的 `NetworkType.connected` 约束与 C-11 的「网络恢复重试」都靠它判断；**不读取任何网络内容**（1.5.0 起由本应用 manifest **显式声明**，此前只靠 `workmanager` 合入） | 无需用户授权 |
| `android.permission.FOREGROUND_SERVICE` | 普通 | AndroidX WorkManager 的声明（库自带）；普通后台任务不会启动前台服务，**不常驻通知栏** | 无需用户授权 |
| `android.permission.FOREGROUND_SERVICE_SHORT_SERVICE` | 普通 | Android 14+ 对 `shortService` 类型的声明（库自带，仅「加急任务」用得到，本项目未使用加急任务） | 无需用户授权 |

> 上表与 `aapt2 dump permissions build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`
> 的实测输出逐条一致（2026-11-26 复测）。相对 1.2.1，新增的是
> `WAKE_LOCK` / `ACCESS_NETWORK_STATE` / `FOREGROUND_SERVICE` /
> `FOREGROUND_SERVICE_SHORT_SERVICE` 四条，全部为**普通权限**（安装即授予、无需用户点允许），
> 但**都是商店《权限说明》与 Data Safety 需要如实填报的项**。
>
> `FOREGROUND_SERVICE_DATA_SYNC` **不在清单里**：它是 Google Play 的「特殊类型」，
> 填报时要交声明表 + 演示视频。`workmanager_android` 默认不声明，
> 只有显式设置 `workmanager.enableDataSyncForegroundService=true` 才会加进来——
> 本项目没有长时任务，**不要**打开这个开关。

**未申请**：后台位置、读取/写入外部存储、相机、麦克风、通讯录、电话状态、
读取应用列表、精确闹钟（`SCHEDULE_EXACT_ALARM`，我们用非精确排程避开该权限）。
也没有 `FOREGROUND_SERVICE_DATA_SYNC`（Play 特殊类型，见上）。

> 合并后还可能看到一条**应用内部**权限
> `com.qinglan.weather.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`（AndroidX 自动生成，
> 用于限制动态广播接收器，不是对外权限）。

## 四、数据流向图（文字版）

```
用户 → 晴岚天气（设备内）
         ├── 设置 / 城市列表 / 天气缓存 / 通知开关 → SharedPreferences（本机私有目录）
         ├── 桌面小组件展示文案 → SharedPreferences("weather_widget")（本机私有目录，不含坐标）
         ├── 天气查询 ──(坐标或城市名)──> 和风天气 API ──> 显示
         ├── 每日/突变通知 ──> 系统通知栏（内容本机构造，无网络）
         └── 后台预警轮询（约 1 次/小时）
               ▲ WorkManager 唤醒 → 读本机 SharedPreferences（城市/开关/上次见过的预警 id）
               ├──(坐标)──> 和风 weatheralert/v1/current
               └──> 有新增且等级 ≥ 黄色 → 系统通知栏 + 回写 seenIds
```

没有任何反向链路：不上报崩溃、不上报使用行为、不上报设备信息。

## 五、商店填表要点

1. **收集个人信息**：仅「位置信息」一项，且仅在用户授权后，用于「提供天气服务」；
2. **第三方 SDK**：按上表 11 项填写，均标注「不收集个人信息」；传输层填和风天气；分享填「系统分享面板」；通知填「系统通知」；后台任务填「AndroidX WorkManager（Google，仅系统调度，不联网）」；
3. **权限说明**：新增的 `WAKE_LOCK` / `ACCESS_NETWORK_STATE` / `FOREGROUND_SERVICE` / `FOREGROUND_SERVICE_SHORT_SERVICE` 都是普通权限，用途按上表第三条填写（「用于每小时检查气象部门是否发布了新的灾害预警」）；后台定位**没有**申请，务必别在表里勾选「后台位置」；
4. **数据安全**：数据只存本机、卸载即删除、关闭了系统云备份与换机迁移；
5. **账号与注销**：无账号体系，商店要求填「无账号」时直接说明；
6. **未成年人**：不面向儿童提供，不收集可识别信息。

## 六、复核命令

```bash
# 依赖数量与来源（应为 11 个 direct 运行时依赖，另加 flutter SDK）
python3 - <<'PY'
import re
s = open('pubspec.yaml').read()
block = s.split('dependencies:')[1].split('dev_dependencies:')[0]
print(len(re.findall(r'^  ([a-z_0-9]+):', block, re.M)))
PY

# 合并后的真实权限（打包后检查）—— 必须含 WAKE_LOCK / ACCESS_NETWORK_STATE
$ANDROID_HOME/build-tools/*/aapt2 dump permissions build/app/outputs/flutter-apk/app-arm64-v8a-release.apk

# 依赖的真实解析版本（docs 里的版本号以此为准）
flutter pub deps --style=compact | grep -E 'workmanager|androidx'
```

### 后台任务相关的一次性核对（S-6）

```bash
# 1) 周期任务是否真的注册进系统（真机，应用启动过一次之后）
adb shell dumpsys jobscheduler | grep -i -A3 'qinglanAlertsPoll\|SystemJobService'

# 2) 后台任务有没有执行（debug 包的 logcat 才有这行；release 不打印）
adb logcat -s flutter | grep '\[S-6\]'

# 3) 强制跑一次（WorkManager 调试用；需要应用可调试）
adb shell cmd jobscheduler run -f com.qinglan.weather 0
```


## 附：1.5.0 新增的原生平台通道（无第三方依赖）

后台可靠性与设备状态走自建 MethodChannel，**未引入任何新依赖**，运行时依赖数仍为 11：

| 通道 | 文件 | 用途 | 涉及系统 API |
|---|---|---|---|
| `com.qinglan.weather/background_limit` | `BackgroundLimit.kt` | 检测电池优化/后台限制，跳转系统设置 | `PowerManager.isIgnoringBatteryOptimizations`、`ActivityManager.isBackgroundRestricted`、`Settings.ACTION_*` |
| `com.qinglan.weather/device_state` | `DeviceState.kt` | 读省电模式与真实网络连通性 | `PowerManager.isPowerSaveMode`、`ConnectivityManager.getNetworkCapabilities` |

两点合规说明：

1. **申请** `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`（普通权限，无运行时弹窗）。
   用途与必要性：天气突变提醒依赖系统闹钟与 WorkManager，被电池优化压住就会
   「开关亮着却收不到通知」——这正是用户反馈的问题。声明的唯一目的是让
   `ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` 弹出**系统原生授权框**，
   由用户点「允许」；不声明时系统会静默降级成列表页，实测 ColorOS 即如此。
   - 国内商店：一般无额外要求。
   - Google Play：如需上架，须在「敏感权限声明」中按上述理由申报。
   - 拒绝不影响可用性：卡片会一直提示，用户可随时去系统设置手动放行。
2. `ACCESS_NETWORK_STATE` 是读连通性的前置权限，**1.5.0 起在 manifest 显式声明**（原先靠 workmanager 合入，见上表），
   本次没有新增权限。
