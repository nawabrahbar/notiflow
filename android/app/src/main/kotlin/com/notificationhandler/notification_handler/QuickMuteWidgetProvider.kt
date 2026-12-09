package com.notificationhandler.notification_handler

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.drawable.Icon
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.util.Log
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import android.widget.Toast
import androidx.core.app.NotificationManagerCompat
import org.json.JSONObject
import java.util.concurrent.Executors

class QuickMuteWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) =
        refreshAll(context)

    override fun onAppWidgetOptionsChanged(
        context: Context, manager: AppWidgetManager, id: Int, options: Bundle
    ) = refreshAll(context)

    override fun onRestored(context: Context, oldIds: IntArray, newIds: IntArray) =
        refreshAll(context)

    override fun onDisabled(context: Context) = synchronized(NativeScheduleStore.resetLock) {
        alarmManager(context).cancel(expiryIntent(context))
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action !in actions && intent.action != EXPIRE) {
            super.onReceive(context, intent)
            return
        }
        val pending = goAsync()
        val app = context.applicationContext
        worker.execute {
            try {
                val store = NativeScheduleStore(app)
                if (intent.action == EXPIRE) {
                    try {
                        store.reconcileHeld(
                            NotificationHandlerListenerService.controller,
                            failOnError = true
                        )
                    } finally {
                        NativeScheduleStore.onGlobalOverridesUpdatedListener?.invoke()
                    }
                } else {
                    val duration = when (intent.action) {
                        START_30 -> 30L
                        else -> 15L
                    }
                    store.changeGlobalOverride(
                        when (intent.action) { EXTEND -> "extend"; END -> "end"; else -> "start" },
                        duration * QuickMutePayload.MINUTE_MS
                    )
                }
            } catch (e: SecurityException) {
                Log.w(TAG, "Notification Access is missing", e)
                showError(app, app.getString(R.string.quick_mute_widget_access_error))
            } catch (e: QuickMuteReconciliationException) {
                Log.e(TAG, "Mute saved but held-notification reconciliation failed", e)
                showError(app, app.getString(R.string.quick_mute_widget_reconcile_error))
            } catch (e: Exception) {
                Log.e(TAG, "Quick Mute widget action failed", e)
                showError(app, app.getString(R.string.quick_mute_widget_error))
            } finally {
                try {
                    refreshAll(app)
                } finally { pending.finish() }
            }
        }
    }

    companion object {
        private const val TAG = "QuickMuteWidget"
        private const val PREFIX = "com.notificationhandler.notification_handler.quickmute."
        private const val START_15 = PREFIX + "START_15"
        private const val START_30 = PREFIX + "START_30"
        private const val EXTEND = PREFIX + "EXTEND"
        private const val END = PREFIX + "END"
        private const val EXPIRE = PREFIX + "EXPIRE"
        private val actions = setOf(START_15, START_30, EXTEND, END)
        private val worker = Executors.newSingleThreadExecutor()
        private val buttonIds = listOf(R.id.quick_mute_button_1, R.id.quick_mute_button_2)

        private fun alarmManager(context: Context) =
            context.getSystemService(Context.ALARM_SERVICE) as AlarmManager

        private fun broadcast(context: Context, action: String): PendingIntent =
            PendingIntent.getBroadcast(
                context, 0,
                Intent(context, QuickMuteWidgetProvider::class.java).setAction(action),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

        private fun expiryIntent(context: Context) = broadcast(context, EXPIRE)

        private fun openApp(context: Context): PendingIntent = PendingIntent.getActivity(
            context, 0, Intent(context, MainActivity::class.java)
                .setAction(Intent.ACTION_MAIN)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        private fun setup(context: Context): PendingIntent = PendingIntent.getActivity(
            context, 1, Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        private fun showError(context: Context, message: String) {
            Handler(Looper.getMainLooper()).post {
                Toast.makeText(context, message, Toast.LENGTH_LONG).show()
            }
        }

        fun refreshAll(context: Context): Unit = synchronized(
            NativeScheduleStore.resetLock
        ) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, QuickMuteWidgetProvider::class.java))
            if (ids.isEmpty()) {
                alarmManager(context).cancel(expiryIntent(context))
                return@synchronized
            }
            try {
                val raw = context.getSharedPreferences(NativeScheduleStore.PREF_NAME, Context.MODE_PRIVATE)
                    .getString(NativeScheduleStore.KEY_PAYLOAD, null)
                val now = System.currentTimeMillis()
                val root = raw?.let(::JSONObject) ?: QuickMutePayload.empty()
                val mute = QuickMutePayload.activeMute(root, now)
                val access = NotificationManagerCompat.getEnabledListenerPackages(context)
                    .contains(context.packageName)
                val end = mute?.let { QuickMutePayload.timestamp(it, "endMs", "endDateTime") }
                for (id in ids) {
                    val options = manager.getAppWidgetOptions(id)
                    manager.updateAppWidget(
                        id, render(
                            context,
                            end,
                            access,
                            nowMs = now,
                            widthDp = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 180),
                            heightDp = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 40)
                        )
                    )
                }
                val alarms = alarmManager(context)
                alarms.cancel(expiryIntent(context))
                if (end != null) {
                    alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, end, expiryIntent(context))
                }
            } catch (e: Exception) {
                Log.e(TAG, "Could not render Quick Mute widget", e)
                val views = baseViews(context)
                views.setTextViewText(R.id.quick_mute_status, context.getString(R.string.quick_mute_widget_open_app))
                views.setViewVisibility(R.id.quick_mute_status, View.VISIBLE)
                views.setViewVisibility(R.id.quick_mute_buttons, View.GONE)
                manager.updateAppWidget(ids, views)
            }
        }

        private fun isDark(context: Context): Boolean =
            when (AppThemePrefs.mode(context)) {
                AppThemePrefs.DARK -> true
                AppThemePrefs.LIGHT -> false
                else -> context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK ==
                    Configuration.UI_MODE_NIGHT_YES
            }

        private fun baseViews(context: Context, active: Boolean = false): RemoteViews {
            val dark = isDark(context)
            val views = RemoteViews(context.packageName, R.layout.quick_mute_widget)
            views.setTextViewText(R.id.quick_mute_status, "")
            views.setViewVisibility(R.id.quick_mute_status, View.GONE)
            views.setViewVisibility(R.id.quick_mute_buttons, View.VISIBLE)
            val muted = Color.parseColor(if (dark) "#D5C3B4" else "#50453B")
            views.setInt(R.id.quick_mute_card, "setBackgroundResource",
                if (dark) R.drawable.quick_mute_widget_background_dark else R.drawable.quick_mute_widget_background_light)
            views.setTextColor(R.id.quick_mute_status, muted)
            for (index in buttonIds.indices) {
                val endButton = active && index == 1
                views.setViewVisibility(buttonIds[index], View.VISIBLE)
                views.setInt(buttonIds[index], "setBackgroundResource",
                    if (endButton) {
                        if (dark) R.drawable.quick_mute_widget_end_dark else R.drawable.quick_mute_widget_end_light
                    } else {
                        if (dark) R.drawable.quick_mute_widget_button_dark else R.drawable.quick_mute_widget_button_light
                    })
            }
            views.setOnClickPendingIntent(R.id.quick_mute_card, openApp(context))
            return views
        }

        internal fun render(
            context: Context, endMs: Long?, access: Boolean,
            nowMs: Long = System.currentTimeMillis(), widthDp: Int = 180, heightDp: Int = 70
        ): RemoteViews {
            val views = baseViews(context, active = access && endMs != null)
            val scale = context.resources.configuration.fontScale
            val largeText = scale > 1.3f
            val narrow = widthDp < 180
            val compact = widthDp < 220
            val veryNarrow = widthDp < 150
            val active = access && endMs != null
            val density = context.resources.displayMetrics.density
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                views.setViewLayoutHeight(
                    R.id.quick_mute_card, (if (heightDp > 0) minOf(heightDp, 56) else 40).toFloat(),
                    TypedValue.COMPLEX_UNIT_DIP
                )
            }
            val dark = isDark(context)
            val primary = Color.parseColor(if (dark) "#FCBC76" else "#7D562D")
            fun button(
                index: Int,
                label: Int,
                pendingIntent: PendingIntent,
                preset: Boolean = false,
                compactLabel: Int? = null,
                countdownEndMs: Long? = null
            ) {
                val sized = RemoteViews(context.packageName, R.layout.quick_mute_button_compact)
                if (countdownEndMs != null) {
                    val timer = RemoteViews(context.packageName, R.layout.quick_mute_button_timer)
                    timer.setChronometerCountDown(R.id.quick_mute_button_countdown, true)
                    timer.setChronometer(
                        R.id.quick_mute_button_countdown,
                        SystemClock.elapsedRealtime() + maxOf(0L, countdownEndMs - nowMs),
                        context.getString(R.string.quick_mute_widget_remaining_format), true
                    )
                    timer.setTextColor(R.id.quick_mute_button_countdown,
                        Color.parseColor(if (dark) "#FFDAD6" else "#93000A"))
                    val timerSize = when {
                        veryNarrow -> 10f
                        narrow -> 12f
                        compact -> 13f
                        else -> 14f
                    }
                    timer.setTextViewTextSize(R.id.quick_mute_button_countdown,
                        TypedValue.COMPLEX_UNIT_SP, timerSize / scale)
                    sized.addView(R.id.quick_mute_button_content, timer)
                } else {
                    val content = RemoteViews(context.packageName, R.layout.quick_mute_button_inline)
                    content.setTextViewText(
                        R.id.quick_mute_button_label,
                        context.getString(if (narrow) compactLabel ?: label else label)
                    )
                    val labelSize = when {
                        veryNarrow -> 11f
                        narrow && active -> 13f
                        narrow -> 14f
                        compact && active -> 12f
                        active -> 14f
                        else -> 16f
                    }
                    content.setTextViewTextSize(R.id.quick_mute_button_label, TypedValue.COMPLEX_UNIT_SP,
                        labelSize / scale)
                    content.setTextColor(R.id.quick_mute_button_label,
                        if (active && index == 1) Color.parseColor(if (dark) "#FFDAD6" else "#93000A") else primary)
                    content.setViewPadding(R.id.quick_mute_button_label,
                        if (preset && !veryNarrow && !largeText)
                            (4 * density).toInt() else 0, 0, 0, 0)
                    content.setImageViewIcon(R.id.quick_mute_button_icon,
                        Icon.createWithResource(context, R.drawable.quick_mute_widget_bell).setTint(primary))
                    content.setViewVisibility(R.id.quick_mute_button_icon,
                        if (preset && !veryNarrow && !largeText)
                            View.VISIBLE else View.GONE)
                    sized.addView(R.id.quick_mute_button_content, content)
                }
                views.removeAllViews(buttonIds[index])
                views.addView(buttonIds[index], sized)
                views.setContentDescription(buttonIds[index], context.getString(label))
                views.setOnClickPendingIntent(buttonIds[index], pendingIntent)
            }
            if (!access) {
                button(0, R.string.quick_mute_widget_setup, setup(context))
                views.setViewVisibility(R.id.quick_mute_button_2, View.GONE)
            } else if (endMs != null) {
                button(
                    0, R.string.quick_mute_widget_extend, broadcast(context, EXTEND),
                    compactLabel = R.string.quick_mute_widget_extend_compact
                )
                button(
                    1, R.string.quick_mute_widget_end, broadcast(context, END),
                    countdownEndMs = endMs
                )
            } else {
                button(0, R.string.quick_mute_widget_15, broadcast(context, START_15), preset = true)
                button(1, R.string.quick_mute_widget_30, broadcast(context, START_30), preset = true)
            }
            return views
        }
    }
}
