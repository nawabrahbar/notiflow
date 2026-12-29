package com.notificationhandler.notification_handler

import android.app.AlarmManager
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.os.Build
import android.os.Bundle
import android.util.Log
import android.util.SizeF
import android.widget.RemoteViews
import androidx.core.app.NotificationManagerCompat
import org.json.JSONObject
import java.util.Calendar
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

internal data class WidgetMutedApp(val name: String, val icon: Bitmap?, val endMs: Long?)
internal data class WidgetOverview(
    val mutedCount: Int?,
    val unreadCount: Int?,
    val silencedToday: Int? = null,
    val mutedApps: List<WidgetMutedApp> = emptyList(),
    val nextChange: WidgetChange? = null
)

internal object OverviewWidgets {
    const val OPEN_APPS = "com.notificationhandler.widget.OPEN_APPS"
    const val OPEN_DIGEST = "com.notificationhandler.widget.OPEN_DIGEST"
    private const val TAG = "OverviewWidgets"
    private val worker = Executors.newSingleThreadScheduledExecutor()
    private val queued = AtomicBoolean()
    @Volatile private var placed: Boolean? = null

    fun hasWidgets(context: Context, manager: AppWidgetManager): Boolean =
        manager.getAppWidgetIds(ComponentName(context, MediumOverviewWidgetProvider::class.java)).isNotEmpty() ||
            manager.getAppWidgetIds(ComponentName(context, LargeOverviewWidgetProvider::class.java)).isNotEmpty()

    // Coalesce notification bursts without postponing updates indefinitely on a busy device.
    fun request(context: Context) {
        if (placed == false || !queued.compareAndSet(false, true)) return
        val app = context.applicationContext
        worker.schedule({
            queued.set(false)
            update(app)
        }, 500, TimeUnit.MILLISECONDS)
    }

