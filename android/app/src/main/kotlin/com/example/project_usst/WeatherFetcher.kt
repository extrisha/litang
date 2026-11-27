package com.example.project_usst

import android.content.Context
import android.content.SharedPreferences
import android.util.Log
import es.antonborri.home_widget.HomeWidgetPlugin
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.roundToInt

/**
 * 小组件天气：只走**中国天气网**（`weather.cma.cn`，国家站 58362 宝山）。
 *
 * 之前用的是 Open-Meteo，逐小时精度更好，但它在境外，国内网络经常连不上——
 * 表现就是「点刷新没反应 / 天气永远是占位符」。宁可要「今日小雨 · 带伞」
 * 这种粗粒度，也要保证一定能出数据。
 */
object WeatherFetcher {
    private const val TAG = "WeatherFetcher"

    private const val CMA_URL =
        "https://weather.cma.cn/api/weather/view?stationid=58362"
    private val refreshInFlight = AtomicBoolean(false)

    /** 抓取并写回 SharedPreferences；成功返回 true。调用方需在后台线程执行。 */
    fun refresh(context: Context): Boolean {
        val prefs = HomeWidgetPlugin.getData(context)
        return try {
            val json = readJson(openConnection(CMA_URL))
            val summary = parseCma(json)
                ?: return fail(prefs, "中国天气网没有当天预报")

            prefs.edit()
                .putString("weather_time_window", summary.window)
                .putString("weather_temp_range", summary.tempRange)
                .putString("weather_umbrella_advice", summary.umbrella)
                .putString("weather_probability", summary.probability)
                .putBoolean("weather_has_rain", summary.hasRain)
                .putString("weather_icon_type", summary.icon)
                .putString("weather_source", "中国天气网")
                .putLong("weather_synced_at", System.currentTimeMillis())
                .remove("weather_last_error")
                .apply()
            true
        } catch (t: Throwable) {
            Log.w(TAG, "天气抓取失败", t)
            fail(prefs, t.message ?: t.javaClass.simpleName)
        }
    }

    /** 距离上次成功抓取超过 [minIntervalMs] 才抓一次，给 30 分钟的 onUpdate 用。 */
    fun refreshIfStale(context: Context, minIntervalMs: Long = 30 * 60 * 1000L) {
        val prefs = HomeWidgetPlugin.getData(context)
        val last = readTimestamp(prefs, "weather_synced_at")
        val elapsed = System.currentTimeMillis() - last
        if (elapsed in 0 until minIntervalMs) return
        if (!refreshInFlight.compareAndSet(false, true)) return
        Thread {
            try {
                if (refresh(context)) {
                    TodayScheduleWidgetProvider.updateAll(context)
                }
            } catch (t: Throwable) {
                Log.w(TAG, "定期抓取异常", t)
            } finally {
                refreshInFlight.set(false)
            }
        }.start()
    }

    /**
     * 读一个时间戳（毫秒）。
     *
     * **不能直接 `getLong`**：设置页「立即刷新天气」是从 Flutter 侧写这个 key 的
     * （`saveWidgetData<int>(key, 0)` → 底层存成 **Integer**），而本侧写的是 **Long**。
     * `SharedPreferences.getLong` 撞上 Integer 会抛 ClassCastException：
     *   * 4×2 的 onUpdate 在同一个 try 里排在跨天推演之前 —— 推演被一起跳过；
     *   * 4×1 的 onUpdate 没有 try —— 直接把进程崩掉。
     * 所以统一按 Number 读，两种存储类型都能吃。
     */
    internal fun readTimestamp(prefs: SharedPreferences, key: String): Long {
        val raw = prefs.all[key]
        return when (raw) {
            is Long -> raw
            is Int -> raw.toLong()
            is Float -> raw.toLong()
            is Double -> raw.toLong()
            is String -> raw.toLongOrNull() ?: 0L
            else -> 0L
        }
    }

    private data class Summary(
        val window: String,
        val tempRange: String,
        val umbrella: String,
        val probability: String,
        val icon: String,
        val hasRain: Boolean
    )

    private fun parseCma(json: JSONObject): Summary? {
        if (json.optInt("code", -1) != 0) return null
        val data = json.optJSONObject("data") ?: return null
        val daily = data.optJSONArray("daily") ?: return null
        val today = daily.optJSONObject(0) ?: return null

        val high = today.optDouble("high", Double.NaN)
        val low = today.optDouble("low", Double.NaN)
        val dayCode = today.optInt("dayCode", -1)
        val nightCode = today.optInt("nightCode", -1)
        val dayText = if (today.isNull("dayText")) "" else today.optString("dayText", "")
        val nightText = if (today.isNull("nightText")) "" else today.optString("nightText", "")

        val dayWet = isCmaWet(dayCode)
        val nightWet = isCmaWet(nightCode)
        val snow = if (dayWet) isCmaSnow(dayCode) else isCmaSnow(nightCode)

        val window: String
        val umbrella: String
        when {
            dayWet -> {
                window = if (dayText.isEmpty()) "今日有雨" else "今日$dayText"
                umbrella = "带伞"
            }
            nightWet -> {
                window = if (nightText.isEmpty()) "夜间有雨" else "夜间$nightText"
                umbrella = "稍后带伞"
            }
            else -> {
                window = "今日全天无雨"
                umbrella = ""
            }
        }

        val tempRange = if (!high.isFinite() || !low.isFinite()) {
            "--° ~ --°C"
        } else {
            "${low.roundToInt()}° ~ ${high.roundToInt()}°C"
        }

        return Summary(
            window = window,
            tempRange = tempRange,
            umbrella = umbrella,
            probability = if (dayWet || nightWet) "有降水" else "全天干爽",
            icon = when {
                (dayWet || nightWet) && snow -> "snow"
                dayWet || nightWet -> "rain"
                dayText.contains("晴") -> "sunny"
                else -> "cloudy"
            },
            hasRain = dayWet || nightWet
        )
    }

    private fun fail(
        prefs: android.content.SharedPreferences,
        reason: String
    ): Boolean {
        prefs.edit()
            .putString("weather_last_error", reason)
            .putLong("weather_last_attempt_at", System.currentTimeMillis())
            .apply()
        return false
    }

    private fun openConnection(url: String): HttpURLConnection {
        val conn = URL(url).openConnection() as HttpURLConnection
        conn.requestMethod = "GET"
        conn.connectTimeout = 6000
        conn.readTimeout = 6000
        conn.setRequestProperty("Accept", "application/json")
        conn.setRequestProperty(
            "User-Agent",
            "Mozilla/5.0 (Linux; Android 14) LitangWidget"
        )
        if (conn.responseCode !in 200..299) {
            conn.disconnect()
            throw IllegalStateException("HTTP ${conn.responseCode}")
        }
        return conn
    }

    private fun readJson(conn: HttpURLConnection): JSONObject = try {
        val body = conn.inputStream.bufferedReader().use { it.readText() }
        JSONObject(body)
    } finally {
        conn.disconnect()
    }

    /** 中国天气网天气现象码里带降水的那些。 */
    private fun isCmaWet(code: Int): Boolean = code in setOf(
        3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17,
        19, 21, 22, 23, 24, 25, 26, 27, 28
    )

    private fun isCmaSnow(code: Int): Boolean = code in setOf(
        13, 14, 15, 16, 17, 26, 27, 28
    )
}
