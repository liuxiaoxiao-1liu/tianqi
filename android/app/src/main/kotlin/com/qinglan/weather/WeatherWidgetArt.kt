package com.qinglan.weather

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RadialGradient
import android.graphics.RectF
import android.graphics.Shader
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * 桌面小组件的背景画布（P2-3）。
 *
 * 与 App 主屏共用 `assets/scenes/` 的写实场景素材：按天气章节 + 昼夜选图，
 * 裁成小组件比例后叠一层深色玻璃遮罩，保证白字在雪天/雾天也读得清。
 * 素材来自 APK 内的 Flutter 资源（`assets/flutter_assets/...`），不解码网络图片，
 * 也不读取任何位置信息。素材缺失时退回同色系的渐变，不会出现透明或白底。
 */
internal object WeatherWidgetArt {
    private var cacheKey: String? = null
    private var cacheBitmap: Bitmap? = null

    /** 生成一张带圆角与描边的背景图，供 RemoteViews 的 ImageView 使用。 */
    fun background(context: Context, iconKey: String, isDay: Boolean, wide: Boolean): Bitmap {
        // 系统每 30 分钟会重绘一次小组件：同样天气/昼夜下复用同一张图，避免重复解码。
        val key = "$iconKey|$isDay|$wide"
        val cached = cacheBitmap
        if (cached != null && cacheKey == key && !cached.isRecycled) return cached

        val aspect = if (wide) 2.4f else 1f
        val width = if (wide) 900 else 540
        val height = (width / aspect).roundToInt()
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val rect = RectF(0f, 0f, width.toFloat(), height.toFloat())
        val radius = if (wide) width * 0.06f else width * 0.1f
        val clip = Path().apply {
            addRoundRect(rect, radius, radius, Path.Direction.CW)
        }

        canvas.save()
        canvas.clipPath(clip)
        val photo = loadScenePhoto(context, iconKey, isDay, width, height)
        if (photo != null) {
            canvas.drawBitmap(photo, null, rect, Paint(Paint.FILTER_BITMAP_FLAG))
        } else {
            drawFallbackGradient(canvas, rect, iconKey, isDay)
        }
        drawScrims(canvas, rect, iconKey, isDay)
        canvas.restore()

        val border = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = max(2f, width / 400f)
            color = Color.argb(51, 255, 255, 255)
        }
        val borderRect = RectF(rect)
        borderRect.inset(1f, 1f)
        canvas.drawRoundRect(borderRect, radius, radius, border)
        cacheKey = key
        cacheBitmap = bitmap
        return bitmap
    }

    /**
     * 解码场景图并裁成目标比例。
     *
     * 先按小尺寸解码（约 360px 宽）再放大到目标尺寸，得到轻微柔化的「玻璃」质感，
     * 既省内存，也让白色文字更容易读。
     */
    private fun loadScenePhoto(
        context: Context,
        iconKey: String,
        isDay: Boolean,
        outWidth: Int,
        outHeight: Int,
    ): Bitmap? = try {
        val path = "flutter_assets/${sceneAssetFor(iconKey, isDay)}"
        val bytes = context.assets.open(path).use { it.readBytes() }
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) {
            null
        } else {
            var sample = 1
            // 保留到 ~640px：再低星星与城市灯光就糊没了，太高又浪费 RemoteViews 内存。
            while (bounds.outWidth / (sample * 2) >= 640) sample *= 2
            val decoded = BitmapFactory.decodeByteArray(
                bytes,
                0,
                bytes.size,
                BitmapFactory.Options().apply {
                    inSampleSize = sample
                    inPreferredConfig = Bitmap.Config.ARGB_8888
                },
            )
            if (decoded == null) {
                null
            } else {
                val aspect = outWidth.toFloat() / outHeight.toFloat()
                var cropWidth = decoded.width
                var cropHeight = (cropWidth / aspect).roundToInt()
                if (cropHeight > decoded.height) {
                    cropHeight = decoded.height
                    cropWidth = (cropHeight * aspect).roundToInt()
                }
                val left = ((decoded.width - cropWidth) / 2).coerceAtLeast(0)
                // 取偏上的位置：保留天空与云层，裁掉底部过多地面。
                val top = ((decoded.height - cropHeight) * 0.34f)
                    .roundToInt()
                    .coerceIn(0, decoded.height - cropHeight)
                val crop = Bitmap.createBitmap(
                    decoded,
                    left,
                    top,
                    cropWidth,
                    cropHeight,
                )
                Bitmap.createScaledBitmap(crop, outWidth, outHeight, true)
            }
        }
    } catch (_: Throwable) {
        null
    }

    /** W-03 iconKey → 素材路径，与 Dart 侧 `scene_types.dart` 的映射保持一致。 */
    private fun sceneAssetFor(iconKey: String, isDay: Boolean): String = when {
        iconKey == "clear" || iconKey == "mostly_clear" ->
            if (isDay) "assets/scenes/01_clear_day.webp"
            else "assets/scenes/02_clear_night.webp"

        iconKey.contains("thunder") ->
            if (isDay) "assets/scenes/04_rain.webp"
            else "assets/scenes/07_thunder_night.webp"

        iconKey.contains("snow") ->
            if (isDay) "assets/scenes/05_snow.webp"
            else "assets/scenes/09_snow_night.webp"

        iconKey.contains("rain") || iconKey.contains("drizzle") ||
            iconKey.contains("shower") ->
            if (isDay) "assets/scenes/04_rain.webp"
            else "assets/scenes/08_rain_night.webp"

        iconKey.contains("fog") ->
            if (isDay) "assets/scenes/06_fog.webp"
            else "assets/scenes/10_fog_night.webp"

        else -> "assets/scenes/03_cloudy.webp"
    }

    /** 素材解码失败时的兜底：按天气给一组同色系渐变。 */
    private fun drawFallbackGradient(
        canvas: Canvas,
        rect: RectF,
        iconKey: String,
        isDay: Boolean,
    ) {
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = LinearGradient(
                0f,
                0f,
                rect.width(),
                rect.height(),
                gradientColors(iconKey, isDay),
                null,
                Shader.TileMode.CLAMP,
            )
        }
        canvas.drawRect(rect, paint)
    }

    private fun gradientColors(iconKey: String, isDay: Boolean): IntArray {
        if (!isDay) {
            return when {
                iconKey.contains("clear") || iconKey == "mostly_clear" -> intArrayOf(
                    Color.rgb(5, 11, 28),
                    Color.rgb(18, 32, 66),
                    Color.rgb(42, 60, 99),
                )

                iconKey.contains("snow") -> intArrayOf(
                    Color.rgb(27, 42, 61),
                    Color.rgb(51, 70, 92),
                    Color.rgb(88, 108, 128),
                )

                iconKey.contains("fog") -> intArrayOf(
                    Color.rgb(32, 42, 49),
                    Color.rgb(58, 70, 78),
                    Color.rgb(90, 104, 112),
                )

                iconKey.contains("rain") || iconKey.contains("drizzle") ||
                    iconKey.contains("shower") || iconKey.contains("thunder") ->
                    intArrayOf(
                        Color.rgb(16, 28, 46),
                        Color.rgb(35, 50, 72),
                        Color.rgb(59, 75, 96),
                    )

                else -> intArrayOf(
                    Color.rgb(16, 24, 32),
                    Color.rgb(35, 48, 61),
                    Color.rgb(63, 77, 90),
                )
            }
        }
        return when {
            iconKey.contains("thunder") -> intArrayOf(
                Color.rgb(29, 34, 51),
                Color.rgb(58, 63, 87),
                Color.rgb(91, 91, 120),
            )

            iconKey.contains("snow") -> intArrayOf(
                Color.rgb(111, 135, 155),
                Color.rgb(168, 189, 204),
                Color.rgb(222, 233, 242),
            )

            iconKey.contains("fog") -> intArrayOf(
                Color.rgb(93, 106, 114),
                Color.rgb(141, 154, 161),
                Color.rgb(200, 208, 212),
            )

            iconKey.contains("rain") || iconKey.contains("drizzle") ||
                iconKey.contains("shower") ->
                intArrayOf(
                    Color.rgb(44, 63, 82),
                    Color.rgb(74, 99, 121),
                    Color.rgb(116, 138, 155),
                )

            iconKey == "clear" || iconKey == "mostly_clear" -> intArrayOf(
                Color.rgb(46, 114, 184),
                Color.rgb(111, 169, 221),
                Color.rgb(195, 224, 244),
            )

            else -> intArrayOf(
                Color.rgb(88, 115, 140),
                Color.rgb(140, 166, 184),
                Color.rgb(204, 216, 225),
            )
        }
    }

    /**
     * 玻璃遮罩：整体压深 + 上浅下深的渐变 + 右上角一点天光。
     *
     * 雪/雾素材本身很亮，压得更多；夜景素材本身够暗，只做轻微渐深。
     */
    private fun drawScrims(
        canvas: Canvas,
        rect: RectF,
        iconKey: String,
        isDay: Boolean,
    ) {
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)

        // 多云/未知在夜里用的是白天素材，先整体压暗偏蓝。
        if (!isDay && !sceneAssetFor(iconKey, false).contains("_night")) {
            paint.color = Color.argb(118, 18, 29, 49)
            canvas.drawRect(rect, paint)
        }

        val baseAlpha = when {
            !isDay -> 0.18f
            iconKey.contains("snow") || iconKey.contains("fog") -> 0.44f
            iconKey.contains("thunder") -> 0.4f
            iconKey.contains("rain") || iconKey.contains("drizzle") ||
                iconKey.contains("shower") -> 0.4f

            iconKey == "clear" || iconKey == "mostly_clear" -> 0.28f
            else -> 0.36f
        }
        paint.color = Color.argb((baseAlpha * 255).roundToInt(), 8, 14, 26)
        canvas.drawRect(rect, paint)

        paint.shader = LinearGradient(
            0f,
            0f,
            0f,
            rect.height(),
            intArrayOf(
                Color.argb(51, 5, 10, 20),
                Color.TRANSPARENT,
                Color.argb(87, 5, 10, 20),
            ),
            floatArrayOf(0f, 0.46f, 1f),
            Shader.TileMode.CLAMP,
        )
        canvas.drawRect(rect, paint)

        paint.shader = RadialGradient(
            rect.width() * 0.82f,
            rect.height() * 0.12f,
            rect.width() * 0.62f,
            intArrayOf(Color.argb(40, 255, 255, 255), Color.TRANSPARENT),
            null,
            Shader.TileMode.CLAMP,
        )
        canvas.drawRect(rect, paint)
        paint.shader = null
    }
}
