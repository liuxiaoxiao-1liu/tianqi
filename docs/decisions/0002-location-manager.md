---
status: "accepted"
date: "2026-11-21"
---

# 定位强制走 AOSP LocationManager，不用 fused provider

## 背景与问题

真机（OnePlus PLR110 / ColorOS）上定位**永远失败**：`getCurrentPosition` 超时，
`getLastKnownPosition` 返回 null，降级链只能落到默认城市。用户看到的是
「定位不可用」，但系统设置里定位是开着的。

排查发现 ColorOS 把 `Location Controller Extra Package: com.google.android.gms`
标记为 `[disabled]`：

```
dumpsys location | grep -i "extra package"
  Location Controller Extra Package: com.google.android.gms [disabled]
```

geolocator 检测到 GMS 存在时默认走 `FusedLocationProviderClient`，而该 provider
在 ColorOS 上被禁用，第三方应用的请求拿不到任何回调。系统 `network` 定位本身正常
（它属于 AOSP `LocationManager`）。

## 决策驱动

- **必须在国产 ROM 上能用**：ColorOS / MIUI / EMUI 都有类似定制
- **不能依赖 GMS**：这些 ROM 上 GMS 常被裁剪或禁用
- 用 geolocator 的现成开关，不自己写平台代码

## 备选方案

- **A. 继续用 fused，加大超时并提示用户**
- **B. 用 `AndroidSettings(forceLocationManager: true)` 强制走 AOSP `LocationManager`，
  fused 仅作 3s 兜底**
- **C. 自己写 Kotlin 平台通道直连 `LocationManager`**

## 决策

选择 **B**。

```dart
const AndroidSettings(
  accuracy: LocationAccuracy.medium,
  forceLocationManager: true,
  timeLimit: Duration(seconds: 10),
)
```

`LocationManager` 在 ColorOS 上工作正常，且是 AOSP 标准 API，不依赖 GMS。
fused 保留 3s 兜底是为了在 GMS 正常的设备上仍能快速拿到结果——两者并行，
谁先回来用谁，但**先问 LocationManager**。

不选 C 的理由：geolocator 已经暴露了这个开关，自己写平台通道等于把维护成本
从「配置一个参数」变成「维护一份 Kotlin 代码 + 处理各版本 API 差异」。

## 后果

- 好：真机定位到「福建省·思明」并成功反查城市名
- 好：不依赖 GMS，在这些 ROM 上都能用
- 坏：`LocationManager` 的功耗通常高于 fused（没有传感器融合），
  但本项目只在启动、切城、手动重定位时取一次，不持续定位，影响可接受
- 中性：`timeLimit` 10s，超时走「最近已知位置」或默认城市

## 如何确认

- `test/data/location_service_test.dart` 断言 `AndroidSettings.forceLocationManager == true`
- 真机验收记录：`docs/06 §6.3`（定位到「福建省·湖里」/「思明」）
- 回归方式：在国产 ROM 上全新安装 → 授予定位 → 首屏应显示实际城市而非「当前位置」

## 更多信息

- 完整排查与对照测试：[`journal/v1.6.0.md`](../journal/v1.6.0.md)
- 相关限制（不按精度丢弃坐标）：[ADR 见 `docs/06 §5`](../06-实现与验收.md)
