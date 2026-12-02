package com.qinglan.weather

import android.annotation.SuppressLint
import android.app.ActivityManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import android.util.Log
import io.flutter.plugin.common.MethodChannel

/**
 * 后台运行限制的检测与引导（1.5.0）。
 *
 * 为什么需要：Android 从 6.0 起有 Doze，国产 ROM（MIUI / ColorOS / OriginOS …）
 * 还有额外的「自启动」「后台管理」拦截。用户从最近任务划掉 App、或系统进入省电，
 * 已排的通知闹钟和 WorkManager 任务都会被压住——表现就是「杀后台后收不到提醒」。
 *
 * Android 官方与 WorkManager 社区（flutter_workmanager docs/troubleshooting）
 * 的一致口径是：**没有任何插件能绕过厂商的电池管理**，唯一正解是
 * 把状态如实告诉用户 + 引导他到正确的系统页面。所以这里只做两件事：
 * 1. 读出「是否被电池优化限制」「是否被后台限制」，让 UI 能提前提示；
 * 2. 帮他打开对应的系统设置页（不同厂商的入口不一样）。
 *
 * **确实申请了** `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`（1.5.0 起，见 AndroidManifest）。
 * 不声明它的话，`ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` 会被系统静默降级成
 * 「电池优化列表页」——用户面对一屏应用列表不知道点哪个，实测几乎不会成功；
 * 声明后弹出的是**系统原生授权框**（只问本应用），点一下就好。
 * 代价是商店要解释用途；本应用的说法见 docs/07-发布与合规.md 的权限一节。
 * 自启动页依旧没有公开 API，只能 best-effort 试组件名，失败回落应用详情页。
 *
 * 通道名必须与 Dart 侧 `kBackgroundLimitChannel` 一致：
 * `com.qinglan.weather/background_limit`。
 */
object BackgroundLimitBridge {

