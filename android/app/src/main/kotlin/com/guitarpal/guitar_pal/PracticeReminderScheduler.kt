package com.guitarpal.guitar_pal

import android.annotation.SuppressLint
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import org.json.JSONObject
import java.util.Calendar
import java.util.TimeZone

data class PracticeReminderSpec(
    val planId: String,
    val title: String,
    val sourceId: String,
    val startDay: Int,
    val endDay: Int,
    val weekdayMask: Int,
    val minuteOfDay: Int,
) {
    fun hasSameSchedule(other: PracticeReminderSpec?): Boolean =
        other != null && startDay == other.startDay && endDay == other.endDay &&
            weekdayMask == other.weekdayMask && minuteOfDay == other.minuteOfDay

    fun toJson(): String = JSONObject()
        .put("planId", planId)
        .put("title", title)
        .put("sourceId", sourceId)
        .put("startDay", startDay)
        .put("endDay", endDay)
        .put("weekdayMask", weekdayMask)
        .put("minuteOfDay", minuteOfDay)
        .toString()

    companion object {
        fun fromJson(value: String): PracticeReminderSpec? = try {
            fromValues(
                planId = JSONObject(value).getString("planId"),
                title = JSONObject(value).getString("title"),
                sourceId = JSONObject(value).getString("sourceId"),
                startDay = JSONObject(value).getInt("startDay"),
                endDay = JSONObject(value).getInt("endDay"),
                weekdayMask = JSONObject(value).getInt("weekdayMask"),
                minuteOfDay = JSONObject(value).getInt("minuteOfDay"),
            )
        } catch (_: Throwable) {
            null
        }

        fun fromMap(value: Map<*, *>): PracticeReminderSpec? = fromValues(
            planId = value["planId"] as? String,
            title = value["title"] as? String,
            sourceId = value["sourceId"] as? String,
            startDay = (value["startDay"] as? Number)?.toInt(),
            endDay = (value["endDay"] as? Number)?.toInt(),
            weekdayMask = (value["weekdayMask"] as? Number)?.toInt(),
            minuteOfDay = (value["minuteOfDay"] as? Number)?.toInt(),
        )

        private fun fromValues(
            planId: String?,
            title: String?,
            sourceId: String?,
            startDay: Int?,
            endDay: Int?,
            weekdayMask: Int?,
            minuteOfDay: Int?,
        ): PracticeReminderSpec? {
            if (planId.isNullOrBlank() || title.isNullOrBlank() || sourceId.isNullOrBlank()) {
                return null
            }
            if (startDay == null || endDay == null || endDay < startDay) return null
            if (weekdayMask == null || weekdayMask !in 1..0x7f) return null
            if (minuteOfDay == null || minuteOfDay !in 0 until 24 * 60) return null
            return PracticeReminderSpec(
                planId = planId,
                title = title,
                sourceId = sourceId,
                startDay = startDay,
                endDay = endDay,
                weekdayMask = weekdayMask,
                minuteOfDay = minuteOfDay,
            )
        }
    }
}

object PracticeReminderScheduler {
    private const val preferencesName = "practice_reminders"
    private const val preferencePrefix = "plan:"
    private const val triggerPrefix = "trigger:"
    private const val exactAlarmKey = "exact_alarms_allowed"
    private const val notificationChannelId = "practice_plan_reminders"
    private const val alarmAction = "com.guitarpal.guitar_pal.PRACTICE_REMINDER"

    fun initialize(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(
            NotificationChannel(
                notificationChannelId,
                "练习计划提醒",
                NotificationManager.IMPORTANCE_DEFAULT,
            ).apply {
                description = "在计划设定的练习日提醒开始练习"
            },
        )
    }

    fun synchronize(context: Context, values: List<Map<*, *>>) {
        val specs = values.mapNotNull(PracticeReminderSpec::fromMap)
            .associateBy(PracticeReminderSpec::planId)
        val previous = loadAll(context)
        val editor = preferences(context).edit()

        for ((planId, oldSpec) in previous) {
            if (planId !in specs) {
                cancel(context, oldSpec)
                editor.remove(preferenceKey(planId)).remove(triggerKey(planId))
            }
        }
        for (spec in specs.values) {
            editor.putString(preferenceKey(spec.planId), spec.toJson())
            if (!spec.hasSameSchedule(previous[spec.planId])) {
                editor.remove(triggerKey(spec.planId))
            }
        }
        editor.apply()
        scheduleAll(context, specs.values, keepPendingTimes = true)
    }

