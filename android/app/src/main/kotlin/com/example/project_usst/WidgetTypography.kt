package com.example.project_usst

import android.content.Context
import android.util.TypedValue
import android.widget.RemoteViews

/**
 * 桌面小组件统一字号基准与封顶缩放（0.95x ~ 1.15x）。
 *
 * 小组件处于桌面固定网格（4×1 净高约 44dp，4×2 左栏约 36% 宽），若直接用 `sp`
 * 跟随系统 1.3x~2.0x 大字体会把文字挤爆或裁切；统一以 `dp` 写入并叠加钳制后的
 * `fontScale`，同时消除 9sp 极小字号（全组件最低 10dp），与 Flutter 预览卡保持 1:1 一致。
 */
object WidgetTypography {
    const val MIN_FONT_SCALE = 0.95f
    const val MAX_FONT_SCALE = 1.15f

    fun clampedFontScale(context: Context): Float {
        val raw = context.resources.configuration.fontScale
        if (!raw.isFinite() || raw <= 0f) return 1.0f
        return raw.coerceIn(MIN_FONT_SCALE, MAX_FONT_SCALE)
    }

    private fun applySize(views: RemoteViews, viewId: Int, baseDp: Float, scale: Float) {
        views.setTextViewTextSize(viewId, TypedValue.COMPLEX_UNIT_DIP, baseDp * scale)
    }

    fun applyMainWidgetSizes(context: Context, views: RemoteViews) {
        val scale = clampedFontScale(context)
        applySize(views, R.id.widget_ecard_btn, 10f, scale)
        applySize(views, R.id.widget_week_text, 10f, scale)
        applySize(views, R.id.widget_date_text, 14f, scale)
        applySize(views, R.id.widget_weekday_text, 10f, scale)
        applySize(views, R.id.widget_temp_text, 11f, scale)
        applySize(views, R.id.widget_weather_text, 10f, scale)
        applyModeViewSizes(context, views, scale)
    }

    fun applyModeViewSizes(
        context: Context,
        views: RemoteViews,
        scale: Float = clampedFontScale(context)
    ) {
        applySize(views, R.id.widget_days_ahead_label, 10f, scale)
        applySize(views, R.id.widget_today_count, 10f, scale)
        applySize(views, R.id.widget_toggle_btn, 10f, scale)
        applySize(views, R.id.widget_empty_title, 11f, scale)
        applySize(views, R.id.widget_empty_sub, 10f, scale)
    }

    fun applyCourseItemSizes(context: Context, views: RemoteViews) {
        val scale = clampedFontScale(context)
        applySize(views, R.id.item_course_name, 12f, scale)
        applySize(views, R.id.item_course_time, 10f, scale)
        applySize(views, R.id.item_course_room, 10f, scale)
        applySize(views, R.id.item_course_teacher, 10f, scale)
        applySize(views, R.id.item_course_status, 10f, scale)
    }

    fun applyCompactWidgetSizes(context: Context, views: RemoteViews) {
        val scale = clampedFontScale(context)
        applySize(views, R.id.compact_week, 10f, scale)
        applySize(views, R.id.compact_weekday, 13f, scale)
        applySize(views, R.id.compact_title, 13f, scale)
        applySize(views, R.id.compact_sub, 11f, scale)
        applySize(views, R.id.compact_temp, 11f, scale)
        applySize(views, R.id.compact_weather, 10f, scale)
    }
}
