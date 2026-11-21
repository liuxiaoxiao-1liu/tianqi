package com.qinglan.weather

import android.content.Context

/**
 * 桌面小组件的本机数据（P2-3）。
 *
 * 与 Flutter 的 SharedPreferences 分开存一个文件：原生 RemoteViews 直接读，
 * 不依赖 Flutter engine 是否存活。数据只有展示文案，不含坐标。
 * `allowBackup=false` 已保证该文件不进入系统云备份。
 */
data class WeatherWidgetData(
    val city: String,
    val temp: String,
    val condition: String,
    val highLow: String,
    val updated: String,
    val icon: String,
    /** 实况是否白天：只用于选昼夜背景，不是位置信息。 */
    val isDay: Boolean = true,
    /** 写入时刻（epoch millis），0 表示从未写入过 / 旧版本遗留数据。 */
    val updatedAtMillis: Long = 0L,
)

object WeatherWidgetStore {
    private const val PREFS = "weather_widget"
    private const val KEY_CITY = "city"
    private const val KEY_TEMP = "temp"
    private const val KEY_CONDITION = "condition"
    private const val KEY_HIGH_LOW = "highLow"
    private const val KEY_UPDATED = "updated"
    private const val KEY_ICON = "icon"
    private const val KEY_IS_DAY = "isDay"
    private const val KEY_UPDATED_AT_MILLIS = "updatedAtMillis"

    private const val DEFAULT_CITY = "晴岚天气"
    private const val DEFAULT_TEMP = "—"
    private const val DEFAULT_CONDITION = "打开应用查看天气"

    fun save(context: Context, args: Map<*, *>) {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        // 写入时刻只用于小组件判断「数据较旧」，不参与展示、不含任何位置信息。
        val updatedAtMillis = System.currentTimeMillis()
        // Dart 侧用 "1"/"0" 传布尔：保持通道入参只有字符串，便于断言「不含坐标」。
        val isDay = when (val value = args["isDay"]) {
            is Boolean -> value
            is String -> value != "0" && value != "false"
            else -> true
        }
        prefs.edit()
            .putString(KEY_CITY, clean(args["city"], DEFAULT_CITY, 32))
            .putString(KEY_TEMP, clean(args["temp"], DEFAULT_TEMP, 16))
            .putString(KEY_CONDITION, clean(args["condition"], DEFAULT_CONDITION, 24))
            .putString(KEY_HIGH_LOW, clean(args["highLow"], "", 32))
            .putString(KEY_UPDATED, clean(args["updated"], "", 32))
            .putString(KEY_ICON, clean(args["icon"], "unknown", 24))
            .putBoolean(KEY_IS_DAY, isDay)
            .putLong(KEY_UPDATED_AT_MILLIS, updatedAtMillis)
            .apply()
    }

    fun read(context: Context): WeatherWidgetData {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        return WeatherWidgetData(
            city = prefs.getString(KEY_CITY, null) ?: DEFAULT_CITY,
            temp = prefs.getString(KEY_TEMP, null) ?: DEFAULT_TEMP,
            condition = prefs.getString(KEY_CONDITION, null) ?: DEFAULT_CONDITION,
            highLow = prefs.getString(KEY_HIGH_LOW, null) ?: "",
            updated = prefs.getString(KEY_UPDATED, null) ?: "",
            icon = prefs.getString(KEY_ICON, null) ?: "unknown",
            isDay = prefs.getBoolean(KEY_IS_DAY, true),
            updatedAtMillis = prefs.getLong(KEY_UPDATED_AT_MILLIS, 0L),
        )
    }

    /** 去掉换行并截断，避免异常输入把 RemoteViews 撑坏。 */
    private fun clean(value: Any?, fallback: String, maxLength: Int): String {
        val text = value?.toString()?.replace('\n', ' ')?.replace('\r', ' ')?.trim().orEmpty()
        if (text.isEmpty()) return fallback
        return if (text.length <= maxLength) text else text.substring(0, maxLength)
    }
}