    fun cancelAll(context: Context) {
        loadAll(context).values.forEach { cancel(context, it) }
        preferences(context).edit().clear().apply()
    }

    fun rescheduleAll(context: Context, keepPendingTimes: Boolean = false) {
        initialize(context)
        scheduleAll(context, loadAll(context).values, keepPendingTimes)
    }

    private fun scheduleAll(
        context: Context,
        specs: Collection<PracticeReminderSpec>,
        keepPendingTimes: Boolean,
    ) {
        val preferences = preferences(context)
        val exact = canScheduleExactAlarms(context)
        val exactRevoked = !exact && preferences.getBoolean(exactAlarmKey, false)
        val now = System.currentTimeMillis()
        for (spec in specs) {
            val pendingAt = if (keepPendingTimes) pendingTriggerAt(context, spec.planId) else null
            // A due inexact alarm may still be waiting for Android. Keep an existing
            // one in place, but always recreate a missing alarm at a future time.
            if (shouldKeepDueAlarm(pendingAt, now, exactRevoked) &&
                findAlarm(context, spec) != null
            ) {
                continue
            }
            val triggerAt = pendingAt?.takeIf { it > now } ?: nextTriggerMillis(spec, now)
            schedule(context, spec, triggerAt, exact)
        }
        preferences.edit().putBoolean(exactAlarmKey, exact).apply()
    }

    fun deliver(context: Context, planId: String?, triggerAt: Long) {
        if (planId.isNullOrBlank()) return
        val spec = load(context, planId) ?: return
        val now = System.currentTimeMillis()
        if (triggerAt != pendingTriggerAt(context, planId) || triggerAt > now) return

        schedule(context, spec, nextTriggerMillis(spec, now), canScheduleExactAlarms(context))
        showNotification(context, spec)
    }

    fun canScheduleExactAlarms(context: Context): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.S || alarmManager(context).canScheduleExactAlarms()

    fun canPostNotifications(context: Context): Boolean =
        context.getSystemService(NotificationManager::class.java).areNotificationsEnabled() &&
            !isReminderChannelBlocked(context)