    @Synchronized
    fun update(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        val medium = manager.getAppWidgetIds(ComponentName(context, MediumOverviewWidgetProvider::class.java))
        val large = manager.getAppWidgetIds(ComponentName(context, LargeOverviewWidgetProvider::class.java))
        placed = medium.isNotEmpty() || large.isNotEmpty()
        val alarms = context.getSystemService(AlarmManager::class.java)
        val refresh = QuickMuteWidgetProvider.overviewIntent(context)
        if (placed == false) {
            alarms.cancel(refresh)
            return
        }
        val prefs = context.getSharedPreferences(NativeScheduleStore.PREF_NAME, Context.MODE_PRIVATE)
        val (raw, generation) = synchronized(NativeScheduleStore.resetLock) {
            prefs.getString(NativeScheduleStore.KEY_PAYLOAD, null) to NativeScheduleStore.resetGeneration
        }
        val now = System.currentTimeMillis()
        val day = Calendar.getInstance().apply {
            timeInMillis = now
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }
        val access = NotificationManagerCompat.getEnabledListenerPackages(context).contains(context.packageName)
        val dark = QuickMuteWidgetProvider.isDark(context)
        val payload = read("Quick Mute") {
            val root = raw?.let(::JSONObject) ?: QuickMutePayload.empty()
            root to QuickMutePayload.activeMute(root, now)?.let {
                QuickMutePayload.timestamp(it, "endMs", "endDateTime")
            }
        }
        val schedule = if (access && payload != null) read("scheduled apps") {
            WidgetSchedule.evaluate(payload.first, now)
        } else null
        val data = WidgetOverview(
            mutedCount = schedule?.muted?.size,
            unreadCount = read("unread Digest count") {
                NotiflowDatabase.getInstance(context).widgetUnreadCount()
            },
            silencedToday = if (large.isEmpty()) null else read("today's silenced count") {
                NotiflowDatabase.getInstance(context).widgetSilencedCount(day.timeInMillis, now)
            },
            mutedApps = if (large.isEmpty()) emptyList() else schedule?.muted.orEmpty().take(3).map {
                WidgetMutedApp(it.name, read("app icon") { icon(context, it.packageName) }, it.endMs)
            },
            nextChange = schedule?.nextChange
        )
        val apps = QuickMuteWidgetProvider.openApp(context, OPEN_APPS)
        val digest = QuickMuteWidgetProvider.openApp(context, OPEN_DIGEST)
        val open = QuickMuteWidgetProvider.openApp(context)
        // Build every size off the listener's reset lock. Only publish a current snapshot.
        val updates = (medium + large).map { id ->
            val isLarge = id in large
            val views = try {
                forHost(manager.getAppWidgetOptions(id), isLarge) { width, height ->
                    val controls = if (payload == null) QuickMuteWidgetProvider.unavailableViews(context, 48)
                    else QuickMuteWidgetProvider.render(context, payload.second, access, now,
                        if (isLarge) width - 24 else width, 48)
                    if (isLarge) {
                        LargeOverviewWidget.render(context, data, dark, width, height, controls, apps, digest, open)
                    } else {
                        MediumOverviewWidget.render(context, data, dark, width, height, controls, apps, digest, open)
                    }
                }
            } catch (e: Exception) {
                Log.e(TAG, "Could not render overview widget $id", e)
                QuickMuteWidgetProvider.unavailableViews(context, 48)
            }
            id to views
        }
        synchronized(NativeScheduleStore.resetLock) {
            if (generation != NativeScheduleStore.resetGeneration ||
                raw != prefs.getString(NativeScheduleStore.KEY_PAYLOAD, null)) {
                request(context)
                return
            }
            for ((id, views) in updates) {
                try {
                    manager.updateAppWidget(id, views)
                } catch (e: Exception) {
                    Log.e(TAG, "Could not update overview widget $id", e)
                    manager.updateAppWidget(id, QuickMuteWidgetProvider.unavailableViews(context, 48))
                }
            }
            // The shared Quick Mute alarm already handles its own expiry and reconciliation.
            val boundary = schedule?.refreshAtMs?.takeIf { it > now && it != payload?.second }
            val midnight = if (large.isNotEmpty()) {
                day.add(Calendar.DAY_OF_MONTH, 1)
                day.timeInMillis
            } else null
            val next = listOfNotNull(boundary, midnight).minOrNull()
            if (next == null) alarms.cancel(refresh) else alarms.set(AlarmManager.RTC, next, refresh)
        }
    }

    internal fun forHost(options: Bundle, isLarge: Boolean, render: (Int, Int) -> RemoteViews): RemoteViews {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            @Suppress("DEPRECATION")
            val sizes = options.getParcelableArrayList<SizeF>(AppWidgetManager.OPTION_APPWIDGET_SIZES)
                .orEmpty().filter { it.width > 0 && it.height > 0 }.distinct()
            if (sizes.size in 1..16) {
                return RemoteViews(sizes.associateWith { render(it.width.toInt(), it.height.toInt()) })
            }
        }
        // Legacy options report portrait width and landscape height as the two minima.
        val width = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH).takeIf { it > 0 } ?: 250
        val height = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT).takeIf { it > 0 }
            ?: if (isLarge) 250 else 110
        val wide = maxOf(width, options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH))
        val tall = maxOf(height, options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT))
        if (wide == width && tall == height) return render(width, height)
        return RemoteViews(render(wide, height), render(width, tall))
    }

    private inline fun <T> read(field: String, query: () -> T): T? = try {
        query()
    } catch (e: Exception) {
        Log.e(TAG, "Could not read $field", e)
        null
    }

    private fun icon(context: Context, packageName: String): Bitmap? = try {
        val drawable = context.packageManager.getApplicationIcon(packageName)
        Bitmap.createBitmap(96, 96, Bitmap.Config.ARGB_8888).also {
            drawable.setBounds(0, 0, it.width, it.height)
            drawable.draw(Canvas(it))
        }
    } catch (e: PackageManager.NameNotFoundException) {
        // A managed app can be uninstalled or belong to another Android profile.
        null
    }
}
