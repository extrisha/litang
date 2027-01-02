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
 * 按大类分组（`academic` 课表与考试 / `deadline` 作业 DDL）隔离同步与清理，
 * 通过备注云端稳定标记、`CUSTOM_APP_URI`、本地事件 ID 映射与历史特征兜底识别理堂事件，
 * 避免 Google/Gemini 云端编辑后丢失身份而重建重复日程，并保护外部改过的提醒与单次课程例外。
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

    private const val GROUP_ACADEMIC = "academic"
    private const val GROUP_DEADLINE = "deadline"
    private val MARKER_REGEX = Regex("""\[理堂同步·(课表|考试|DDL)\s+#([0-9a-fA-F]{8,16})\]""")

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
                    val group = call.argument<String>("group")?.trim().orEmpty()
                    val restoreMissing = call.argument<Boolean>("restoreMissing") ?: true
                    @Suppress("UNCHECKED_CAST")
                    val rawEvents = call.argument<List<Map<String, Any?>>>("events")
                    @Suppress("UNCHECKED_CAST")
                    val rawPrevSnapshots =
                        call.argument<Map<String, Map<String, Any?>>>("previousSnapshots")
                            ?: emptyMap()
                    if (calendarId == null || calendarId <= 0 || rawEvents == null) {
                        result.error("invalid_args", "缺少日历 ID 或日程数据", null)
                        return@setMethodCallHandler
                    }
                    executor.execute {
                        try {
                            val summary = syncEvents(
                                context = appContext,
                                calendarId = calendarId,
                                group = group.ifEmpty { null },
                                rawEvents = rawEvents,
                                previousSnapshots = rawPrevSnapshots,
                                restoreMissing = restoreMissing,
                            )
                            mainHandler.post { result.success(summary) }
                        } catch (e: Exception) {
                            Log.w(TAG, "同步系统日历失败", e)
                            mainHandler.post {
                                result.error("sync_failed", "同步系统日历失败，请重试", null)
                            }
                        }
                    }
                }

                "applyReminders" -> {
                    if (!hasCalendarPermissions(appContext)) {
                        result.error("permission_denied", "尚未授予系统日历权限", null)
                        return@setMethodCallHandler
                    }
                    val calendarId = call.argument<Number>("calendarId")?.toLong()
                    val group = call.argument<String>("group")?.trim().orEmpty()
                    @Suppress("UNCHECKED_CAST")
                    val rawTargets = call.argument<List<Map<String, Any?>>>("targets")
                    if (calendarId == null || calendarId <= 0 || rawTargets == null) {
                        result.error("invalid_args", "缺少日历 ID 或提醒目标数据", null)
                        return@setMethodCallHandler
                    }
                    executor.execute {
                        try {
                            val updatedCount = applyReminders(
                                context = appContext,
                                calendarId = calendarId,
                                group = group.ifEmpty { null },
                                targets = rawTargets,
                            )
                            mainHandler.post { result.success(updatedCount) }
                        } catch (e: Exception) {
                            Log.w(TAG, "更新已同步事件提醒失败", e)
                            mainHandler.post {
                                result.error("reminder_failed", "更新已同步事件提醒失败，请重试", null)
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
                    val group = call.argument<String>("group")?.trim().orEmpty()
                    val knownIds = (call.argument<List<*>>("knownEventIds") ?: emptyList<Any>())
                        .mapNotNull { (it as? Number)?.toLong() }
                        .filter { it > 0L }
                        .toSet()
                    val knownSyncIds = (call.argument<List<*>>("knownSyncIds") ?: emptyList<Any>())
                        .mapNotNull { (it as? String)?.trim() }
                        .filter { it.isNotEmpty() }
                        .toSet()
                    if (calendarId == null || calendarId <= 0) {
                        result.error("invalid_args", "缺少日历 ID", null)
                        return@setMethodCallHandler
                    }
                    executor.execute {
                        try {
                            val deleted = clearLitangEvents(
                                context = appContext,
                                calendarId = calendarId,
                                group = group.ifEmpty { null },
                                knownEventIds = knownIds,
                                knownSyncIds = knownSyncIds,
                            )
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

    private data class CalendarEventRow(
        val id: Long,
        val syncId: String,
        val customAppPackage: String,
        val customAppUri: String,
        val uid2445: String,
        val title: String,
        val dtStart: Long,
        val dtEnd: Long,
        val duration: String,
        val rrule: String,
        val allDay: Boolean,
        val location: String,
        val description: String,
        val isException: Boolean,
        val markerGroup: String?,
        val markerTag: String?,
    ) {
        fun legacyUid(packageName: String): String? {
            if (customAppPackage == packageName && customAppUri.startsWith(URI_PREFIX)) {
                return customAppUri.removePrefix(URI_PREFIX).trim().ifEmpty { null }
            }
            return null
        }

        fun detectedGroup(packageName: String): String? {
            if (markerGroup != null) return markerGroup
            val uid = legacyUid(packageName) ?: uid2445.takeIf { it.startsWith("litang-") }
            if (uid != null) return inferGroupFromUid(uid)
            return null
        }
    }

    private fun inferGroupFromUid(uid: String): String {
        return if (uid.startsWith("litang-ddl-")) GROUP_DEADLINE else GROUP_ACADEMIC
    }

    private fun parseMarker(description: String): Pair<String?, String?> {
        val m = MARKER_REGEX.find(description) ?: return Pair(null, null)
        val label = m.groupValues[1]
        val tag = m.groupValues[2].lowercase()
        val group = if (label == "DDL") GROUP_DEADLINE else GROUP_ACADEMIC
        return Pair(group, tag)
    }

    private fun buildMarkedDescription(baseDescription: String, marker: String): String {
        val cleanBase = baseDescription.trim()
        val cleanMarker = marker.trim()
        if (cleanMarker.isEmpty()) return cleanBase
        if (cleanBase.isEmpty()) return cleanMarker
        if (cleanBase.contains(cleanMarker)) return cleanBase
        return "$cleanBase\n\n$cleanMarker"
    }

    /**
     * 当理堂源备注本身发生变化时更新备注，保留用户在标记行前、正文间或标记行之后追加的个人笔记。
     */
    private fun mergeDescriptionPreservingUserNotes(
        existingDescription: String,
        previousBaseDescription: String,
        newBaseDescription: String,
        marker: String,
    ): String {
        val baseWithMarker = buildMarkedDescription(newBaseDescription, marker)
        val match = MARKER_REGEX.find(existingDescription)
        val beforeMarker = if (match != null) {
            existingDescription.substring(0, match.range.first).trim()
        } else {
            existingDescription.trim()
        }
        val afterMarker = if (match != null) {
            existingDescription.substring(match.range.last + 1).trim()
        } else {
            ""
        }
        val prevBase = previousBaseDescription.trim()
        val newBase = newBaseDescription.trim()
        val beforeNotes = when {
            beforeMarker.isEmpty() || beforeMarker == prevBase || beforeMarker == newBase -> ""
            prevBase.isEmpty() -> beforeMarker
            beforeMarker.contains(prevBase) -> beforeMarker.replaceFirst(prevBase, "").trim()
            else -> beforeMarker
        }
        val userNotes = listOf(beforeNotes, afterMarker)
            .filter { it.isNotEmpty() }
            .joinToString("\n")
        if (userNotes.isEmpty()) return baseWithMarker
        return "$baseWithMarker\n$userNotes"
    }

    /**
     * 认领旧版无云端标记的事件时，在不覆盖原有正文的前提下把简短标记追加到末尾。
     */
    private fun appendMarkerPreservingExisting(existingDescription: String, marker: String): String {
        val cleanMarker = marker.trim()
        if (cleanMarker.isEmpty()) return existingDescription
        if (MARKER_REGEX.containsMatchIn(existingDescription)) return existingDescription
        val trimmed = existingDescription.trimEnd()
        return if (trimmed.isEmpty()) cleanMarker else "$trimmed\n\n$cleanMarker"
    }

    private fun queryCalendarEvents(
        resolver: ContentResolver,
        calendarId: Long,
    ): List<CalendarEventRow> {
        val projection = arrayOf(
            CalendarContract.Events._ID,
            CalendarContract.Events._SYNC_ID,
            CalendarContract.Events.CUSTOM_APP_PACKAGE,
            CalendarContract.Events.CUSTOM_APP_URI,
            CalendarContract.Events.UID_2445,
            CalendarContract.Events.TITLE,
            CalendarContract.Events.DTSTART,
            CalendarContract.Events.DTEND,
            CalendarContract.Events.DURATION,
            CalendarContract.Events.RRULE,
            CalendarContract.Events.ALL_DAY,
            CalendarContract.Events.EVENT_LOCATION,
            CalendarContract.Events.DESCRIPTION,
            CalendarContract.Events.ORIGINAL_ID,
            CalendarContract.Events.ORIGINAL_SYNC_ID,
        )
        val selection =
            "${CalendarContract.Events.CALENDAR_ID} = ? AND ${CalendarContract.Events.DELETED} = 0"
        val selectionArgs = arrayOf(calendarId.toString())

        val rows = mutableListOf<CalendarEventRow>()
        resolver.query(
            CalendarContract.Events.CONTENT_URI,
            projection,
            selection,
            selectionArgs,
            null,
        )?.use { cursor ->
            val idIdx = cursor.getColumnIndex(CalendarContract.Events._ID)
            val syncIdIdx = cursor.getColumnIndex(CalendarContract.Events._SYNC_ID)
            val pkgIdx = cursor.getColumnIndex(CalendarContract.Events.CUSTOM_APP_PACKAGE)
            val uriIdx = cursor.getColumnIndex(CalendarContract.Events.CUSTOM_APP_URI)
            val uid2445Idx = cursor.getColumnIndex(CalendarContract.Events.UID_2445)
            val titleIdx = cursor.getColumnIndex(CalendarContract.Events.TITLE)
            val startIdx = cursor.getColumnIndex(CalendarContract.Events.DTSTART)
            val endIdx = cursor.getColumnIndex(CalendarContract.Events.DTEND)
            val durationIdx = cursor.getColumnIndex(CalendarContract.Events.DURATION)
            val rruleIdx = cursor.getColumnIndex(CalendarContract.Events.RRULE)
            val allDayIdx = cursor.getColumnIndex(CalendarContract.Events.ALL_DAY)
            val locIdx = cursor.getColumnIndex(CalendarContract.Events.EVENT_LOCATION)
            val descIdx = cursor.getColumnIndex(CalendarContract.Events.DESCRIPTION)
            val origIdIdx = cursor.getColumnIndex(CalendarContract.Events.ORIGINAL_ID)
            val origSyncIdIdx = cursor.getColumnIndex(CalendarContract.Events.ORIGINAL_SYNC_ID)

            while (cursor.moveToNext()) {
                val description = if (descIdx >= 0) cursor.getString(descIdx).orEmpty() else ""
                val (markerGroup, markerTag) = parseMarker(description)
                val hasOrigId = origIdIdx >= 0 && !cursor.isNull(origIdIdx) && cursor.getLong(origIdIdx) > 0L
                val hasOrigSyncId = origSyncIdIdx >= 0 && !cursor.getString(origSyncIdIdx).isNullOrBlank()
                rows.add(
                    CalendarEventRow(
                        id = cursor.getLong(idIdx),
                        syncId = if (syncIdIdx >= 0) cursor.getString(syncIdIdx)?.trim().orEmpty() else "",
                        customAppPackage = if (pkgIdx >= 0) cursor.getString(pkgIdx).orEmpty() else "",
                        customAppUri = if (uriIdx >= 0) cursor.getString(uriIdx).orEmpty() else "",
                        uid2445 = if (uid2445Idx >= 0) cursor.getString(uid2445Idx)?.trim().orEmpty() else "",
                        title = if (titleIdx >= 0) cursor.getString(titleIdx).orEmpty() else "",
                        dtStart = if (startIdx >= 0 && !cursor.isNull(startIdx)) cursor.getLong(startIdx) else 0L,
                        dtEnd = if (endIdx >= 0 && !cursor.isNull(endIdx)) cursor.getLong(endIdx) else 0L,
                        duration = if (durationIdx >= 0) cursor.getString(durationIdx).orEmpty() else "",
                        rrule = if (rruleIdx >= 0) cursor.getString(rruleIdx)?.trim().orEmpty() else "",
                        allDay = allDayIdx >= 0 && cursor.getInt(allDayIdx) == 1,
                        location = if (locIdx >= 0) cursor.getString(locIdx).orEmpty() else "",
                        description = description,
                        isException = hasOrigId || hasOrigSyncId,
                        markerGroup = markerGroup,
                        markerTag = markerTag,
                    ),
                )
            }
        }
        return rows
    }

    private fun buildFallbackSignature(
        title: String,
        dtStart: Long,
        allDay: Boolean,
        rrule: String,
    ): String {
        val normTitle = title.trim().lowercase()
        val normRrule = rrule.trim().uppercase()
        return "$normTitle|$dtStart|${if (allDay) 1 else 0}|$normRrule"
    }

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
        group: String?,
        rawEvents: List<Map<String, Any?>>,
        previousSnapshots: Map<String, Map<String, Any?>>,
        restoreMissing: Boolean,
    ): Map<String, Any> {
        val resolver = context.contentResolver
        val packageName = context.packageName
        // 仅在主事件 / 独立事件上做同步匹配，绝不破坏用户在 Gemini/日历里对单次重复课的例外修改。
        val allMasterRows = queryCalendarEvents(resolver, calendarId).filterNot { it.isException }

        val byId = mutableMapOf<Long, CalendarEventRow>()
        val bySyncId = mutableMapOf<String, CalendarEventRow>()
        val byLegacyUid = mutableMapOf<String, CalendarEventRow>()
        val byMarkerTag = mutableMapOf<String, CalendarEventRow>()
        val byUid2445 = mutableMapOf<String, CalendarEventRow>()
        val bySignature = mutableMapOf<String, MutableList<CalendarEventRow>>()

        val groupKnownIds = mutableSetOf<Long>()
        val groupKnownSyncIds = mutableSetOf<String>()
        for (snap in previousSnapshots.values) {
            val eid = (snap["eventId"] as? Number)?.toLong()
            if (eid != null && eid > 0L) groupKnownIds.add(eid)
            val sid = (snap["syncId"] as? String)?.trim().orEmpty()
            if (sid.isNotEmpty()) groupKnownSyncIds.add(sid)
        }

        // 记录当前分组归属的所有现存理堂事件，用于末尾清理过期/已取消/已完成项
        val managedInGroupById = mutableMapOf<Long, CalendarEventRow>()

        for (row in allMasterRows) {
            byId[row.id] = row
            if (row.syncId.isNotEmpty()) bySyncId[row.syncId] = row
            val legacyUid = row.legacyUid(packageName)
            if (legacyUid != null) byLegacyUid[legacyUid] = row
            if (row.markerTag != null) byMarkerTag[row.markerTag] = row
            if (row.uid2445.isNotEmpty()) byUid2445[row.uid2445] = row

            val sig = buildFallbackSignature(row.title, row.dtStart, row.allDay, row.rrule)
            bySignature.getOrPut(sig) { mutableListOf() }.add(row)

            val detectedGroup = row.detectedGroup(packageName)
            val belongsToGroup = if (group == null) {
                detectedGroup != null || row.id in groupKnownIds || (row.syncId.isNotEmpty() && row.syncId in groupKnownSyncIds)
            } else {
                detectedGroup == group ||
                    (detectedGroup == null && (row.id in groupKnownIds || (row.syncId.isNotEmpty() && row.syncId in groupKnownSyncIds)))
            }
            if (belongsToGroup) {
                managedInGroupById[row.id] = row
            }
        }

        val claimedIds = mutableSetOf<Long>()
        val matchedRecords = mutableMapOf<String, Map<String, Any>>()
        val skippedDeletedUids = mutableListOf<String>()
        var inserted = 0
        var updated = 0
        var deleted = 0
        var skippedDeleted = 0

        fun findExisting(
            uid: String,
            syncTag: String,
            title: String,
            dtStart: Long,
            allDay: Boolean,
            rrule: String,
            prevSnap: Map<String, Any?>?,
        ): CalendarEventRow? {
            fun takeIfFree(row: CalendarEventRow?): CalendarEventRow? {
                if (row == null || row.id in claimedIds) return null
                // 避免跨大类误认领
                val rowGroup = row.detectedGroup(packageName)
                if (group != null && rowGroup != null && rowGroup != group) return null
                return row
            }

            // 1. 备注里的云端稳定标记（Google/Gemini 编辑后永不丢）
            if (syncTag.isNotEmpty()) {
                takeIfFree(byMarkerTag[syncTag.lowercase()])?.let { return it }
            }
            // 2. Android 本地 CUSTOM_APP_URI（兼容旧版事件）
            takeIfFree(byLegacyUid[uid])?.let { return it }
            // 3. 本地记录的 _ID / _SYNC_ID
            if (prevSnap != null) {
                val knownId = (prevSnap["eventId"] as? Number)?.toLong()
                if (knownId != null && knownId > 0L) {
                    takeIfFree(byId[knownId])?.let { return it }
                }
                val knownSyncId = (prevSnap["syncId"] as? String)?.trim().orEmpty()
                if (knownSyncId.isNotEmpty()) {
                    takeIfFree(bySyncId[knownSyncId])?.let { return it }
                }
            }
            // 4. UID_2445
            takeIfFree(byUid2445[uid])?.let { return it }
            // 5. 历史无标记事件特征兜底（仅对尚未带其它理堂标记的事件生效，防止升级首同步或旧事件在 Gemini 改过后被重建双份）
            val sig = buildFallbackSignature(title, dtStart, allDay, rrule)
            val candidates = bySignature[sig]
            if (candidates != null) {
                for (cand in candidates) {
                    if (cand.id in claimedIds) continue
                    if (cand.markerTag != null && cand.markerTag != syncTag.lowercase()) continue
                    val candGroup = cand.detectedGroup(packageName)
                    if (group != null && candGroup != null && candGroup != group) continue
                    return cand
                }
            }
            return null
        }

        for (item in rawEvents) {
            val uid = (item["uid"] as? String)?.trim().orEmpty()
            val title = (item["title"] as? String)?.trim().orEmpty()
            val rawStart = (item["startMillis"] as? Number)?.toLong() ?: continue
            val rawEnd = (item["endMillis"] as? Number)?.toLong() ?: continue
            if (uid.isEmpty() || title.isEmpty()) continue
            val syncTag = (item["syncTag"] as? String)?.trim().orEmpty()
            val syncMarker = (item["syncMarker"] as? String)?.trim().orEmpty()
            val allDay = item["allDay"] == true
            val dtStart = if (allDay) toUtcMidnightMillis(rawStart) else rawStart
            val dtEnd = if (allDay) {
                val candidate = toUtcMidnightMillis(rawEnd)
                if (candidate > dtStart) candidate else dtStart + 86_400_000L
            } else {
                if (rawEnd > dtStart) rawEnd else dtStart + 1_800_000L
            }
            val location = (item["location"] as? String)?.trim().orEmpty()
            val baseDescription = (item["description"] as? String)?.trim().orEmpty()
            val rrule = (item["rrule"] as? String)?.trim().orEmpty()
            val isRecurring = rrule.isNotEmpty()
            val duration = if (isRecurring) buildRfcDuration(dtStart, dtEnd, allDay) else ""
            val useDefaultReminder = item["useCalendarDefaultReminder"] == true
            val reminders = if (useDefaultReminder) {
                emptyList()
            } else {
                ((item["reminderMinutes"] as? List<*>) ?: emptyList<Any>())
                    .mapNotNull { (it as? Number)?.toInt() }
                    .filter { it > 0 }
                    .distinct()
                    .sorted()
            }

            val prevSnap = previousSnapshots[uid]
            val existing = findExisting(
                uid = uid,
                syncTag = syncTag,
                title = title,
                dtStart = dtStart,
                allDay = allDay,
                rrule = rrule,
                prevSnap = prevSnap,
            )

            if (existing == null) {
                // 静默同步时：若此前已同步过该 UID，如今在日历中消失，尊重用户在 Google/Gemini 中的手动删除
                if (!restoreMissing && prevSnap != null) {
                    skippedDeleted++
                    skippedDeletedUids.add(uid)
                    continue
                }

                val values = ContentValues().apply {
                    put(CalendarContract.Events.CALENDAR_ID, calendarId)
                    put(CalendarContract.Events.TITLE, title)
                    put(CalendarContract.Events.DTSTART, dtStart)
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
                    put(
                        CalendarContract.Events.DESCRIPTION,
                        buildMarkedDescription(baseDescription, syncMarker),
                    )
                    put(CalendarContract.Events.CUSTOM_APP_PACKAGE, packageName)
                    put(CalendarContract.Events.CUSTOM_APP_URI, "$URI_PREFIX$uid")
                    put(CalendarContract.Events.UID_2445, uid)
                }

                val uri = resolver.insert(CalendarContract.Events.CONTENT_URI, values)
                val newId = uri?.let { ContentUris.parseId(it) } ?: -1L
                if (newId > 0) {
                    if (useDefaultReminder || reminders.isNotEmpty()) {
                        replaceReminders(
                            resolver = resolver,
                            eventId = newId,
                            minutesList = reminders,
                            useCalendarDefault = useDefaultReminder,
                        )
                    }
                    inserted++
                    claimedIds.add(newId)
                    matchedRecords[uid] = mapOf(
                        "eventId" to newId,
                        "syncId" to "",
                    )
                }
            } else {
                claimedIds.add(existing.id)
                managedInGroupById.remove(existing.id)
                matchedRecords[uid] = mapOf(
                    "eventId" to existing.id,
                    "syncId" to existing.syncId,
                )

                val patchValues = ContentValues()
                if (prevSnap != null) {
                    // 源数据字段级 diff：只更新理堂数据源真正变动的字段，绝不覆盖外部修改和提醒
                    val prevTitle = (prevSnap["title"] as? String)?.trim().orEmpty()
                    val prevRawStart = (prevSnap["startMillis"] as? Number)?.toLong()
                    val prevRawEnd = (prevSnap["endMillis"] as? Number)?.toLong()
                    val prevAllDay = prevSnap["allDay"] == true
                    val prevLocation = (prevSnap["location"] as? String)?.trim().orEmpty()
                    val prevDescription = (prevSnap["description"] as? String)?.trim().orEmpty()
                    val prevRrule = (prevSnap["rrule"] as? String)?.trim().orEmpty()

                    if (prevTitle != title) {
                        patchValues.put(CalendarContract.Events.TITLE, title)
                    }
                    val timeChanged = prevRawStart != rawStart ||
                        prevRawEnd != rawEnd ||
                        prevAllDay != allDay ||
                        prevRrule != rrule
                    if (timeChanged) {
                        patchValues.put(CalendarContract.Events.DTSTART, dtStart)
                        if (isRecurring) {
                            patchValues.putNull(CalendarContract.Events.DTEND)
                            patchValues.put(CalendarContract.Events.DURATION, duration)
                            patchValues.put(CalendarContract.Events.RRULE, rrule)
                        } else {
                            patchValues.put(CalendarContract.Events.DTEND, dtEnd)
                            patchValues.putNull(CalendarContract.Events.DURATION)
                            patchValues.putNull(CalendarContract.Events.RRULE)
                        }
                        patchValues.put(CalendarContract.Events.ALL_DAY, if (allDay) 1 else 0)
                        patchValues.put(
                            CalendarContract.Events.EVENT_TIMEZONE,
                            if (allDay) "UTC" else TZ_SHANGHAI,
                        )
                    }
                    if (prevLocation != location) {
                        patchValues.put(CalendarContract.Events.EVENT_LOCATION, location)
                    }
                    if (prevDescription != baseDescription) {
                        patchValues.put(
                            CalendarContract.Events.DESCRIPTION,
                            mergeDescriptionPreservingUserNotes(
                                existingDescription = existing.description,
                                previousBaseDescription = prevDescription,
                                newBaseDescription = baseDescription,
                                marker = syncMarker,
                            ),
                        )
                    } else if (existing.markerTag == null && syncMarker.isNotEmpty()) {
                        // 仅补打云端识别标记，不覆盖外部备注正文
                        patchValues.put(
                            CalendarContract.Events.DESCRIPTION,
                            appendMarkerPreservingExisting(existing.description, syncMarker),
                        )
                    }
                } else {
                    // 升级后首次认领旧版无快照事件：仅补充云端识别标记，绝不覆盖用户已在 Gemini 修改过的提醒或字段
                    if (existing.markerTag == null && syncMarker.isNotEmpty()) {
                        patchValues.put(
                            CalendarContract.Events.DESCRIPTION,
                            appendMarkerPreservingExisting(existing.description, syncMarker),
                        )
                    }
                }

                if (patchValues.size() > 0) {
                    val updateUri = ContentUris.withAppendedId(
                        CalendarContract.Events.CONTENT_URI,
                        existing.id,
                    )
                    resolver.update(updateUri, patchValues, null, null)
                    updated++
                }
            }
        }

        // 仅清理当前分组内已经不在本次源数据里的过期/已取消/已完成事件
        for (stale in managedInGroupById.values) {
            if (stale.id in claimedIds) continue
            val deleteUri = ContentUris.withAppendedId(
                CalendarContract.Events.CONTENT_URI,
                stale.id,
            )
            try {
                deleted += resolver.delete(deleteUri, null, null)
            } catch (e: Exception) {
                Log.w(TAG, "删除过期日程失败 (id=${stale.id}): ${e.message}")
            }
        }

        if (inserted > 0 || updated > 0 || deleted > 0) {
            requestCalendarSyncNow(context, calendarId)
        }

        return mapOf(
            "inserted" to inserted,
            "updated" to updated,
            "deleted" to deleted,
            "skippedDeleted" to skippedDeleted,
            "skippedDeletedUids" to skippedDeletedUids,
            "matchedRecords" to matchedRecords,
        )
    }

    private fun applyReminders(
        context: Context,
        calendarId: Long,
        group: String?,
        targets: List<Map<String, Any?>>,
    ): Int {
        val resolver = context.contentResolver
        val packageName = context.packageName
        val allMasterRows = queryCalendarEvents(resolver, calendarId).filterNot { it.isException }

        val byId = mutableMapOf<Long, CalendarEventRow>()
        val bySyncId = mutableMapOf<String, CalendarEventRow>()
        val byLegacyUid = mutableMapOf<String, CalendarEventRow>()
        val byMarkerTag = mutableMapOf<String, CalendarEventRow>()
        val byUid2445 = mutableMapOf<String, CalendarEventRow>()

        for (row in allMasterRows) {
            val detectedGroup = row.detectedGroup(packageName)
            if (group != null && detectedGroup != null && detectedGroup != group) continue
            byId[row.id] = row
            if (row.syncId.isNotEmpty()) bySyncId[row.syncId] = row
            row.legacyUid(packageName)?.let { byLegacyUid[it] = row }
            row.markerTag?.let { byMarkerTag[it] = row }
            if (row.uid2445.isNotEmpty()) byUid2445[row.uid2445] = row
        }

        var updatedCount = 0
        val touchedIds = mutableSetOf<Long>()
        for (target in targets) {
            val uid = (target["uid"] as? String)?.trim().orEmpty()
            val syncTag = (target["syncTag"] as? String)?.trim().orEmpty()
            val knownId = (target["knownEventId"] as? Number)?.toLong()
            val knownSyncId = (target["knownSyncId"] as? String)?.trim().orEmpty()
            val useDefault = target["useCalendarDefaultReminder"] == true
            val reminders = if (useDefault) {
                emptyList()
            } else {
                ((target["reminderMinutes"] as? List<*>) ?: emptyList<Any>())
                    .mapNotNull { (it as? Number)?.toInt() }
                    .filter { it > 0 }
                    .distinct()
                    .sorted()
            }

            val row = (syncTag.takeIf { it.isNotEmpty() }?.let { byMarkerTag[it.lowercase()] })
                ?: byLegacyUid[uid]
                ?: (knownId?.takeIf { it > 0L }?.let { byId[it] })
                ?: (knownSyncId.takeIf { it.isNotEmpty() }?.let { bySyncId[it] })
                ?: byUid2445[uid]
                ?: continue

            if (!touchedIds.add(row.id)) continue
            replaceReminders(
                resolver = resolver,
                eventId = row.id,
                minutesList = reminders,
                useCalendarDefault = useDefault,
            )
            updatedCount++
        }

        if (updatedCount > 0) {
            requestCalendarSyncNow(context, calendarId)
        }
        return updatedCount
    }

    private fun replaceReminders(
        resolver: ContentResolver,
        eventId: Long,
        minutesList: List<Int>,
        useCalendarDefault: Boolean = false,
    ) {
        resolver.delete(
            CalendarContract.Reminders.CONTENT_URI,
            "${CalendarContract.Reminders.EVENT_ID} = ?",
            arrayOf(eventId.toString()),
        )
        if (useCalendarDefault) {
            val values = ContentValues().apply {
                put(CalendarContract.Reminders.EVENT_ID, eventId)
                put(
                    CalendarContract.Reminders.MINUTES,
                    CalendarContract.Reminders.MINUTES_DEFAULT,
                )
                put(
                    CalendarContract.Reminders.METHOD,
                    CalendarContract.Reminders.METHOD_DEFAULT,
                )
            }
            resolver.insert(CalendarContract.Reminders.CONTENT_URI, values)
            return
        }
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

    private fun clearLitangEvents(
        context: Context,
        calendarId: Long,
        group: String?,
        knownEventIds: Set<Long>,
        knownSyncIds: Set<String>,
    ): Int {
        val resolver = context.contentResolver
        val packageName = context.packageName
        val rows = queryCalendarEvents(resolver, calendarId)

        var deleted = 0
        for (row in rows) {
            val detectedGroup = row.detectedGroup(packageName)
            val matched = if (group == null) {
                detectedGroup != null ||
                    row.id in knownEventIds ||
                    (row.syncId.isNotEmpty() && row.syncId in knownSyncIds)
            } else {
                detectedGroup == group ||
                    (detectedGroup == null && (row.id in knownEventIds || (row.syncId.isNotEmpty() && row.syncId in knownSyncIds)))
            }
            if (!matched) continue
            val deleteUri = ContentUris.withAppendedId(
                CalendarContract.Events.CONTENT_URI,
                row.id,
            )
            try {
                deleted += resolver.delete(deleteUri, null, null)
            } catch (e: Exception) {
                Log.w(TAG, "清理日程失败 (id=${row.id}): ${e.message}")
            }
        }

        if (deleted > 0) {
            requestCalendarSyncNow(context, calendarId)
        }
        return deleted
    }
}
