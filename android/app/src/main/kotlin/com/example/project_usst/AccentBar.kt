package com.example.project_usst

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.util.Log
import java.util.concurrent.ConcurrentHashMap

/**
 * 列表左侧那条小色条。
 *
 * 为什么用 Bitmap 而不是 `setInt(id, "setColorFilter", color)`：
 * RemoteViews 的方法调用是反射实现的，`ImageView.setColorFilter(int)` 在新版本
 * 系统上不一定能被反射命中（还有 ColorFilter / ColorStateList 两个重载），
 * 命中不了就静默失败——表现就是「颜色永远是 drawable 里的默认色」。
 * 直接画一张 3×20dp 的圆头小图交给 `setImageViewBitmap`，结果确定、不依赖反射。
 */
object AccentBar {
    private const val TAG = "AccentBar"
    private const val WIDTH_DP = 3f
    private const val HEIGHT_DP = 20f
    private const val MAX_CACHE = 32

    private val cache = ConcurrentHashMap<Int, Bitmap>()

    fun bitmap(context: Context, color: Int): Bitmap {
        cache[color]?.let { return it }
        return try {
            val density = context.resources.displayMetrics.density
            val width = (WIDTH_DP * density).toInt().coerceAtLeast(3)
            val height = (HEIGHT_DP * density).toInt().coerceAtLeast(8)
            val bmp = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bmp)
            val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { this.color = color }
            val radius = width / 2f
            canvas.drawRoundRect(
                0f,
                0f,
                width.toFloat(),
                height.toFloat(),
                radius,
                radius,
                paint
            )
            if (cache.size >= MAX_CACHE) cache.clear()
            cache[color] = bmp
            bmp
        } catch (t: Throwable) {
            Log.w(TAG, "色条生成失败，用灰条兜底", t)
            fallback(context)
        }
    }

    private fun fallback(context: Context): Bitmap {
        val cached = cache[FALLBACK]
        if (cached != null) return cached
        val density = context.resources.displayMetrics.density
        val width = (WIDTH_DP * density).toInt().coerceAtLeast(3)
        val height = (HEIGHT_DP * density).toInt().coerceAtLeast(8)
        val bmp = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        Canvas(bmp).drawRect(0f, 0f, width.toFloat(), height.toFloat(),
            Paint().apply { color = FALLBACK })
        cache[FALLBACK] = bmp
        return bmp
    }

    private val FALLBACK = Color.parseColor("#9E9E9E")
}