    fun notificationSettingsIntent(context: Context): Intent {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            if (context.getSystemService(NotificationManager::class.java).areNotificationsEnabled() &&
                isReminderChannelBlocked(context)
            ) {
                return Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
                    .putExtra(Settings.EXTRA_CHANNEL_ID, notificationChannelId)
            }
            return Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
        }
        return Intent(
            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
            Uri.fromParts("package", context.packageName, null),
        )
    }

    private fun isReminderChannelBlocked(context: Context): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            context.getSystemService(NotificationManager::class.java)
                .getNotificationChannel(notificationChannelId)?.importance ==
            NotificationManager.IMPORTANCE_NONE

    private fun schedule(
        context: Context,
        spec: PracticeReminderSpec,
        triggerAt: Long?,
        exact: Boolean,
    ) {
        val preferences = preferences(context)
        if (triggerAt == null) {
            cancel(context, spec)
            preferences.edit().remove(triggerKey(spec.planId)).apply()
            return
        }
        val manager = alarmManager(context)
        val alarm = PendingIntent.getBroadcast(
            context,
            0,
            alarmIntent(context, spec).putExtra("triggerAt", triggerAt),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        if (exact) {
            try {
                manager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, alarm)
                preferences.edit().putLong(triggerKey(spec.planId), triggerAt).apply()
                return
            } catch (_: SecurityException) {
                // Permission may have been revoked since it was checked.
            }
        }
        manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, alarm)
        preferences.edit().putLong(triggerKey(spec.planId), triggerAt).apply()
    }

    internal fun nextTriggerMillis(
        spec: PracticeReminderSpec,
        afterMillis: Long,
        timeZone: TimeZone = TimeZone.getDefault(),
    ): Long? {
        val cursor = Calendar.getInstance(timeZone).apply {
            timeInMillis = afterMillis
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }
        repeat(36_600) {
            val dayKey = cursor.get(Calendar.YEAR) * 10_000 +
                (cursor.get(Calendar.MONTH) + 1) * 100 +
                cursor.get(Calendar.DAY_OF_MONTH)
            if (dayKey > spec.endDay) return null
            val weekday = ((cursor.get(Calendar.DAY_OF_WEEK) + 5) % 7) + 1
            val selected = (spec.weekdayMask and (1 shl (weekday - 1))) != 0
            if (dayKey >= spec.startDay && selected) {
                val candidate = (cursor.clone() as Calendar).apply {
                    set(Calendar.HOUR_OF_DAY, spec.minuteOfDay / 60)
                    set(Calendar.MINUTE, spec.minuteOfDay % 60)
                }
                if (candidate.timeInMillis > afterMillis) return candidate.timeInMillis
            }
            cursor.add(Calendar.DAY_OF_MONTH, 1)
        }
        return null
    }

    internal fun shouldKeepDueAlarm(
        pendingAt: Long?,
        now: Long,
        exactRevoked: Boolean,
    ): Boolean = pendingAt != null && pendingAt <= now && !exactRevoked

    @SuppressLint("MissingPermission") // canPostNotifications checks the app and channel.
    private fun showNotification(context: Context, spec: PracticeReminderSpec) {
        initialize(context)
        if (!canPostNotifications(context)) return
        val launchIntent = context.packageManager
            .getLaunchIntentForPackage(context.packageName)
            ?.apply {
                addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                putExtra("practicePlanId", spec.planId)
            }
        val contentIntent = launchIntent?.let {
            PendingIntent.getActivity(
                context,
                spec.planId.hashCode(),
                it,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, notificationChannelId)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        val message = if (spec.sourceId == "daily") spec.title else "现在开始「${spec.title}」的练习"
        val notification = builder
            .setSmallIcon(android.R.drawable.ic_popup_reminder)
            .setContentTitle("练习时间到了")
            .setContentText(spec.title)
            .setStyle(Notification.BigTextStyle().bigText(message))
            .setAutoCancel(true)
            .setContentIntent(contentIntent)
            .build()
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.notify(spec.planId.hashCode(), notification)
    }

    private fun alarmIntent(context: Context, spec: PracticeReminderSpec): Intent =
        Intent(context, PracticeReminderReceiver::class.java).apply {
            action = alarmAction
            data = Uri.parse("guitarpal://practice-reminder/${Uri.encode(spec.planId)}")
            putExtra("planId", spec.planId)
        }

    private fun findAlarm(context: Context, spec: PracticeReminderSpec): PendingIntent? =
        PendingIntent.getBroadcast(
            context,
            0,
            alarmIntent(context, spec),
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE,
        )

    private fun cancel(context: Context, spec: PracticeReminderSpec) {
        val alarm = findAlarm(context, spec) ?: return
        alarmManager(context).cancel(alarm)
        alarm.cancel()
    }

    private fun alarmManager(context: Context): AlarmManager =
        context.getSystemService(AlarmManager::class.java)

    private fun pendingTriggerAt(context: Context, planId: String): Long? =
        preferences(context).getLong(triggerKey(planId), 0).takeIf { it > 0 }

    private fun loadAll(context: Context): Map<String, PracticeReminderSpec> {
        return preferences(context).all.mapNotNull { (key, raw) ->
            if (!key.startsWith(preferencePrefix) || raw !is String) return@mapNotNull null
            val spec = PracticeReminderSpec.fromJson(raw) ?: return@mapNotNull null
            spec.planId to spec
        }.toMap()
    }

    private fun load(context: Context, planId: String): PracticeReminderSpec? {
        val value = preferences(context).getString(preferenceKey(planId), null) ?: return null
        return PracticeReminderSpec.fromJson(value)
    }

    private fun preferences(context: Context) = context.getSharedPreferences(
        preferencesName,
        Context.MODE_PRIVATE,
    )

    private fun preferenceKey(planId: String) = "$preferencePrefix$planId"

    private fun triggerKey(planId: String) = "$triggerPrefix$planId"
}
