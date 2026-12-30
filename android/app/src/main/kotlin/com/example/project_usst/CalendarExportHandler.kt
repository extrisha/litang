package com.example.project_usst

import android.Manifest
import android.accounts.Account
import android.app.Activity
import android.content.ContentResolver
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.pm.PackageManager
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.CalendarContract
import android.util.Log
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference
import java.util.Calendar
import java.util.TimeZone
import java.util.concurrent.Executors

/**
 * Android 系统日历导出与幂等增量同步通道（`litang/calendar`）。
 *
 * 仅操作带有 `CUSTOM_APP_PACKAGE = packageName` 且 `CUSTOM_APP_URI` 以 `litang://schedule/`
 * 开头的事件，绝不修改或删除用户自己的其它日历事件。
 */
object CalendarExportHandler {
    private const val CHANNEL = "litang/calendar"
    private const val TAG = "CalendarExport"
    private const val REQUEST_CODE_CALENDAR = 4102
    private const val URI_PREFIX = "litang://schedule/"
    private const val LOCAL_ACCOUNT_NAME = "理堂"
    private const val LOCAL_CALENDAR_NAME = "litang_schedule"
    private const val LOCAL_CALENDAR_DISPLAY = "理堂日程"
    private const val TZ_SHANGHAI = "Asia/Shanghai"
    private const val BRAND_RED = 0xFFC52233.toInt()

    private val permissions = arrayOf(
        Manifest.permission.READ_CALENDAR,
        Manifest.permission.WRITE_CALENDAR,
    )

    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    private var activityRef: WeakReference<Activity>? = null
    private var pendingPermissionResult: MethodChannel.Result? = null

