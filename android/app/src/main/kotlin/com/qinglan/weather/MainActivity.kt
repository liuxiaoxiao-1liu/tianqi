package com.qinglan.weather

import android.appwidget.AppWidgetManager
import android.content.ComponentName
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

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            HOME_WIDGET_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "update" -> {
                    val args = call.arguments as? Map<*, *>
                    if (args == null) {
                        result.error("bad_args", "missing widget data", null)
                        return@setMethodCallHandler
                    }
                    WeatherWidgetStore.save(this, args)
                    BaseWeatherWidgetProvider.updateAll(this)
                    result.success(true)
                }

                "requestPin" -> {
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
    }
}
