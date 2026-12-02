package com.qinglan.weather

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Intent
import android.os.Build
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * P2-3：桌面小组件的 MethodChannel 入口。
 *
 * 通道名必须与 Dart 侧 `kHomeWidgetChannel` 一致：
 * `com.qinglan.weather/home_widget`。
 */
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // P0-7 替代方案：把包名 + 签名 SHA-1 交给 Dart，用于和风「Android 应用限制」。
        AppIdentityBridge.register(
            MethodChannel(
                flutterEngine.dartExecutor.binaryMessenger,
                "com.qinglan.weather/app_identity",
            ),
            this,
        )

        // 1.5.0：后台运行限制的检测与引导（电池优化 / 自启动 / 应用详情）。
        BackgroundLimitBridge.register(
            MethodChannel(
                flutterEngine.dartExecutor.binaryMessenger,
                BACKGROUND_LIMIT_CHANNEL,
            ),
            this,
        )

        // 1.5.0：省电模式 + 网络连通性（C-11 的两条策略终于有数据源了）。
        DeviceStateBridge.register(
            MethodChannel(
                flutterEngine.dartExecutor.binaryMessenger,
                DEVICE_STATE_CHANNEL,
            ),
            this,
        )

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            HOME_WIDGET_CHANNEL,
        ).setMethodCallHandler { call, result ->
            // 每个分支都必须有且只有一次回包：一旦抛异常走出去，Dart 侧的
            // `await invokeMethod` 会永远挂着（UI 上表现为按钮点了没反应）。
            when (call.method) {
                "update" -> {
                    val args = call.arguments as? Map<*, *>
                    if (args == null) {
                        result.error("bad_args", "missing widget data", null)
                        return@setMethodCallHandler
                    }
                    try {
                        WeatherWidgetStore.save(this, args)
                        BaseWeatherWidgetProvider.updateAll(this)
                        result.success(true)
                    } catch (e: Throwable) {
                        // 位图解码 OOM / RemoteViews 更新失败都会落到这里。
                        Log.w("QinglanWeather", "更新桌面小组件失败", e)
                        result.error("widget_update_failed", e.message, null)
                    }
                }

                "requestPin" -> {
                    try {
                        val wide = (call.arguments as? Map<*, *>)?.get("wide") as? Boolean ?: true
                        val provider = if (wide) {
                            ComponentName(this, WeatherWidgetWideProvider::class.java)
                        } else {
                            ComponentName(this, WeatherWidgetSmallProvider::class.java)
                        }
                        val manager = AppWidgetManager.getInstance(this)
                        if (manager.isRequestPinAppWidgetSupported) {
                            result.success(manager.requestPinAppWidget(provider, null, null))
                        } else {
                            result.success(false)
                        }
                    } catch (e: Exception) {
                        // 桌面不支持/组件被禁用时会抛 SecurityException。
                        Log.w("QinglanWeather", "请求固定小组件失败", e)
                        result.error("widget_pin_failed", e.message, null)
                    }
                }

                "isPinSupported" -> {
                    val manager = AppWidgetManager.getInstance(this)
                    result.success(manager.isRequestPinAppWidgetSupported)
                }

                // 1.8.0：桌面上到底有没有我们的小组件。
                //
                // 用途只有一个：决定后台周期任务该不该继续留着。用户关掉
                // 「天气提醒」时，1.7.0 会连周期任务一起取消——可那个任务现在
                // 还要给小组件取数，取消等于让桌面上的卡片停更。
                "hasWidgets" -> {
                    try {
                        val manager = AppWidgetManager.getInstance(this)
                        val wide = manager.getAppWidgetIds(
                            ComponentName(this, WeatherWidgetWideProvider::class.java),
                        )
                        val small = manager.getAppWidgetIds(
                            ComponentName(this, WeatherWidgetSmallProvider::class.java),
                        )
                        result.success((wide?.size ?: 0) + (small?.size ?: 0) > 0)
                    } catch (e: Exception) {
                        // 某些 ROM 在服务未就绪时抛异常：当作「没有」，
                        // 最坏结果是关掉提醒后小组件退回只在前台更新。
                        Log.w("QinglanWeather", "查询小组件实例失败", e)
                        result.success(false)
                    }
                }

                else -> result.notImplemented()
            }
        }

        // 1.8.0：App 快捷方式（长按桌面图标）。
        //
        // 快捷方式的 intent 落点就是这个 Activity，`Intent.getShortcutId()` 在
        // API 25+ 才有值。这里只负责「取 id → 下发字符串」，页面语义全在 Dart
        // （`lib/domain/navigation/app_shortcut.dart`），Kotlin 不认识任何页面。
        shortcutChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            APP_SHORTCUT_CHANNEL,
        )
        // 冷启动时 intent 已经在手上，引擎一配好就补发一次，否则第一次点击
        // 会「打开了 App 但没跳到对应页面」。
        dispatchShortcut(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        // singleTop：App 已在前台时再点快捷方式走这里，而不是重建 Activity。
        setIntent(intent)
        dispatchShortcut(intent)
    }

    /**
     * 把快捷方式 id 交给 Dart。
     *
     * 容错优先：通道没准备好、id 认不出、运行环境不是快捷方式启动——
     * 三种情况都只是「不跳页」，绝不能抛异常让 App 起不来。
     */
    private fun dispatchShortcut(intent: Intent?) {
        val channel = shortcutChannel ?: return
        // getShortcutId() 是 API 25 起的公开方法，直接读 EXTRA_SHORTCUT_ID；
        // 低于 25 没有快捷方式（AGP 的 minSdk 26 也覆盖不到），直接不给。
        val id: String? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N_MR1) {
            intent?.shortcutId
        } else {
            null
        }
        if (id.isNullOrEmpty()) return
        try {
            channel.invokeMethod("shortcutLaunched", id)
        } catch (e: Exception) {
            Log.w("QinglanWeather", "下发快捷方式失败", e)
        }
    }

    /** Flutter 侧配好通道前的最后一次 intent（冷启动路径）。 */
    private var shortcutChannel: MethodChannel? = null

    companion object {
        private const val HOME_WIDGET_CHANNEL = "com.qinglan.weather/home_widget"
        private const val BACKGROUND_LIMIT_CHANNEL =
            "com.qinglan.weather/background_limit"
        private const val DEVICE_STATE_CHANNEL = "com.qinglan.weather/device_state"
        private const val APP_SHORTCUT_CHANNEL = "com.qinglan.weather/app_shortcut"
    }
}
