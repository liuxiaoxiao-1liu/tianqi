package com.qinglan.weather

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.os.PowerManager
import android.util.Log
import io.flutter.plugin.common.MethodChannel

/**
 * 设备状态：省电模式 + 网络连通性（1.5.0）。
 *
 * 为什么需要：C-11 的刷新调度里「低电量时把间隔 ×2」和「网络恢复后立刻重试」
 * 两条策略一直只存在于纯函数里（`effectiveIntervalMinutes` /
 * `onNetworkRecovered`），生产代码里**从来没有调用者**——因为 1.2.1 瘦身
 * 删掉了 `connectivity_plus`，而项目又不想为了两条策略再加一个运行时依赖。
 *
 * 这里用 Android 原生 API 直接读，零新增依赖：
 * - `PowerManager.isPowerSaveMode` → 低电量档；
 * - `ConnectivityManager.getNetworkCapabilities` → 是否真的能上网
 *   （比「有没有网络」准：连着一个没外网的 Wi-Fi 也算离线）。
 *
 * 采用**按需查询**而不是推送：调用点是「回前台」与「定时器每轮」，
 * 频率很低，注册常驻 BroadcastReceiver 反而更费电、也更容易被 ROM 杀掉。
 *
 * 通道名必须与 Dart 侧 `kDeviceStateChannel` 一致：
 * `com.qinglan.weather/device_state`。
 */
object DeviceStateBridge {

    fun register(channel: MethodChannel, context: Context) {
        val appContext = context.applicationContext
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "get" -> result.success(read(context, appContext))
                else -> result.notImplemented()
            }
        }
    }

    private fun read(context: Context, appContext: Context): Map<String, Any> {
        val power = appContext.getSystemService(Context.POWER_SERVICE) as? PowerManager
        val connectivity =
            appContext.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
        return mapOf(
            "powerSave" to (power?.isPowerSaveMode ?: false),
            "networkConnected" to isOnline(connectivity),
            "sdkInt" to Build.VERSION.SDK_INT,
        )
    }

    /**
     * 是否「真正能上网」。
     *
     * 用 `NET_CAPABILITY_VALIDATED`（系统已实测可访问外网）而不是
     * `NET_CAPABILITY_INTERNET`：后者只表示「声称有网」，连着酒店 Portal
     * 或公司内网时它照样是 true，会让「网络恢复」判定误触发。
     */
    private fun isOnline(cm: ConnectivityManager?): Boolean {
        if (cm == null) return true // 读不到就当在线，宁可多试一次不要静默停刷
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                val network = cm.activeNetwork ?: return false
                val caps = cm.getNetworkCapabilities(network) ?: return false
                caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
                    caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
            } else {
                @Suppress("DEPRECATION")
                cm.activeNetworkInfo?.isConnected == true
            }
        } catch (e: Exception) {
            // 读失败按「在线」处理，但要留痕：诊断包里看不到就永远查不出来。
            Log.w("QinglanWeather", "读取网络状态失败，按在线处理", e)
            true
        }
    }
}
