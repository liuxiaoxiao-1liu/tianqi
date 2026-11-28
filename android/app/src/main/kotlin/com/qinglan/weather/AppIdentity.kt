package com.qinglan.weather

import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log
import io.flutter.plugin.common.MethodChannel
import java.security.MessageDigest

/**
 * 读取本机安装包的身份：包名 + 签名证书 SHA-1（P0-7 替代方案）。
 *
 * 和风的「Android 应用限制」要求第三方 API 调用在请求头带
 * `X-Android-Package-Name` 与 `X-Android-Cert`，两个值都匹配控制台
 * 白名单才放行。这里把真值交给 Dart 侧，避免在 Dart 里硬编码——
 * 硬编码会让 debug 包（applicationIdSuffix=.dev）和 release 包冲突。
 *
 * 通道名必须与 Dart 侧 `kAppIdentityChannel` 一致：
 * `com.qinglan.weather/app_identity`。
 */
object AppIdentityBridge {
    fun register(channel: MethodChannel, context: Context) {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "get" -> result.success(readIdentity(context.applicationContext))
                else -> result.notImplemented()
            }
        }
    }

    private fun readIdentity(context: Context): Map<String, String> {
        val packageName = context.packageName
        return mapOf(
            "packageName" to packageName,
            "certSha1" to signingCertSha1(context, packageName),
        )
    }

    /**
     * 取签名证书的 SHA-1，格式与和风控制台一致：大写十六进制、冒号分隔。
     *
     * 用 [PackageManager.GET_SIGNING_CERTIFICATES]（API 28+），
     * 低版本回落到已废弃的 GET_SIGNATURES。
     */
    @Suppress("DEPRECATION")
    private fun signingCertSha1(context: Context, packageName: String): String {
        return try {
            val pm = context.packageManager
            val signatures =
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    pm.getPackageInfo(
                        packageName,
                        PackageManager.GET_SIGNING_CERTIFICATES,
                    ).signingInfo?.apkContentsSigners
                } else {
                    pm.getPackageInfo(packageName, PackageManager.GET_SIGNATURES)
                        .signatures
                } ?: return ""
            val first = signatures.firstOrNull() ?: return ""
            val digest = MessageDigest.getInstance("SHA-1")
            digest.update(first.toByteArray())
            digest.digest().joinToString(":") { "%02X".format(it.toInt() and 0xFF) }
        } catch (e: Exception) {
            // 取不到就当没配置「Android 应用限制」，直连仍然工作——但要留痕，
            // 否则和风返回 403 时无从判断是没配置还是算 SHA-1 失败。
            Log.w("QinglanWeather", "读取签名指纹失败", e)
            ""
        }
    }
}
