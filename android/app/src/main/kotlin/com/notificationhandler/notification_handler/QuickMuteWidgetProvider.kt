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

class MediumOverviewWidgetProvider : QuickMuteWidgetProvider()
class LargeOverviewWidgetProvider : QuickMuteWidgetProvider()

open class QuickMuteWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) =
        refreshFromBroadcast(context)

    override fun onAppWidgetOptionsChanged(
        context: Context, manager: AppWidgetManager, id: Int, options: Bundle
    ) = refreshFromBroadcast(context)

    override fun onDisabled(context: Context) = refreshFromBroadcast(context)

    private fun refreshFromBroadcast(context: Context) {
        val pending = goAsync()
        val app = context.applicationContext
        worker.execute {
            try {
                refreshNow(app)
            } finally {
                pending.finish()
            }
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action
        if (action == REFRESH_OVERVIEW) {
            refreshFromBroadcast(context)
            return
        }
        val preset = presets.find { it.action == action }
        if (preset == null && action != EXTEND && action != END && action != EXPIRE) {
            super.onReceive(context, intent)
            return
        }
        val pending = goAsync()
        val app = context.applicationContext
        worker.execute {
            try {
                val store = NativeScheduleStore(app)
                when {
                    preset != null -> store.changeGlobalOverride("start", preset.durationMs)
                    action == EXTEND -> store.changeGlobalOverride("extend")
                    action == END -> store.changeGlobalOverride("end")
                    action == EXPIRE -> {
                        try {
                            store.reconcileHeld(
                                NotificationHandlerListenerService.controller,
                                failOnError = true
                            )
                        } finally {
                            NativeScheduleStore.onGlobalOverridesUpdatedListener?.invoke()
                        }
                    }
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
                    refreshNow(app)
                } finally { pending.finish() }
            }
        }
    }

    companion object {
        private const val TAG = "QuickMuteWidget"
        private const val PREFIX = "com.notificationhandler.notification_handler.quickmute."
        private const val EXTEND = PREFIX + "EXTEND"
        private const val END = PREFIX + "END"
        private const val EXPIRE = PREFIX + "EXPIRE"
        private const val REFRESH_OVERVIEW = PREFIX + "REFRESH_OVERVIEW"
        internal class Preset(val target: Int, val label: Int, minutes: Long) {
            val action = PREFIX + "START_$minutes"
            val durationMs = minutes * QuickMutePayload.MINUTE_MS
        }

        internal val presets = listOf(
            Preset(R.id.quick_mute_target_1, R.string.quick_mute_widget_15, 15),
            Preset(R.id.quick_mute_target_2, R.string.quick_mute_widget_30, 30),
            Preset(R.id.quick_mute_target_3, R.string.quick_mute_widget_60, 60)
        )
        private val worker = Executors.newSingleThreadExecutor()

        private fun alarmManager(context: Context) =
            context.getSystemService(Context.ALARM_SERVICE) as AlarmManager

        private fun broadcast(context: Context, action: String): PendingIntent =
            PendingIntent.getBroadcast(
                context, 0,
                Intent(context, QuickMuteWidgetProvider::class.java).setAction(action),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

        private fun expiryIntent(context: Context) = broadcast(context, EXPIRE)
        internal fun overviewIntent(context: Context) = broadcast(context, REFRESH_OVERVIEW)

        internal fun openApp(context: Context, action: String = Intent.ACTION_MAIN): PendingIntent = PendingIntent.getActivity(
            context, 0, Intent(context, MainActivity::class.java)
                .setAction(action)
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

        fun refreshAll(context: Context) {
            refreshControls(context)
            OverviewWidgets.request(context)
        }

        // Receivers keep their PendingResult until the overview is published.
        internal fun refreshNow(context: Context) {
            refreshControls(context)
            OverviewWidgets.update(context)
        }

        private fun refreshControls(context: Context): Unit = synchronized(
            NativeScheduleStore.resetLock
        ) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, QuickMuteWidgetProvider::class.java))
            if (ids.isEmpty() && !OverviewWidgets.hasWidgets(context, manager)) {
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
                for (id in ids) {
                    val height = manager.getAppWidgetOptions(id)
                        .getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 40)
                    manager.updateAppWidget(id, unavailableViews(context, height))
                }
            }
        }

        internal fun isDark(context: Context): Boolean =
            when (AppThemePrefs.mode(context)) {
                AppThemePrefs.DARK -> true
                AppThemePrefs.LIGHT -> false
                else -> context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK ==
                    Configuration.UI_MODE_NIGHT_YES
            }

        internal fun unavailableViews(context: Context, heightDp: Int): RemoteViews {
            val views = baseViews(context, heightDp)
            views.setBoolean(R.id.quick_mute_button_countdown, "setStarted", false)
            views.setViewVisibility(R.id.quick_mute_status, View.VISIBLE)
            views.setViewVisibility(R.id.quick_mute_buttons, View.GONE)
            return views
        }

        internal fun effectiveFontScale(fontScale: Float, widthDp: Int, heightDp: Int): Float {
            val maxScale = when {
                widthDp >= 320 && heightDp >= 64 -> 1.45f
                widthDp >= 250 && heightDp >= 48 -> 1.3f
                widthDp >= 200 && heightDp >= 48 -> 1.2f
                else -> 1.15f
            }
            return fontScale.coerceIn(0.9f, maxScale)
        }

        private fun baseViews(context: Context, heightDp: Int, dark: Boolean = isDark(context)): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.quick_mute_widget)
            // Prioritize the controls if the 44 dp card and 12 dp caption won't both fit.
            views.setViewVisibility(R.id.quick_mute_caption, if (heightDp >= 56) View.VISIBLE else View.GONE)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && heightDp >= 70) {
                val captionScale = context.resources.configuration.fontScale.coerceIn(1.0f, 1.3f)
                val captionSize = 10f * captionScale
                views.setTextViewTextSize(R.id.quick_mute_caption, TypedValue.COMPLEX_UNIT_DIP, captionSize)
                views.setViewLayoutHeight(R.id.quick_mute_caption, captionSize + 4f, TypedValue.COMPLEX_UNIT_DIP)
            }
            views.setViewVisibility(R.id.quick_mute_status, View.GONE)
            views.setViewVisibility(R.id.quick_mute_buttons, View.VISIBLE)
            views.setInt(R.id.quick_mute_card, "setBackgroundResource",
                if (dark) R.drawable.quick_mute_widget_background_dark else R.drawable.quick_mute_widget_background_light)
            val ink = context.getColor(if (dark) R.color.quick_mute_pistachio else R.color.quick_mute_olive)
            views.setTextColor(R.id.quick_mute_status, ink)
            for (preset in presets) views.setTextColor(preset.target, ink)
            views.setInt(R.id.quick_mute_divider, "setBackgroundColor", ink)
            views.setInt(R.id.quick_mute_divider_2, "setBackgroundColor", ink)
            views.setOnClickPendingIntent(R.id.quick_mute_root, openApp(context))
            return views
        }

        internal fun render(
            context: Context, endMs: Long?, access: Boolean,
            nowMs: Long = System.currentTimeMillis(), widthDp: Int = 180, heightDp: Int = 70
        ): RemoteViews {
            val dark = isDark(context)
            val views = baseViews(context, heightDp, dark)
            val active = access && endMs != null
            val idle = access && endMs == null
            val narrow = widthDp < 180
            val veryNarrow = widthDp < 150
            val scale = effectiveFontScale(context.resources.configuration.fontScale, widthDp, heightDp)
            fun show(id: Int, visible: Boolean) {
                views.setViewVisibility(id, if (visible) View.VISIBLE else View.GONE)
            }
            fun action(id: Int, label: Int, intent: PendingIntent, size: Float, text: Int = label) {
                views.setTextViewText(id, context.getText(text))
                views.setTextViewTextSize(id, TypedValue.COMPLEX_UNIT_DIP, size * scale)
                views.setContentDescription(id, context.getString(label))
                views.setOnClickPendingIntent(id, intent)
            }
            show(R.id.quick_mute_badge, idle && !narrow)
            show(R.id.quick_mute_divider, access)
            show(R.id.quick_mute_target_2, idle)
            show(R.id.quick_mute_divider_2, idle)
            show(R.id.quick_mute_target_3, idle)
            show(R.id.quick_mute_end, active)
            val timer = R.id.quick_mute_button_countdown
            if (!active) views.setBoolean(timer, "setStarted", false)
            if (!access) {
                action(R.id.quick_mute_target_1, R.string.quick_mute_widget_setup, setup(context), 16f)
            } else if (endMs != null) {
                action(R.id.quick_mute_target_1, R.string.quick_mute_widget_extend,
                    broadcast(context, EXTEND), if (narrow) 14f else 16f,
                    if (narrow) R.string.quick_mute_widget_extend_compact else R.string.quick_mute_widget_extend)
                val remaining = maxOf(0L, endMs - nowMs)
                views.setChronometerCountDown(timer, true)
                views.setChronometer(timer, SystemClock.elapsedRealtime() + remaining,
                    context.getString(R.string.quick_mute_widget_remaining_format), true)
                // Reserve room for hours on overnight mutes, including two-digit hours.
                val timerSize = when {
                    narrow && remaining >= 3_600_000L -> 12f
                    narrow -> 16f
                    remaining >= 3_600_000L -> 16f * minOf(scale, 1.3f)
                    else -> 19f * minOf(scale, 1.35f)
                }
                views.setTextViewTextSize(timer, TypedValue.COMPLEX_UNIT_DIP, timerSize)
                val red = Color.parseColor(if (dark) "#FFDAD6" else "#93000A")
                views.setTextColor(timer, red)
                show(R.id.quick_mute_stop, !veryNarrow)
                views.setInt(R.id.quick_mute_stop, "setBackgroundResource",
                    if (dark) R.drawable.quick_mute_widget_end_dark else R.drawable.quick_mute_widget_end_light)
                views.setImageViewIcon(R.id.quick_mute_stop,
                    Icon.createWithResource(context, R.drawable.quick_mute_widget_stop).setTint(red))
                views.setContentDescription(R.id.quick_mute_end, context.getString(R.string.quick_mute_widget_end))
                views.setOnClickPendingIntent(R.id.quick_mute_end, broadcast(context, END))
            } else {
                views.setInt(R.id.quick_mute_badge, "setBackgroundResource",
                    if (dark) R.drawable.quick_mute_widget_badge_dark else R.drawable.quick_mute_widget_badge_light)
                views.setImageViewIcon(R.id.quick_mute_badge,
                    Icon.createWithResource(context, R.drawable.quick_mute_widget_bell)
                        .setTint(if (dark) Color.parseColor("#293417") else Color.WHITE)
                )
                val size = when {
                    veryNarrow -> 14f
                    narrow -> 16f
                    else -> 17f
                }
                for (preset in presets) {
                    action(preset.target, preset.label, broadcast(context, preset.action), size)
                }
            }
            return views
        }
    }
}
