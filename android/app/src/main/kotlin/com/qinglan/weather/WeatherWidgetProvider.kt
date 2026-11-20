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

            views.setTextViewText(R.id.widget_city, data.city)
            views.setTextViewText(R.id.widget_temp, data.temp)
            views.setTextViewText(R.id.widget_condition, data.condition)
            views.setTextViewText(R.id.widget_highlow, data.highLow)
            views.setTextViewText(R.id.widget_updated, data.updated)
            views.setImageViewResource(R.id.widget_icon, iconFor(data.icon))
            views.setViewVisibility(
                R.id.widget_highlow,
                if (data.highLow.isEmpty()) View.GONE else View.VISIBLE,
            )
            views.setViewVisibility(
                R.id.widget_updated,
                if (data.updated.isEmpty()) View.GONE else View.VISIBLE,
            )
            views.setContentDescription(
                R.id.widget_root,
                listOf(data.city, data.temp, data.condition, data.highLow)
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

        /** W-03 iconKey → 本地矢量图；未知类型退回云朵，不显示空白。 */
        private fun iconFor(key: String): Int = when {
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
