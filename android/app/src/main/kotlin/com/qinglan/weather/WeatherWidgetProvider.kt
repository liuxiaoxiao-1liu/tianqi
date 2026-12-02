package com.qinglan.weather

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.view.View
import android.widget.RemoteViews

/**
 * 桌面小组件（P2-3）：4×2 与 2×2 两种规格共用一套数据与刷新逻辑。
 *
 * 数据由 Flutter 在天气刷新成功后经 MethodChannel 写入
 * [WeatherWidgetStore]；小组件本身不联网、不定位、不启动 Flutter engine。
 * 点击整块打开 App 当前城市。
 */
abstract class BaseWeatherWidgetProvider : AppWidgetProvider() {
    protected abstract val layoutRes: Int

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        appWidgetIds.forEach { id ->
            updateWidget(context, appWidgetManager, id, layoutRes)
        }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: android.os.Bundle,
    ) {
        updateWidget(context, appWidgetManager, appWidgetId, layoutRes)
    }

    companion object {
        /**
         * 超过这个时长就认为展示数据「较旧」。
         *
         * 只做本地时间判断：小组件依旧不联网、不定位，数据仍由 Dart 侧写入
         * （1.8.0 起后台 isolate 也会写，见 `lib/data/widgets/widget_prefs.dart`）。
         * 系统的 updatePeriodMillis（30 分钟）只会调 onUpdate 重绘，
         * 于是最长 30 分钟后「数据较旧」标记就会自己出现。
         *
         * **1.8.0 从 6 小时收紧到 3 小时**：以前只有「App 在前台刷新」这一条
         * 写入路径，6 小时是迁就「用户一天只开两三次」；现在后台周期任务
         * 每小时都会刷（见 docs/02-前端.md），6 小时会让真正坏掉的刷新（离线、
         * 数据源降级）在桌面上静默太久。3 小时 = 1 小时档连漏三轮，
         * 正好是「确实出问题了」而不是「偶尔一次没成功」。
         */
        private const val STALE_AFTER_MILLIS = 3L * 60L * 60L * 1000L

        /** 两种规格都要刷新：同一份数据，布局不同。 */
        fun updateAll(context: Context) {
            updateComponent(
                context,
                WeatherWidgetSmallProvider::class.java,
                R.layout.widget_weather_small,
            )
            updateComponent(
                context,
                WeatherWidgetWideProvider::class.java,
                R.layout.widget_weather_wide,
            )
        }

        private fun updateComponent(
            context: Context,
            provider: Class<out AppWidgetProvider>,
            layoutRes: Int,
        ) {
            val manager = AppWidgetManager.getInstance(context)
            val component = ComponentName(context, provider)
            manager.getAppWidgetIds(component).forEach { id ->
                updateWidget(context, manager, id, layoutRes)
            }
        }

        private fun updateWidget(
            context: Context,
            manager: AppWidgetManager,
            appWidgetId: Int,
            layoutRes: Int,
        ) {
            val data = WeatherWidgetStore.read(context)
            val views = RemoteViews(context.packageName, layoutRes)

            // 「数据较旧」只在本来就有更新时间、且确实超过阈值时追加。
            // updated 为空 → 整行仍然隐藏（此时 condition 是「打开应用查看天气」引导）。
            val updatedText = staleAwareUpdatedText(context, data)

            // 温度拆成「数字 + 单位」两个字号，和 App 主屏的排版一致。
            val (tempNumber, tempUnit) = splitTemp(data.temp)
            views.setTextViewText(R.id.widget_city, data.city)
            views.setTextViewText(R.id.widget_temp, tempNumber)
            views.setTextViewText(R.id.widget_temp_unit, tempUnit)
            views.setTextViewText(R.id.widget_condition, data.condition)
            views.setTextViewText(R.id.widget_highlow, data.highLow)
            views.setTextViewText(R.id.widget_updated, updatedText)
            views.setImageViewResource(
                R.id.widget_icon,
                iconFor(data.icon, data.isDay),
            )
            views.setImageViewBitmap(
                R.id.widget_bg,
                WeatherWidgetArt.background(
                    context,
                    data.icon,
                    data.isDay,
                    wide = layoutRes == R.layout.widget_weather_wide,
                ),
            )
            views.setViewVisibility(
                R.id.widget_temp_unit,
                if (tempUnit.isEmpty()) View.GONE else View.VISIBLE,
            )
            views.setViewVisibility(
                R.id.widget_highlow,
                if (data.highLow.isEmpty()) View.GONE else View.VISIBLE,
            )
            views.setViewVisibility(
                R.id.widget_updated,
                if (updatedText.isEmpty()) View.GONE else View.VISIBLE,
            )
            // 更新时间整行隐藏时，上方的细线也一起藏掉，避免留一条无意义的横线。
            views.setViewVisibility(
                R.id.widget_updated_rule,
                if (updatedText.isEmpty()) View.GONE else View.VISIBLE,
            )
            views.setContentDescription(
                R.id.widget_root,
                listOf(data.city, data.temp, data.condition, data.highLow, updatedText)
                    .filter { it.isNotEmpty() }
                    .joinToString(" "),
            )

            val intent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val pendingIntent = PendingIntent.getActivity(
                context,
                appWidgetId,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            views.setOnClickPendingIntent(R.id.widget_root, pendingIntent)

            manager.updateAppWidget(appWidgetId, views)
        }

        /**
         * 「更新时间」行文案：超过 [STALE_AFTER_MILLIS] 未刷新时追加「· 数据较旧」。
         *
         * 纯本地判断，不联网也不触发 Flutter 刷新；updatedAtMillis == 0（从没写过 /
         * 旧版本遗留数据）时保持原样，避免把引导文案误标成旧数据。
         */
        private fun staleAwareUpdatedText(
            context: Context,
            data: WeatherWidgetData,
        ): String {
            if (data.updated.isEmpty()) return ""
            if (data.updatedAtMillis <= 0L) return data.updated
            val age = System.currentTimeMillis() - data.updatedAtMillis
            // age < 0 说明系统时间被往回调过，同样按「无法判断」处理，不误报。
            if (age <= STALE_AFTER_MILLIS) return data.updated
            return context.getString(R.string.widget_updated_stale, data.updated)
        }

        /** 「18°C」→（18, °C）；没有单位时第二项为空，温度单位单独隐藏。 */
        private fun splitTemp(temp: String): Pair<String, String> {
            val match = Regex("^(-?\\d+(?:\\.\\d+)?)(.*)$").find(temp)
                ?: return temp to ""
            return match.groupValues[1] to match.groupValues[2].trim()
        }

        /** W-03 iconKey → 本地矢量图；未知类型退回云朵，不显示空白。 */
        private fun iconFor(key: String, isDay: Boolean): Int = when {
            (key == "clear" || key == "mostly_clear") && !isDay ->
                R.drawable.widget_ic_clear_night

            key == "clear" || key == "mostly_clear" -> R.drawable.widget_ic_clear
            key.contains("thunder") -> R.drawable.widget_ic_thunder
            key.contains("snow") -> R.drawable.widget_ic_snow
            key.contains("rain") || key.contains("drizzle") || key.contains("shower") ->
                R.drawable.widget_ic_rain
            key.contains("fog") -> R.drawable.widget_ic_fog
            else -> R.drawable.widget_ic_cloud
        }
    }
}

/** 2×2 规格。 */
class WeatherWidgetSmallProvider : BaseWeatherWidgetProvider() {
    override val layoutRes: Int = R.layout.widget_weather_small
}

/** 4×2 规格。 */
class WeatherWidgetWideProvider : BaseWeatherWidgetProvider() {
    override val layoutRes: Int = R.layout.widget_weather_wide
}
