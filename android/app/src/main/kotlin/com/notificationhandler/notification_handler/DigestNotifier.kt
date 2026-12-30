package com.notificationhandler.notification_handler

import android.Manifest
import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.text.format.DateFormat
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import java.util.Date

/**
 * Posts the twice-daily customizable Catch-up Summary notification (notification 7001)
 * and the Sunday 9:00 AM Weekly Insights Summary notification (notification 7002),
 * keeping one-shot inexact alarms for the next scheduled slot of each.
 */
object DigestNotifier {
    const val EXTRA_EVENT_IDS = "digest_event_ids"
    const val EXTRA_EVENT_REVISIONS = "digest_event_revisions"
    const val EXTRA_EVENT_WINDOWS = "digest_event_windows"
    private const val TAG = "DigestNotifier"
    const val CHANNEL_ID = "catch_up_digest"
    const val INSIGHTS_CHANNEL_ID = "weekly_insights"
    const val NOTIFICATION_ID = 7001
    const val INSIGHTS_NOTIFICATION_ID = 7002

    const val ACTION_OPEN_DIGEST = "com.notificationhandler.action.OPEN_DIGEST"
    const val ACTION_DIGEST_ALARM = "com.notificationhandler.action.DIGEST_ALARM"
    const val ACTION_DIGEST_DISMISSED = "com.notificationhandler.action.DIGEST_DISMISSED"
    const val ACTION_WEEKLY_INSIGHTS_ALARM = "com.notificationhandler.action.WEEKLY_INSIGHTS_ALARM"
    const val ACTION_OPEN_INSIGHTS = "com.notificationhandler.action.OPEN_INSIGHTS"
    const val EXTRA_WINDOW_IDS = "window_ids"

    private const val PREFS = "notiflow_digest"
    private const val KEY_ENABLED = "digest_notifications_enabled"
    private const val KEY_MORNING_MINUTES = "digest_morning_minutes"
    private const val KEY_EVENING_MINUTES = "digest_evening_minutes"
    private const val KEY_LAST_POSTED_SLOT_ID = "last_posted_digest_slot_id"
    private const val KEY_DAILY_RETRY_SLOT_ID = "daily_digest_retry_slot_id"
    private const val KEY_DAILY_RETRY_COUNT = "daily_digest_retry_count"
    private const val KEY_WEEKLY_INSIGHTS_ENABLED = "weekly_insights_notifications_enabled"
    private const val KEY_LAST_POSTED_INSIGHTS_WEEK_ID = "last_posted_insights_week_id"
    private const val KEY_WEEKLY_RETRY_ID = "weekly_insights_retry_week_id"
    private const val KEY_WEEKLY_RETRY_COUNT = "weekly_insights_retry_count"
    private const val KEY_ONLY_IF_IMPORTANT = "digest_only_if_important"

    private const val REQUEST_OPEN_DIGEST = 0
    private const val REQUEST_DISMISS_DIGEST = 1
    private const val REQUEST_DAILY_ALARM = 2
    private const val REQUEST_WEEKLY_ALARM = 3
    private const val REQUEST_OPEN_INSIGHTS = 4

    private val lock = Any()

    fun isEnabled(context: Context): Boolean =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getBoolean(KEY_ENABLED, true)