    fun register(channel: MethodChannel, activity: MainActivity) {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "status" -> result.success(readStatus(activity.applicationContext))
                "openBatteryOptimization" -> result.success(
                    openBatteryOptimization(activity)
                )
                "openAutoStart" -> result.success(
                    openAutoStart(activity.applicationContext)
                )
                "openAppDetails" -> result.success(
                    openAppDetails(activity.applicationContext)
                )
                else -> result.notImplemented()
            }
        }
    }

    /** 当前是否被系统限制后台（Android 7+ 才有 isBackgroundRestricted）。 */
    @SuppressLint("BatteryLife")
    private fun readStatus(context: Context): Map<String, Any> {
        val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
        val am = context.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
        val ignoring = pm?.isIgnoringBatteryOptimizations(context.packageName) ?: true
        val restricted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            am?.isBackgroundRestricted ?: false
        } else {
            false
        }
        return mapOf(
            // 未被电池优化限制 = 正常后台权限
            "ignoringBatteryOptimizations" to ignoring,
            // 系统「后台限制」开关（Android 7+）
            "backgroundRestricted" to restricted,
            "manufacturer" to Build.MANUFACTURER,
            "sdkInt" to Build.VERSION.SDK_INT,
        )
    }

    /**
     * 申请「忽略电池优化」。
     *
     * 优先走 `ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`：这是**系统原生授权框**，
     * 用户点一下「允许」就立刻生效，不用自己在列表里找应用——正是「点一下就开」。
     *
     * 三级回落（实测 ColorOS 必须走完整条链）：
     * 1. 原生授权框（需要 manifest 声明该权限，否则系统会降级成列表页）；
     * 2. 若系统不弹框，检查是否**已经**在白名单里 → 直接算成功；
     * 3. 都失败 → `ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS` 列表页；
     * 4. 再失败 → 应用详情页。
     */
    private fun openBatteryOptimization(activity: MainActivity): Map<String, Any> {
        val pm = activity.getSystemService(Context.POWER_SERVICE) as? PowerManager
        // 已经在白名单：不必再打扰用户。
        if (pm?.isIgnoringBatteryOptimizations(activity.packageName) == true) {
            return mapOf("opened" to true, "fallback" to false, "alreadyAllowed" to true)
        }
        val request = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
            data = Uri.parse("package:${activity.packageName}")
        }
        if (safeStart(activity, request)) {
            return mapOf("opened" to true, "fallback" to false, "alreadyAllowed" to false)
        }
        val listPage = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
        if (safeStart(activity, listPage)) {
            return mapOf("opened" to true, "fallback" to true, "alreadyAllowed" to false)
        }
        val fellBack = openAppDetails(activity.applicationContext)
        return mapOf("opened" to false, "fallback" to fellBack, "alreadyAllowed" to false)
    }

    /**
     * 打开厂商的「自启动 / 后台管理」页。
     *
     * 这些页面没有公开 API，只能按厂商组件名逐个试。**2026-11-26 真机实测**
     * （OnePlus PLR110 / ColorOS / Android 16）：即使组件名完全正确，
     * `com.oplus.battery/com.oplus.startupapp.view.StartupAppListActivity`
     * 也会抛 `SecurityException: requires oplus.permission.OPLUS_COMPONENT_SAFE`
     * ——厂商把这个页面保护起来了，第三方应用**无法直接打开**。这是系统行为，
     * 不是我们的 bug。
     *
     * 因此返回值区分两种结局，让 UI 能给准确提示：
     * - `opened` = true：真的打开了自启动页；
     * - `opened` = false 且 `fallback` = true：回落到应用详情页（用户可从中进「电池」）。
     */
    private fun openAutoStart(context: Context): Map<String, Any> {
        for (intent in autoStartCandidates(context.packageName)) {
            if (safeStart(context, intent)) {
                return mapOf("opened" to true, "fallback" to false)
            }
        }
        val fellBack = openAppDetails(context)
        return mapOf("opened" to false, "fallback" to fellBack)
    }

    private fun autoStartCandidates(pkg: String): List<Intent> {
        val component = { cls: String ->
            Intent().setComponent(ComponentName(pkg, cls))
        }
        return listOf(
            // 小米 / Redmi（MIUI / HyperOS）
            component("com.miui.securitycenter/com.miui.permcenter.autostart.AutoStartManagementActivity"),
            // OPPO / OnePlus / Realme 新版（ColorOS 12+ / OxygenOS 12+ / realme UI 3+）
            //
            // 2026-11-26 真机（OnePlus PLR110 / ColorOS，Android 16）实测：
            // 旧版的 `com.coloros.safecenter/...StartupAppListActivity` 已经不存在，
            // 自启动页搬到了 `com.oplus.battery`。这是必须排在最前面的候选，
            // 否则会一直回落到「应用详情页」——用户看到的就是「点了没到对的地方」。
            component("com.oplus.battery/com.oplus.startupapp.view.StartupAppListActivity"),
            component("com.oplus.battery/com.oplus.startupapp.view.OptimizationAutoStartActivity"),
            // OPPO / OnePlus / Realme 旧版（ColorOS 11 及以前）
            component("com.coloros.safecenter/com.coloros.safecenter.permission.startup.StartupAppListActivity"),
            component("com.coloros.safecenter/com.coloros.safecenter.startupapp.StartupAppListActivity"),
            component("com.oppo.safe/com.oppo.safe.permission.startup.StartupAppListActivity"),
            component("com.oneplus.security/com.oneplus.security.chainlaunch.view.ChainLaunchAppListActivity"),
            // vivo / iQOO（OriginOS / Funtouch）
            component("com.vivo.permissionmanager/com.vivo.permissionmanager.activity.BgStartUpManagerActivity"),
            component("com.iqoo.secure/com.iqoo.secure.ui.phoneoptimize.BgStartUpManager"),
            // 华为 / 荣耀（EMUI / HarmonyOS / MagicOS）
            component("com.huawei.systemmanager/com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity"),
            component("com.hihonor.systemmanager/com.hihonor.systemmanager.startupmgr.ui.StartupNormalAppListActivity"),
            // 三星
            component("com.samsung.android.lool/com.samsung.android.sm.ui.battery.BatteryActivity"),
        )
    }

    /** 应用详情页：所有 Android 都有，作为最后的兜底。 */
    private fun openAppDetails(context: Context): Boolean {
        val intent = Intent(
            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
            Uri.fromParts("package", context.packageName, null),
        )
        return safeStart(context, intent)
    }

    /**
     * 尝试启动一个设置页。找不到组件 / 无权限 / 被 ROM 裁掉时返回 false，
     * 由调用方继续试下一个——**这里绝不能让异常冒到 Dart 侧**。
     */
    private fun safeStart(context: Context, intent: Intent): Boolean {
        return try {
            if (context !is android.app.Activity) {
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(intent)
            true
        } catch (e: Exception) {
            // 厂商把页面锁了（实测 ColorOS 抛 OPLUS_COMPONENT_SAFE）是**正常结局**，
            // 但必须留痕：否则「点了没反应」在 logcat 里查不到任何线索。
            Log.w("QinglanWeather", "打不开系统页 ${intent.action}", e)
            false
        }
    }
}
