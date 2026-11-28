package com.qinglan.weather

import android.appwidget.AppWidgetManager
import android.content.ComponentName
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

                else -> result.notImplemented()
            }
        }
    }

    companion object {
        private const val HOME_WIDGET_CHANNEL = "com.qinglan.weather/home_widget"
        private const val BACKGROUND_LIMIT_CHANNEL =
            "com.qinglan.weather/background_limit"
        private const val DEVICE_STATE_CHANNEL = "com.qinglan.weather/device_state"
    }
}