    fun register(messenger: BinaryMessenger, activity: Activity) {
        activityRef = WeakReference(activity)
        val appContext = activity.applicationContext
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "checkPermission" -> {
                    val granted = hasCalendarPermissions(appContext)
                    result.success(
                        mapOf(
                            "granted" to granted,
                            "permanentlyDenied" to false,
                        ),
                    )
                }

                "requestPermission" -> {
                    handleRequestPermission(appContext, result)
                }

                "listCalendars" -> {
                    if (!hasCalendarPermissions(appContext)) {
                        result.error("permission_denied", "尚未授予系统日历权限", null)
                        return@setMethodCallHandler
                    }
                    executor.execute {
                        try {
                            val list = listWritableCalendars(appContext)
                            mainHandler.post { result.success(list) }
                        } catch (e: Exception) {
                            Log.w(TAG, "读取系统日历列表失败", e)
                            mainHandler.post {
                                result.error("query_failed", "读取系统日历列表失败", null)
                            }
                        }
                    }
                }

                "createLocalCalendar" -> {
                    if (!hasCalendarPermissions(appContext)) {
                        result.error("permission_denied", "尚未授予系统日历权限", null)
                        return@setMethodCallHandler
                    }
                    executor.execute {
                        try {
                            val created = createOrFindLocalCalendar(appContext)
                            mainHandler.post { result.success(created) }
                        } catch (e: Exception) {
                            Log.w(TAG, "创建本地理堂日历失败", e)
                            mainHandler.post {
                                result.error("create_failed", "创建本地「理堂」日历失败", null)
                            }
                        }
                    }
                }

                "syncEvents" -> {
                    if (!hasCalendarPermissions(appContext)) {
                        result.error("permission_denied", "尚未授予系统日历权限", null)
                        return@setMethodCallHandler
                    }
                    val calendarId = call.argument<Number>("calendarId")?.toLong()
                    @Suppress("UNCHECKED_CAST")
                    val rawEvents = call.argument<List<Map<String, Any?>>>("events")
                    if (calendarId == null || calendarId <= 0 || rawEvents == null) {
                        result.error("invalid_args", "缺少日历 ID 或日程数据", null)
                        return@setMethodCallHandler
                    }
                    executor.execute {
                        try {
                            val summary = syncEvents(appContext, calendarId, rawEvents)
                            mainHandler.post { result.success(summary) }
                        } catch (e: Exception) {
                            Log.w(TAG, "同步系统日历失败", e)
                            mainHandler.post {
                                result.error("sync_failed", "同步系统日历失败，请重试", null)
                            }
                        }
                    }
                }

                "clearEvents" -> {
                    if (!hasCalendarPermissions(appContext)) {
                        result.error("permission_denied", "尚未授予系统日历权限", null)
                        return@setMethodCallHandler
                    }
                    val calendarId = call.argument<Number>("calendarId")?.toLong()
                    if (calendarId == null || calendarId <= 0) {
                        result.error("invalid_args", "缺少日历 ID", null)
                        return@setMethodCallHandler
                    }
                    executor.execute {
                        try {
                            val deleted = clearLitangEvents(appContext, calendarId)
                            mainHandler.post { result.success(deleted) }
                        } catch (e: Exception) {
                            Log.w(TAG, "清除已导入日程失败", e)
                            mainHandler.post {
                                result.error("clear_failed", "清除已导入日程失败，请重试", null)
                            }
                        }
                    }
                }

                else -> result.notImplemented()
            }
        }
    }

    fun onRequestPermissionsResult(
        requestCode: Int,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode != REQUEST_CODE_CALENDAR) return false
        val pending = pendingPermissionResult
        pendingPermissionResult = null
        if (pending == null) return true
        val granted = grantResults.isNotEmpty() &&
            grantResults.all { it == PackageManager.PERMISSION_GRANTED }
        val activity = activityRef?.get()
        val permanentlyDenied = !granted && activity != null &&
            !ActivityCompat.shouldShowRequestPermissionRationale(
                activity,
                Manifest.permission.WRITE_CALENDAR,
            ) &&
            !ActivityCompat.shouldShowRequestPermissionRationale(
                activity,
                Manifest.permission.READ_CALENDAR,
            )
        pending.success(
            mapOf(
                "granted" to granted,
                "permanentlyDenied" to permanentlyDenied,
            ),
        )
        return true
    }

    private fun hasCalendarPermissions(context: Context): Boolean {
        return permissions.all { perm ->
            ContextCompat.checkSelfPermission(context, perm) == PackageManager.PERMISSION_GRANTED
        }
    }

    private fun handleRequestPermission(context: Context, result: MethodChannel.Result) {
        if (hasCalendarPermissions(context)) {
            result.success(mapOf("granted" to true, "permanentlyDenied" to false))
            return
        }
        val activity = activityRef?.get()
        if (activity == null || activity.isFinishing || activity.isDestroyed) {
            result.success(mapOf("granted" to false, "permanentlyDenied" to false))
            return
        }
        pendingPermissionResult?.success(
            mapOf("granted" to false, "permanentlyDenied" to false),
        )
        pendingPermissionResult = result
        ActivityCompat.requestPermissions(activity, permissions, REQUEST_CODE_CALENDAR)
    }

    private fun listWritableCalendars(context: Context): List<Map<String, Any>> {
        val projection = arrayOf(
            CalendarContract.Calendars._ID,
            CalendarContract.Calendars.CALENDAR_DISPLAY_NAME,
            CalendarContract.Calendars.ACCOUNT_NAME,
            CalendarContract.Calendars.ACCOUNT_TYPE,
            CalendarContract.Calendars.CALENDAR_ACCESS_LEVEL,
            CalendarContract.Calendars.IS_PRIMARY,
            CalendarContract.Calendars.VISIBLE,
        )
        val selection = "${CalendarContract.Calendars.CALENDAR_ACCESS_LEVEL} >= ?"
        val selectionArgs = arrayOf(
            CalendarContract.Calendars.CAL_ACCESS_CONTRIBUTOR.toString(),
        )
        val items = mutableListOf<Map<String, Any>>()
        context.contentResolver.query(
            CalendarContract.Calendars.CONTENT_URI,
            projection,
            selection,
            selectionArgs,
            null,
        )?.use { cursor ->
            val idIdx = cursor.getColumnIndex(CalendarContract.Calendars._ID)
            val nameIdx = cursor.getColumnIndex(CalendarContract.Calendars.CALENDAR_DISPLAY_NAME)
            val accNameIdx = cursor.getColumnIndex(CalendarContract.Calendars.ACCOUNT_NAME)
            val accTypeIdx = cursor.getColumnIndex(CalendarContract.Calendars.ACCOUNT_TYPE)
            val primaryIdx = cursor.getColumnIndex(CalendarContract.Calendars.IS_PRIMARY)
            while (cursor.moveToNext()) {
                val id = cursor.getLong(idIdx)
                val displayName = cursor.getString(nameIdx)?.trim().orEmpty()
                val accountName = cursor.getString(accNameIdx)?.trim().orEmpty()
                val accountType = cursor.getString(accTypeIdx)?.trim().orEmpty()
                val isPrimary = if (primaryIdx >= 0) cursor.getInt(primaryIdx) == 1 else false
                val isLitangLocal = accountType == CalendarContract.ACCOUNT_TYPE_LOCAL &&
                    accountName == LOCAL_ACCOUNT_NAME
                items.add(
                    mapOf(
                        "id" to id,
                        "displayName" to displayName.ifEmpty { "日历 #$id" },
                        "accountName" to accountName,
                        "accountType" to accountType,
                        "isPrimary" to isPrimary,
                        "isLitangLocal" to isLitangLocal,
                    ),
                )
            }
        }
        items.sortWith(
            compareByDescending<Map<String, Any>> { it["isLitangLocal"] == true }
                .thenByDescending {
                    (it["accountType"] as? String).orEmpty().lowercase().contains("google")
                }
                .thenByDescending { it["isPrimary"] == true }
                .thenBy { (it["displayName"] as? String).orEmpty() },
        )
        return items
    }

    private fun createOrFindLocalCalendar(context: Context): Map<String, Any>? {
        val existing = listWritableCalendars(context).firstOrNull {
            it["isLitangLocal"] == true
        }
        if (existing != null) return existing

        val syncUri = CalendarContract.Calendars.CONTENT_URI.buildUpon()
            .appendQueryParameter(CalendarContract.CALLER_IS_SYNCADAPTER, "true")
            .appendQueryParameter(CalendarContract.Calendars.ACCOUNT_NAME, LOCAL_ACCOUNT_NAME)
            .appendQueryParameter(
                CalendarContract.Calendars.ACCOUNT_TYPE,
                CalendarContract.ACCOUNT_TYPE_LOCAL,
            )
            .build()

        val values = ContentValues().apply {
            put(CalendarContract.Calendars.ACCOUNT_NAME, LOCAL_ACCOUNT_NAME)
            put(CalendarContract.Calendars.ACCOUNT_TYPE, CalendarContract.ACCOUNT_TYPE_LOCAL)
            put(CalendarContract.Calendars.NAME, LOCAL_CALENDAR_NAME)
            put(CalendarContract.Calendars.CALENDAR_DISPLAY_NAME, LOCAL_CALENDAR_DISPLAY)
            put(CalendarContract.Calendars.CALENDAR_COLOR, BRAND_RED)
            put(
                CalendarContract.Calendars.CALENDAR_ACCESS_LEVEL,
                CalendarContract.Calendars.CAL_ACCESS_OWNER,
            )
            put(CalendarContract.Calendars.OWNER_ACCOUNT, LOCAL_ACCOUNT_NAME)
            put(CalendarContract.Calendars.CALENDAR_TIME_ZONE, TZ_SHANGHAI)
            put(CalendarContract.Calendars.SYNC_EVENTS, 1)
            put(CalendarContract.Calendars.VISIBLE, 1)
        }
        val insertedUri = context.contentResolver.insert(syncUri, values) ?: return null
        val id = ContentUris.parseId(insertedUri)
        if (id <= 0) return null
        return mapOf(
            "id" to id,
            "displayName" to LOCAL_CALENDAR_DISPLAY,
            "accountName" to LOCAL_ACCOUNT_NAME,
            "accountType" to CalendarContract.ACCOUNT_TYPE_LOCAL,
            "isPrimary" to false,
            "isLitangLocal" to true,
        )
    }

    private data class ExistingEvent(
        val id: Long,
        val title: String,
        val dtStart: Long,
        val dtEnd: Long,
        val duration: String,
        val rrule: String,
        val allDay: Boolean,
        val location: String,
        val description: String,
    )

    private fun buildRfcDuration(dtStart: Long, dtEnd: Long, allDay: Boolean): String {
        if (allDay) {
            val days = ((dtEnd - dtStart) / 86_400_000L).coerceAtLeast(1L)
            return "P${days}D"
        }
        val seconds = ((dtEnd - dtStart) / 1000L).coerceAtLeast(60L)
        return if (seconds % 60L == 0L) {
            "PT${seconds / 60L}M"
        } else {
            "PT${seconds}S"
        }
    }

    private fun requestCalendarSyncNow(context: Context, calendarId: Long) {
        try {
            val projection = arrayOf(
                CalendarContract.Calendars.ACCOUNT_NAME,
                CalendarContract.Calendars.ACCOUNT_TYPE,
            )
            val uri = ContentUris.withAppendedId(
                CalendarContract.Calendars.CONTENT_URI,
                calendarId,
            )
            context.contentResolver.query(uri, projection, null, null, null)?.use { cursor ->
                if (!cursor.moveToFirst()) return
                val accName = cursor.getString(0)?.trim().orEmpty()
                val accType = cursor.getString(1)?.trim().orEmpty()
                if (accName.isEmpty() ||
                    accType.isEmpty() ||
                    accType == CalendarContract.ACCOUNT_TYPE_LOCAL
                ) {
                    return
                }
                val extras = Bundle().apply {
                    putBoolean(ContentResolver.SYNC_EXTRAS_MANUAL, true)
                    putBoolean(ContentResolver.SYNC_EXTRAS_EXPEDITED, true)
                }
                ContentResolver.requestSync(
                    Account(accName, accType),
                    CalendarContract.AUTHORITY,
                    extras,
                )
            }
        } catch (e: Exception) {
            Log.w(TAG, "唤醒系统日历立即同步失败（将等待系统自动调度）", e)
        }
    }

    private fun toUtcMidnightMillis(localMillis: Long): Long {
        val shanghai = Calendar.getInstance(TimeZone.getTimeZone(TZ_SHANGHAI)).apply {
            timeInMillis = localMillis
        }
        val utc = Calendar.getInstance(TimeZone.getTimeZone("UTC")).apply {
            clear()
            set(
                shanghai.get(Calendar.YEAR),
                shanghai.get(Calendar.MONTH),
                shanghai.get(Calendar.DAY_OF_MONTH),
                0,
                0,
                0,
            )
        }
        return utc.timeInMillis
    }

    private fun syncEvents(
        context: Context,
        calendarId: Long,
        rawEvents: List<Map<String, Any?>>,
    ): Map<String, Int> {
        val resolver = context.contentResolver
        val existingByUid = mutableMapOf<String, ExistingEvent>()

        val projection = arrayOf(
            CalendarContract.Events._ID,
            CalendarContract.Events.CUSTOM_APP_URI,
            CalendarContract.Events.TITLE,
            CalendarContract.Events.DTSTART,
            CalendarContract.Events.DTEND,
            CalendarContract.Events.DURATION,
            CalendarContract.Events.RRULE,
            CalendarContract.Events.ALL_DAY,
            CalendarContract.Events.EVENT_LOCATION,
            CalendarContract.Events.DESCRIPTION,
        )
        val selection =
            "${CalendarContract.Events.CALENDAR_ID} = ? AND " +
                "${CalendarContract.Events.CUSTOM_APP_PACKAGE} = ? AND " +
                "${CalendarContract.Events.CUSTOM_APP_URI} LIKE ? AND " +
                "${CalendarContract.Events.DELETED} = 0"
        val selectionArgs = arrayOf(
            calendarId.toString(),
            context.packageName,
            "$URI_PREFIX%",
        )

        resolver.query(
            CalendarContract.Events.CONTENT_URI,
            projection,
            selection,
            selectionArgs,
            null,
        )?.use { cursor ->
            val idIdx = cursor.getColumnIndex(CalendarContract.Events._ID)
            val uriIdx = cursor.getColumnIndex(CalendarContract.Events.CUSTOM_APP_URI)
            val titleIdx = cursor.getColumnIndex(CalendarContract.Events.TITLE)
            val startIdx = cursor.getColumnIndex(CalendarContract.Events.DTSTART)
            val endIdx = cursor.getColumnIndex(CalendarContract.Events.DTEND)
            val durationIdx = cursor.getColumnIndex(CalendarContract.Events.DURATION)
            val rruleIdx = cursor.getColumnIndex(CalendarContract.Events.RRULE)
            val allDayIdx = cursor.getColumnIndex(CalendarContract.Events.ALL_DAY)
            val locIdx = cursor.getColumnIndex(CalendarContract.Events.EVENT_LOCATION)
            val descIdx = cursor.getColumnIndex(CalendarContract.Events.DESCRIPTION)
            while (cursor.moveToNext()) {
                val appUri = cursor.getString(uriIdx).orEmpty()
                if (!appUri.startsWith(URI_PREFIX)) continue
                val uid = appUri.removePrefix(URI_PREFIX)
                existingByUid[uid] = ExistingEvent(
                    id = cursor.getLong(idIdx),
                    title = cursor.getString(titleIdx).orEmpty(),
                    dtStart = cursor.getLong(startIdx),
                    dtEnd = if (cursor.isNull(endIdx)) 0L else cursor.getLong(endIdx),
                    duration = cursor.getString(durationIdx).orEmpty(),
                    rrule = cursor.getString(rruleIdx).orEmpty(),
                    allDay = cursor.getInt(allDayIdx) == 1,
                    location = cursor.getString(locIdx).orEmpty(),
                    description = cursor.getString(descIdx).orEmpty(),
                )
            }
        }

        var inserted = 0
        var updated = 0
        var deleted = 0

        for (item in rawEvents) {
            val uid = (item["uid"] as? String)?.trim().orEmpty()
            val title = (item["title"] as? String)?.trim().orEmpty()
            val rawStart = (item["startMillis"] as? Number)?.toLong() ?: continue
            val rawEnd = (item["endMillis"] as? Number)?.toLong() ?: continue
            if (uid.isEmpty() || title.isEmpty()) continue
            val allDay = item["allDay"] == true
            val dtStart = if (allDay) toUtcMidnightMillis(rawStart) else rawStart
            val dtEnd = if (allDay) {
                val candidate = toUtcMidnightMillis(rawEnd)
                if (candidate > dtStart) candidate else dtStart + 86_400_000L
            } else {
                if (rawEnd > dtStart) rawEnd else dtStart + 1_800_000L
            }
            val location = (item["location"] as? String)?.trim().orEmpty()
            val description = (item["description"] as? String)?.trim().orEmpty()
            val rrule = (item["rrule"] as? String)?.trim().orEmpty()
            val isRecurring = rrule.isNotEmpty()
            val duration = if (isRecurring) buildRfcDuration(dtStart, dtEnd, allDay) else ""
            val reminders = ((item["reminderMinutes"] as? List<*>) ?: emptyList<Any>())
                .mapNotNull { (it as? Number)?.toInt() }
                .filter { it > 0 }
                .distinct()
                .sorted()

            val values = ContentValues().apply {
                put(CalendarContract.Events.CALENDAR_ID, calendarId)
                put(CalendarContract.Events.TITLE, title)
                put(CalendarContract.Events.DTSTART, dtStart)
                // Android CalendarContract 规范：重复事件必须设 DURATION + RRULE 且 DTEND 置空；
                // 非重复事件设 DTEND 且 DURATION / RRULE 置空。
                if (isRecurring) {
                    putNull(CalendarContract.Events.DTEND)
                    put(CalendarContract.Events.DURATION, duration)
                    put(CalendarContract.Events.RRULE, rrule)
                } else {
                    put(CalendarContract.Events.DTEND, dtEnd)
                    putNull(CalendarContract.Events.DURATION)
                    putNull(CalendarContract.Events.RRULE)
                }
                put(CalendarContract.Events.ALL_DAY, if (allDay) 1 else 0)
                put(
                    CalendarContract.Events.EVENT_TIMEZONE,
                    if (allDay) "UTC" else TZ_SHANGHAI,
                )
                put(CalendarContract.Events.EVENT_LOCATION, location)
                put(CalendarContract.Events.DESCRIPTION, description)
                put(CalendarContract.Events.CUSTOM_APP_PACKAGE, context.packageName)
                put(CalendarContract.Events.CUSTOM_APP_URI, "$URI_PREFIX$uid")
                put(CalendarContract.Events.UID_2445, uid)
            }

            val existing = existingByUid.remove(uid)
            if (existing == null) {
                val uri = resolver.insert(CalendarContract.Events.CONTENT_URI, values)
                val newId = uri?.let { ContentUris.parseId(it) } ?: -1L
                if (newId > 0) {
                    replaceReminders(resolver, newId, reminders)
                    inserted++
                }
            } else {
                val changed = existing.title != title ||
                    existing.dtStart != dtStart ||
                    (!isRecurring && existing.dtEnd != dtEnd) ||
                    (isRecurring && existing.duration != duration) ||
                    existing.rrule != rrule ||
                    existing.allDay != allDay ||
                    existing.location != location ||
                    existing.description != description
                if (changed) {
                    val updateUri = ContentUris.withAppendedId(
                        CalendarContract.Events.CONTENT_URI,
                        existing.id,
                    )
                    resolver.update(updateUri, values, null, null)
                    replaceReminders(resolver, existing.id, reminders)
                    updated++
                }
            }
        }

        for (stale in existingByUid.values) {
            val deleteUri = ContentUris.withAppendedId(
                CalendarContract.Events.CONTENT_URI,
                stale.id,
            )
            deleted += resolver.delete(deleteUri, null, null)
        }

        if (inserted > 0 || updated > 0 || deleted > 0) {
            requestCalendarSyncNow(context, calendarId)
        }

        return mapOf(
            "inserted" to inserted,
            "updated" to updated,
            "deleted" to deleted,
        )
    }

    private fun replaceReminders(
        resolver: android.content.ContentResolver,
        eventId: Long,
        minutesList: List<Int>,
    ) {
        resolver.delete(
            CalendarContract.Reminders.CONTENT_URI,
            "${CalendarContract.Reminders.EVENT_ID} = ?",
            arrayOf(eventId.toString()),
        )
        for (minutes in minutesList) {
            val values = ContentValues().apply {
                put(CalendarContract.Reminders.EVENT_ID, eventId)
                put(CalendarContract.Reminders.MINUTES, minutes)
                put(
                    CalendarContract.Reminders.METHOD,
                    CalendarContract.Reminders.METHOD_ALERT,
                )
            }
            resolver.insert(CalendarContract.Reminders.CONTENT_URI, values)
        }
    }

    private fun clearLitangEvents(context: Context, calendarId: Long): Int {
        return context.contentResolver.delete(
            CalendarContract.Events.CONTENT_URI,
            "${CalendarContract.Events.CALENDAR_ID} = ? AND " +
                "${CalendarContract.Events.CUSTOM_APP_PACKAGE} = ? AND " +
                "${CalendarContract.Events.CUSTOM_APP_URI} LIKE ?",
            arrayOf(
                calendarId.toString(),
                context.packageName,
                "$URI_PREFIX%",
            ),
        )
    }
}