    fun setEnabled(context: Context, enabled: Boolean) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putBoolean(KEY_ENABLED, enabled)
            .apply()
        if (!enabled) NotificationManagerCompat.from(context).cancel(NOTIFICATION_ID)
        rescheduleDailyDigest(context)
    }

    fun getMorningMinutes(context: Context): Int {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val morning = prefs.getInt(KEY_MORNING_MINUTES, DigestPlanner.DEFAULT_MORNING_MINUTES)
        val evening = prefs.getInt(KEY_EVENING_MINUTES, DigestPlanner.DEFAULT_EVENING_MINUTES)
        return if (DigestPlanner.areValidDailyTimes(morning, evening)) morning else DigestPlanner.DEFAULT_MORNING_MINUTES
    }

    fun getEveningMinutes(context: Context): Int {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val morning = prefs.getInt(KEY_MORNING_MINUTES, DigestPlanner.DEFAULT_MORNING_MINUTES)
        val evening = prefs.getInt(KEY_EVENING_MINUTES, DigestPlanner.DEFAULT_EVENING_MINUTES)
        return if (DigestPlanner.areValidDailyTimes(morning, evening)) evening else DigestPlanner.DEFAULT_EVENING_MINUTES
    }

    fun setDigestTimes(context: Context, morningMinutes: Int, eveningMinutes: Int) {
        require(DigestPlanner.areValidDailyTimes(morningMinutes, eveningMinutes)) {
            "Digest times must be valid minutes of day at least ${DigestPlanner.MIN_SLOT_GAP_MINUTES} minutes apart"
        }
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putInt(KEY_MORNING_MINUTES, morningMinutes)
            .putInt(KEY_EVENING_MINUTES, eveningMinutes)
            .apply()
        rescheduleDailyDigest(context)
    }

    fun isWeeklyInsightsEnabled(context: Context): Boolean =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getBoolean(KEY_WEEKLY_INSIGHTS_ENABLED, true)

    fun setWeeklyInsightsEnabled(context: Context, enabled: Boolean) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putBoolean(KEY_WEEKLY_INSIGHTS_ENABLED, enabled)
            .apply()
        if (!enabled) NotificationManagerCompat.from(context).cancel(INSIGHTS_NOTIFICATION_ID)
        rescheduleWeeklyInsights(context)
    }

    fun reset(context: Context) {
        synchronized(lock) {
            check(
                context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                    .remove(KEY_ENABLED)
                    .remove(KEY_MORNING_MINUTES)
                    .remove(KEY_EVENING_MINUTES)
                    .remove(KEY_LAST_POSTED_SLOT_ID)
                    .remove(KEY_DAILY_RETRY_SLOT_ID)
                    .remove(KEY_DAILY_RETRY_COUNT)
                    .remove(KEY_WEEKLY_INSIGHTS_ENABLED)
                    .remove(KEY_LAST_POSTED_INSIGHTS_WEEK_ID)
                    .remove(KEY_WEEKLY_RETRY_ID)
                    .remove(KEY_WEEKLY_RETRY_COUNT)
                    .remove(KEY_ONLY_IF_IMPORTANT)
                    .commit()
            ) { "Could not reset digest settings" }
            val nm = NotificationManagerCompat.from(context)
            nm.cancel(NOTIFICATION_ID)
            nm.cancel(INSIGHTS_NOTIFICATION_ID)
            try {
                val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
                alarmManager.cancel(alarmIntent(context))
                alarmManager.cancel(weeklyInsightsAlarmIntent(context))
            } catch (e: Exception) {
                Log.w(TAG, "Could not cancel digest alarms during reset", e)
            }
        }
    }

    fun canPostNotifications(context: Context): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) return false
        return NotificationManagerCompat.from(context).areNotificationsEnabled()
    }

    /** Backwards-compatible entrypoint that reschedules both daily digest and weekly insights alarms. */
    fun reschedule(context: Context, @Suppress("UNUSED_PARAMETER") earliestAtMs: Long? = null) {
        rescheduleAll(context)
    }

    fun rescheduleAll(context: Context) {
        rescheduleDailyDigest(context)
        rescheduleWeeklyInsights(context)
    }

    fun rescheduleDailyDigest(context: Context, checkDue: Boolean = true) {
        synchronized(lock) {
            try {
                val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
                val pending = alarmIntent(context)
                if (!isEnabled(context)) {
                    alarmManager.cancel(pending)
                    return
                }
                val now = System.currentTimeMillis()
                val morning = getMorningMinutes(context)
                val evening = getEveningMinutes(context)
                if (checkDue) {
                    val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                    val lastPostedSlotId = prefs.getString(KEY_LAST_POSTED_SLOT_ID, null)
                    if (DigestPlanner.hasOverdueDailySlot(now, morning, evening, lastPostedSlotId)) {
                        postScheduledDailyDigest(context)
                        return
                    }
                }
                val atMs = DigestPlanner.nextDailySlotAlarmMs(now, morning, evening)
                scheduleInexactAlarm(alarmManager, atMs, pending)
            } catch (e: Exception) {
                Log.w(TAG, "Could not schedule the daily digest alarm", e)
            }
        }
    }

    fun rescheduleWeeklyInsights(context: Context, checkDue: Boolean = true) {
        synchronized(lock) {
            try {
                val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
                val pending = weeklyInsightsAlarmIntent(context)
                val db = NotiflowDatabase.getInstance(context)
                if (!isWeeklyInsightsEnabled(context) || !db.isInsightsCollectionEnabled()) {
                    alarmManager.cancel(pending)
                    return
                }
                val now = System.currentTimeMillis()
                if (checkDue) {
                    val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                    val lastPostedWeekId = prefs.getString(KEY_LAST_POSTED_INSIGHTS_WEEK_ID, null)
                    if (DigestPlanner.hasOverdueWeeklySlot(now, lastPostedWeekId)) {
                        postScheduledWeeklyInsights(context)
                        return
                    }
                }
                val atMs = DigestPlanner.nextWeeklyInsightsAlarmMs(now)
                scheduleInexactAlarm(alarmManager, atMs, pending)
            } catch (e: Exception) {
                Log.w(TAG, "Could not schedule the weekly insights alarm", e)
            }
        }
    }

    private fun scheduleInexactAlarm(alarmManager: AlarmManager, atMs: Long, pending: PendingIntent) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, atMs, pending)
        } else {
            alarmManager.set(AlarmManager.RTC_WAKEUP, atMs, pending)
        }
    }

    fun postDueIfScheduled(context: Context) {
        postScheduledDailyDigest(context)
        postScheduledWeeklyInsights(context)
    }

    fun postScheduledDailyDigest(context: Context) {
        synchronized(lock) {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            var activeSlotId: String? = null
            try {
                val db = NotiflowDatabase.getInstance(context)
                val now = System.currentTimeMillis()
                expireStaleHeld(db, now)

                val slot = DigestPlanner.mostRecentCompletedDailySlot(
                    now,
                    getMorningMinutes(context),
                    getEveningMinutes(context)
                )
                val lastPostedSlotId = prefs.getString(KEY_LAST_POSTED_SLOT_ID, null)
                if (!DigestPlanner.shouldPostDailySlot(slot, now, lastPostedSlotId)) return
                activeSlotId = slot.slotId

                val windows = db.getUnreviewedEndedWindowsInRange(slot.windowStartMs, slot.windowEndMs, now)
                if (windows.isEmpty()) {
                    recordDailySlotCompleted(prefs, slot.slotId)
                    return
                }

                val ids = windows.map { it.id }
                if (!isEnabled(context) || !canPostNotifications(context)) {
                    db.markDigestPosted(ids, NotiflowDatabase.DIGEST_SKIPPED)
                    recordDailySlotCompleted(prefs, slot.slotId)
                    NativeScheduleStore.onActivityUpdatedListener?.invoke()
                    return
                }

                if (showDailySummary(context, windows, slot)) {
                    db.markDigestPosted(ids, NotiflowDatabase.DIGEST_SHOWN)
                    recordDailySlotCompleted(prefs, slot.slotId)
                    NativeScheduleStore.onActivityUpdatedListener?.invoke()
                } else {
                    recordDailySlotFailure(prefs, slot.slotId)
                }
            } catch (e: Exception) {
                Log.w(TAG, "Could not post the scheduled catch-up digest", e)
                activeSlotId?.let { recordDailySlotFailure(prefs, it) }
            } finally {
                rescheduleDailyDigest(context, checkDue = false)
            }
        }
    }

    fun postScheduledWeeklyInsights(context: Context) {
        synchronized(lock) {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            var activeWeekId: String? = null
            try {
                val now = System.currentTimeMillis()
                val slot = DigestPlanner.mostRecentCompletedWeeklySlot(now)
                val lastPostedWeekId = prefs.getString(KEY_LAST_POSTED_INSIGHTS_WEEK_ID, null)
                if (!DigestPlanner.shouldPostWeeklySlot(slot, now, lastPostedWeekId)) return
                activeWeekId = slot.weekId

                if (!isWeeklyInsightsEnabled(context) || !canPostNotifications(context)) {
                    recordWeeklySlotCompleted(prefs, slot.weekId)
                    return
                }

                val summary = NotiflowDatabase.getInstance(context)
                    .getWeeklyInsightsSummary(slot.rangeStartMs, slot.rangeEndMs)
                if (!summary.enabled || summary.totalRecorded <= 0) {
                    recordWeeklySlotCompleted(prefs, slot.weekId)
                    return
                }

                val text = DigestPlanner.weeklyInsightsText(
                    summary.totalRecorded,
                    summary.totalSilenced,
                    summary.busiestAppName
                )
                if (text == null) {
                    recordWeeklySlotCompleted(prefs, slot.weekId)
                    return
                }

                if (showWeeklyInsights(context, text)) {
                    recordWeeklySlotCompleted(prefs, slot.weekId)
                } else {
                    recordWeeklySlotFailure(prefs, slot.weekId)
                }
            } catch (e: Exception) {
                Log.w(TAG, "Could not post the weekly insights summary", e)
                activeWeekId?.let { recordWeeklySlotFailure(prefs, it) }
            } finally {
                rescheduleWeeklyInsights(context, checkDue = false)
            }
        }
    }

    private fun recordDailySlotCompleted(prefs: android.content.SharedPreferences, slotId: String) {
        prefs.edit()
            .putString(KEY_LAST_POSTED_SLOT_ID, slotId)
            .remove(KEY_DAILY_RETRY_SLOT_ID)
            .remove(KEY_DAILY_RETRY_COUNT)
            .apply()
    }

    private fun recordDailySlotFailure(prefs: android.content.SharedPreferences, slotId: String) {
        val decision = DigestPlanner.evaluateSlotFailure(
            slotId = slotId,
            priorRetrySlotId = prefs.getString(KEY_DAILY_RETRY_SLOT_ID, null),
            priorRetryCount = prefs.getInt(KEY_DAILY_RETRY_COUNT, 0)
        )
        val editor = prefs.edit()
        if (decision.markSlotDone) {
            editor.putString(KEY_LAST_POSTED_SLOT_ID, slotId)
                .remove(KEY_DAILY_RETRY_SLOT_ID)
                .remove(KEY_DAILY_RETRY_COUNT)
        } else {
            editor.putString(KEY_DAILY_RETRY_SLOT_ID, decision.retrySlotId)
                .putInt(KEY_DAILY_RETRY_COUNT, decision.retryCount)
        }
        editor.apply()
    }

    private fun recordWeeklySlotCompleted(prefs: android.content.SharedPreferences, weekId: String) {
        prefs.edit()
            .putString(KEY_LAST_POSTED_INSIGHTS_WEEK_ID, weekId)
            .remove(KEY_WEEKLY_RETRY_ID)
            .remove(KEY_WEEKLY_RETRY_COUNT)
            .apply()
    }

    private fun recordWeeklySlotFailure(prefs: android.content.SharedPreferences, weekId: String) {
        val decision = DigestPlanner.evaluateSlotFailure(
            slotId = weekId,
            priorRetrySlotId = prefs.getString(KEY_WEEKLY_RETRY_ID, null),
            priorRetryCount = prefs.getInt(KEY_WEEKLY_RETRY_COUNT, 0)
        )
        val editor = prefs.edit()
        if (decision.markSlotDone) {
            editor.putString(KEY_LAST_POSTED_INSIGHTS_WEEK_ID, weekId)
                .remove(KEY_WEEKLY_RETRY_ID)
                .remove(KEY_WEEKLY_RETRY_COUNT)
        } else {
            editor.putString(KEY_WEEKLY_RETRY_ID, decision.retrySlotId)
                .putInt(KEY_WEEKLY_RETRY_COUNT, decision.retryCount)
        }
        editor.apply()
    }

    /** Held rows whose release time passed long ago never came back (app removed them, or a restart). */
    private fun expireStaleHeld(db: NotiflowDatabase, now: Long) {
        for (held in db.getAllHeld()) {
            if (held.releaseAtMs + 2 * DigestPlanner.MINUTE_MS < now) {
                db.finishHeld(held.key, NotiflowDatabase.DELIVERY_REMOVED)
            }
        }
    }

    /** Called after windows are reviewed in the app; clears the notification when nothing is left. */
    fun onReviewed(context: Context) {
        try {
            if (NotiflowDatabase.getInstance(context).getShownUnreviewedWindows().isEmpty()) {
                NotificationManagerCompat.from(context).cancel(NOTIFICATION_ID)
            }
        } catch (_: Exception) {
        }
    }

    private fun showDailySummary(
        context: Context,
        windows: List<NotiflowDatabase.DueWindow>,
        slot: DigestPlanner.DailySlot
    ): Boolean {
        val timeFormat = DateFormat.getTimeFormat(context)
        val startLabel = timeFormat.format(Date(slot.windowStartMs))
        val endLabel = timeFormat.format(Date(slot.windowEndMs))
        val rangeLabel = "$startLabel – $endLabel"
        val text = DigestPlanner.scheduledDigestText(
            windows.map { DigestPlanner.AppCount(it.appName.ifBlank { it.packageName }, it.count) },
            rangeLabel
        ) ?: return false
        ensureChannel(
            context,
            CHANNEL_ID,
            "Catch-up digest",
            "Twice-daily quiet summary when notifications were silenced."
        )
        val ids = windows.map { it.id }.toLongArray()
        val eventIds = windows.flatMap { it.events }.map { it.id }.toLongArray()
        val revisions = windows.flatMap { it.events }.map { it.revision }.toLongArray()
        val eventWindows = windows.flatMap { window -> window.events.map { window.id } }.toLongArray()

        val openIntent = Intent(context, MainActivity::class.java).apply {
            action = ACTION_OPEN_DIGEST
            putExtra(EXTRA_WINDOW_IDS, ids)
            putExtra(EXTRA_EVENT_IDS, eventIds)
            putExtra(EXTRA_EVENT_REVISIONS, revisions)
            putExtra(EXTRA_EVENT_WINDOWS, eventWindows)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        val contentIntent = PendingIntent.getActivity(
            context, REQUEST_OPEN_DIGEST, openIntent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val dismissIntent = Intent(context, DigestReceiver::class.java).apply {
            action = ACTION_DIGEST_DISMISSED
            putExtra(EXTRA_WINDOW_IDS, ids)
            putExtra(EXTRA_EVENT_IDS, eventIds)
            putExtra(EXTRA_EVENT_REVISIONS, revisions)
            putExtra(EXTRA_EVENT_WINDOWS, eventWindows)
        }
        val deleteIntent = PendingIntent.getBroadcast(
            context, REQUEST_DISMISS_DIGEST, dismissIntent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val publicVersion = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_digest)
            .setContentTitle(text.publicTitle)
            .build()

        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_digest)
            .setContentTitle(text.title)
            .setContentText(text.body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text.body))
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setPublicVersion(publicVersion)
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setContentIntent(contentIntent)
            .setDeleteIntent(deleteIntent)
            .setAutoCancel(true)
            .build()

        return notifySafely(context, NOTIFICATION_ID, notification)
    }

    private fun showWeeklyInsights(context: Context, text: DigestPlanner.DigestText): Boolean {
        ensureChannel(
            context,
            INSIGHTS_CHANNEL_ID,
            "Weekly insights",
            "One weekly summary on Sunday morning when activity was recorded."
        )
        val openIntent = Intent(context, MainActivity::class.java).apply {
            action = ACTION_OPEN_INSIGHTS
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        val contentIntent = PendingIntent.getActivity(
            context, REQUEST_OPEN_INSIGHTS, openIntent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val publicVersion = NotificationCompat.Builder(context, INSIGHTS_CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_digest)
            .setContentTitle(text.publicTitle)
            .build()

        val notification = NotificationCompat.Builder(context, INSIGHTS_CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_digest)
            .setContentTitle(text.title)
            .setContentText(text.body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text.body))
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setPublicVersion(publicVersion)
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setContentIntent(contentIntent)
            .setAutoCancel(true)
            .build()

        return notifySafely(context, INSIGHTS_NOTIFICATION_ID, notification)
    }

    private fun notifySafely(context: Context, id: Int, notification: android.app.Notification): Boolean {
        return try {
            NotificationManagerCompat.from(context).notify(id, notification)
            true
        } catch (e: SecurityException) {
            Log.w(TAG, "Notification permission missing", e)
            false
        }
    }

    private fun ensureChannel(context: Context, id: String, name: String, description: String) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        manager.createNotificationChannel(
            NotificationChannel(id, name, NotificationManager.IMPORTANCE_DEFAULT).apply {
                this.description = description
            }
        )
    }

    private fun alarmIntent(context: Context): PendingIntent =
        PendingIntent.getBroadcast(
            context,
            REQUEST_DAILY_ALARM,
            Intent(context, DigestReceiver::class.java).setAction(ACTION_DIGEST_ALARM),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

    private fun weeklyInsightsAlarmIntent(context: Context): PendingIntent =
        PendingIntent.getBroadcast(
            context,
            REQUEST_WEEKLY_ALARM,
            Intent(context, DigestReceiver::class.java).setAction(ACTION_WEEKLY_INSIGHTS_ALARM),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

    /** Marks windows from a tapped or dismissed digest notification as reviewed. */
    fun markReviewed(context: Context, intent: Intent) {
        val ids = intent.getLongArrayExtra(EXTRA_EVENT_IDS) ?: return
        val revisions = intent.getLongArrayExtra(EXTRA_EVENT_REVISIONS) ?: return
        val windows = intent.getLongArrayExtra(EXTRA_EVENT_WINDOWS) ?: return
        if (ids.size != revisions.size || ids.size != windows.size) return
        try {
            val db = NotiflowDatabase.getInstance(context)
            for (window in windows.toSet()) {
                val events = ids.indices.filter { windows[it] == window }
                    .map { NotiflowDatabase.DigestEventVersion(ids[it], revisions[it]) }
                db.markDigestEventsReviewed(window, events)
            }
            NativeScheduleStore.notifyActivityUpdated(context)
        } catch (e: Exception) {
            Log.w(TAG, "Could not mark summary events reviewed", e)
        }
    }
}

/** Digest/insights alarms and notification dismissal (internal broadcasts only). */
class DigestReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            DigestNotifier.ACTION_DIGEST_ALARM -> {
                val pending = goAsync()
                Thread {
                    try {
                        DigestNotifier.postScheduledDailyDigest(context.applicationContext)
                    } finally {
                        pending.finish()
                    }
                }.start()
            }
            DigestNotifier.ACTION_WEEKLY_INSIGHTS_ALARM -> {
                val pending = goAsync()
                Thread {
                    try {
                        DigestNotifier.postScheduledWeeklyInsights(context.applicationContext)
                    } finally {
                        pending.finish()
                    }
                }.start()
            }
            DigestNotifier.ACTION_DIGEST_DISMISSED ->
                DigestNotifier.markReviewed(
                    context.applicationContext,
                    intent
                )
        }
    }
}

/** Re-posts due summaries or re-schedules alarms after reboot, update, or clock changes. */
class DigestBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED -> {
                val pending = goAsync()
                Thread {
                    try {
                        DigestNotifier.postDueIfScheduled(context.applicationContext)
                        NativeScheduleStore(context).reconcileHeld(NotificationHandlerListenerService.controller)
                        QuickMuteWidgetProvider.refreshNow(context.applicationContext)
                    } finally {
                        pending.finish()
                    }
                }.start()
            }
            Intent.ACTION_TIME_CHANGED, Intent.ACTION_TIMEZONE_CHANGED -> {
                val pending = goAsync()
                Thread {
                    try {
                        NativeScheduleStore.invalidateWindowCaches()
                        DigestNotifier.rescheduleAll(context.applicationContext)
                        NativeScheduleStore(context).reconcileHeld(NotificationHandlerListenerService.controller)
                        QuickMuteWidgetProvider.refreshNow(context.applicationContext)
                    } finally {
                        pending.finish()
                    }
                }.start()
            }
        }
    }
}
