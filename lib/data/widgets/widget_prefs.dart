import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_android/shared_preferences_android.dart';

import '../../domain/widgets/home_widget_data.dart';

/// 后台 isolate 直写小组件 prefs 的出口。
///
/// ## 为什么不能走 MethodChannel
///
/// 前台写小组件走的是 `com.qinglan.weather/home_widget` 通道 → 原生
/// `WeatherWidgetStore.save` → `AppWidgetManager` 重画。这条链路需要
/// `MainActivity` 注册的处理函数，而后台任务跑在 WorkManager 拉起的
/// **独立引擎**里，没有 `MainActivity`，`invokeMethod` 必然抛
/// `MissingPluginException`。
///
/// 所以后台改成**直接写同一个 SharedPreferences 文件**
/// （`weather_widget`），原生侧下次读到的就是新数据。
///
/// ## 为什么用 `SharedPreferencesAsync` + `SharedPreferences` 后端
///
/// 1. **必须命中同一个文件**：`AndroidSharedPreferencesStoreOptions(fileName:)`
///    对应的就是原生 `context.getSharedPreferences("weather_widget", MODE_PRIVATE)`，
///    与 `WeatherWidgetStore.kt` 里那个常量一致。默认后端（DataStore）会把数据
///    写进另一个位置，原生侧读不到。
/// 2. **不能用 legacy `SharedPreferences` API**：那套会把整份文件读进内存、
///    改一个键再整体写回。主 isolate 同时在写 `settings`/`cities` 时，
///    两边互相覆盖是必然的数据丢失。`SharedPreferencesAsync` 是逐键写入。
///
/// ## 一个如实的限制
///
/// 写完 prefs **不会立刻重画**：`AppWidgetProvider.onUpdate` 只能由系统按
/// `updatePeriodMillis`（30 分钟）广播，App 无法主动触发。要让小组件「秒级」
/// 变化，必须把 MethodChannel 搬进独立的本地 Flutter 插件包，让它在后台引擎里
/// 也注册。那是 6 个 Kotlin 文件 + 10 个资源的迁移，对一个已真机验证过的功能
/// 风险偏高，本轮不做（见 `docs/02-前端.md`）。
class WidgetPrefs {
  WidgetPrefs({SharedPreferencesAsync? prefs})
    : _prefs =
          prefs ??
          SharedPreferencesAsync(
            options: const SharedPreferencesAsyncAndroidOptions(
              backend: SharedPreferencesAndroidBackendLibrary.SharedPreferences,
              originalSharedPreferencesOptions:
                  AndroidSharedPreferencesStoreOptions(
                    fileName: kWidgetPrefsFile,
                  ),
            ),
          );

  final SharedPreferencesAsync _prefs;

  /// 把展示数据写进小组件 prefs。
  ///
  /// 键名与原生 `WeatherWidgetStore` 的 `KEY_*` 逐字一致；写全 8 个键，
  /// 免得只写了一半导致卡片上「温度更新了、天气还是昨天」的错位。
  ///
  /// 返回 false 表示写入失败（调用方应保留旧数据、下轮重试）。
  Future<bool> write(HomeWidgetData data, int fetchedAt) async {
    try {
      await _prefs.setString(kWidgetKeyCity, data.cityName);
      await _prefs.setString(kWidgetKeyTemp, data.tempLabel);
      await _prefs.setString(kWidgetKeyCondition, data.conditionLabel);
      await _prefs.setString(kWidgetKeyHighLow, data.highLowLabel);
      await _prefs.setString(kWidgetKeyUpdated, data.updatedLabel);
      await _prefs.setString(kWidgetKeyIcon, data.iconKey);
      await _prefs.setBool(kWidgetKeyIsDay, data.isDay);
      // 原生侧 `read()` 用 getLong 读这个键，`SharedPreferencesAsync.setInt`
      // 在 SharedPreferences 后端上落的正是 `putLong`（已核对插件源码），
      // 因此 epoch 毫秒不会因为类型不匹配而被读成 0。
      await _prefs.setInt(kWidgetKeyUpdatedAtMillis, fetchedAt * 1000);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 读回「上次写入时刻」（epoch 毫秒）。读不到返回 null。
  ///
  /// 只给诊断包与设置页的「上次更新」用；小组件本身由原生侧读，不经过这里。
  Future<int?> readUpdatedAtMillis() async {
    try {
      return await _prefs.getInt(kWidgetKeyUpdatedAtMillis);
    } catch (_) {
      return null;
    }
  }
}

/// 小组件专用 prefs 文件名。必须与 `WeatherWidgetStore.PREFS` 逐字一致。
const String kWidgetPrefsFile = 'weather_widget';

/// 键名：必须与 `WeatherWidgetStore.kt` 的 `KEY_*` 常量逐字一致。
const String kWidgetKeyCity = 'city';
const String kWidgetKeyTemp = 'temp';
const String kWidgetKeyCondition = 'condition';
const String kWidgetKeyHighLow = 'highLow';
const String kWidgetKeyUpdated = 'updated';
const String kWidgetKeyIcon = 'icon';
const String kWidgetKeyIsDay = 'isDay';
const String kWidgetKeyUpdatedAtMillis = 'updatedAtMillis';
