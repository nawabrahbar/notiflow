package com.notificationhandler.notification_handler

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProviderInfo
import android.content.ComponentName
import android.content.Context
import android.content.ContextWrapper
import android.content.SharedPreferences
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.text.Spanned
import android.text.format.DateFormat
import android.text.format.DateUtils
import android.text.style.StyleSpan
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.RemoteViews
import android.widget.TextView
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.After
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import java.util.Calendar

@RunWith(AndroidJUnit4::class)
class LargeOverviewWidgetTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val base = instrumentation.targetContext
    private val prefs = base.getSharedPreferences("large-widget-render-test", Context.MODE_PRIVATE)
    private val today = Calendar.getInstance().apply {
        set(Calendar.HOUR_OF_DAY, 21)
        set(Calendar.MINUTE, 0)
    }
    private val tomorrow = (today.clone() as Calendar).apply { add(Calendar.DAY_OF_YEAR, 1) }
    private val populated = WidgetOverview(
        mutedCount = 5, unreadCount = 12, silencedToday = 346,
        mutedApps = listOf(
            WidgetMutedApp("Messages", Bitmap.createBitmap(24, 24, Bitmap.Config.ARGB_8888), today.timeInMillis),
            WidgetMutedApp("An unusually long application display name", null, null),
            WidgetMutedApp("Mail", null, tomorrow.timeInMillis)
        ),
        nextChange = WidgetChange("Instagram", today.timeInMillis, true)
    )

    private fun context(dark: Boolean, scale: Float): Context {
        prefs.edit().putString("mode", if (dark) "dark" else "light").apply()
        val config = Configuration(base.resources.configuration).apply { fontScale = scale }
        return object : ContextWrapper(base.createConfigurationContext(config)) {
            override fun getSharedPreferences(name: String, mode: Int): SharedPreferences = prefs
        }
    }

    @After
    fun cleanup() {
        assertTrue(prefs.edit().clear().commit())
    }

    private fun render(
        context: Context, data: WidgetOverview, width: Int = 320, height: Int = 320, access: Boolean = true
    ): RemoteViews = LargeOverviewWidget.render(
        context, data, QuickMuteWidgetProvider.isDark(context), width, height,
        QuickMuteWidgetProvider.render(context, null, access, widthDp = width - 24, heightDp = 48),
        QuickMuteWidgetProvider.openApp(context, OverviewWidgets.OPEN_APPS),
        QuickMuteWidgetProvider.openApp(context, OverviewWidgets.OPEN_DIGEST),
        QuickMuteWidgetProvider.openApp(context)
    )

    private fun View.label(id: Int) = findViewById<TextView>(id).text.toString()

    private fun View.measureHost(width: Int, height: Int, density: Float) {
        measure(
            View.MeasureSpec.makeMeasureSpec((width * density).toInt(), View.MeasureSpec.EXACTLY),
            View.MeasureSpec.makeMeasureSpec((height * density).toInt(), View.MeasureSpec.EXACTLY)
        )
        layout(0, 0, measuredWidth, measuredHeight)
    }

    @Test
    fun fourByFourPlacementHasNoResizeHandlesAndIncludesQuickMute() {
        val info = AppWidgetManager.getInstance(base).installedProviders
            .first { it.provider == ComponentName(base, LargeOverviewWidgetProvider::class.java) }
        assertEquals(4, info.targetCellWidth)
        assertEquals(4, info.targetCellHeight)
        assertEquals(AppWidgetProviderInfo.RESIZE_NONE, info.resizeMode)
        instrumentation.runOnMainSync {
            val root = RemoteViews(base.packageName, info.initialLayout).apply(base, FrameLayout(base))
            assertEquals(R.id.large_overview_metrics, (root as ViewGroup).getChildAt(0).id)
            assertEquals("15m", root.label(R.id.quick_mute_target_1))
        }
    }

    @Test
    fun refreshReplacesAppRowsTimesCountsAndControlsWithoutStaleData() {
        instrumentation.runOnMainSync {
            val context = context(false, 1f)
            val clock = DateFormat.getTimeFormat(context)
            val day = DateUtils.formatDateTime(context, tomorrow.timeInMillis,
                DateUtils.FORMAT_SHOW_WEEKDAY or DateUtils.FORMAT_ABBREV_WEEKDAY)
            val root = render(context, populated).apply(context, FrameLayout(context))
            val rows = root.findViewById<ViewGroup>(R.id.large_overview_rows)
            val controls = root.findViewById<ViewGroup>(R.id.large_overview_controls)
            assertEquals("346\nSilenced today", root.label(R.id.large_overview_silenced))
            assertEquals("12\nUnread in Digest", root.label(R.id.large_overview_digest))
            assertEquals("5", root.label(R.id.large_overview_muted_count))
            assertEquals("+2 more", root.label(R.id.large_overview_more))
            assertEquals(3, rows.childCount)
            for ((index, app) in populated.mutedApps.withIndex()) {
                val row = rows.getChildAt(index)
                assertEquals(app.name, row.label(R.id.large_overview_name))
                assertNotNull(row.findViewById<ImageView>(R.id.large_overview_icon).drawable)
            }
            assertEquals("Until ${clock.format(today.time)}", rows.getChildAt(0).label(R.id.large_overview_end))
            assertEquals("No end set", rows.getChildAt(1).label(R.id.large_overview_end))
            assertEquals("Until $day ${clock.format(tomorrow.time)}", rows.getChildAt(2).label(R.id.large_overview_end))
            assertEquals("Instagram", root.label(R.id.large_overview_next_name))
            assertEquals("Mutes at ${clock.format(today.time)}", root.label(R.id.large_overview_change))

            render(context, WidgetOverview(null, null), access = false).reapply(context, root)
            assertEquals(0, rows.childCount)
            assertEquals(View.GONE, root.findViewById<View>(R.id.large_overview_more).visibility)
            assertEquals("Unavailable", root.label(R.id.large_overview_empty))
            assertEquals("Schedule unavailable", root.label(R.id.large_overview_next_name))
            assertEquals("Unavailable\nUnread in Digest", root.label(R.id.large_overview_digest))
            assertEquals(1, controls.childCount)
            assertEquals("Set up", controls.label(R.id.quick_mute_target_1))

            render(context, WidgetOverview(0, 0, 0)).reapply(context, root)
            assertEquals("No apps muted", root.label(R.id.large_overview_empty))
            assertEquals("No scheduled changes", root.label(R.id.large_overview_next_name))
            assertEquals("None yet\nSilenced today", root.label(R.id.large_overview_silenced))
            assertEquals("Caught up\nDigest", root.label(R.id.large_overview_digest))
            assertEquals("Silenced today: 0", root.findViewById<View>(R.id.large_overview_silenced).contentDescription)
            assertEquals("Unread in Digest: 0", root.findViewById<View>(R.id.large_overview_digest).contentDescription)
            assertEquals(View.GONE, root.findViewById<View>(R.id.large_overview_muted_count).visibility)
            assertEquals("Muted apps: 0", root.findViewById<View>(R.id.large_overview_muted_label).contentDescription)
            assertTrue(root.findViewById<View>(R.id.large_overview_digest).hasOnClickListeners())
            assertEquals("15m", controls.label(R.id.quick_mute_target_1))

            val change = WidgetChange("Mail", tomorrow.timeInMillis, false)
            render(context, populated.copy(nextChange = change)).reapply(context, root)
            assertEquals(3, rows.childCount)
            assertEquals(1, controls.childCount)
            assertEquals("12\nUnread in Digest", root.label(R.id.large_overview_digest))
            assertEquals(View.VISIBLE, root.findViewById<View>(R.id.large_overview_muted_count).visibility)
            assertEquals("Muted apps: 5", root.findViewById<View>(R.id.large_overview_muted_label).contentDescription)
            assertEquals("Mail", root.label(R.id.large_overview_next_name))
            assertEquals("Unmutes $day ${clock.format(tomorrow.time)}", root.label(R.id.large_overview_change))
        }
    }

    @Test
    fun roomyHostGrowsTheHierarchyWithoutStretchingSparseAppRows() {
        instrumentation.runOnMainSync {
            val context = context(false, 1f)
            val density = context.resources.displayMetrics.density
            val root = render(context, populated, 384, 410).apply(context, FrameLayout(context))
            root.measureHost(384, 410, density)
            val rows = root.findViewById<ViewGroup>(R.id.large_overview_rows)
            assertEquals(3, rows.childCount)
            val first = rows.getChildAt(0)
            assertTrue(first.findViewById<TextView>(R.id.large_overview_name).textSize >= 16 * density)
            val metrics = root.findViewById<View>(R.id.large_overview_metrics)
            assertEquals(root.paddingTop, metrics.top)
            assertEquals(metrics.left, metrics.top)
            val status = root.findViewById<TextView>(R.id.large_overview_change).text as Spanned
            val time = status.getSpans(0, status.length, StyleSpan::class.java).single { it.style == Typeface.BOLD }
            assertEquals(DateFormat.getTimeFormat(context).format(today.time),
                status.subSequence(status.getSpanStart(time), status.getSpanEnd(time)).toString())
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                fun height(id: Int, dp: Int) {
                    assertEquals(dp * density, root.findViewById<View>(id).height.toFloat(), 1f)
                }
                height(R.id.large_overview_metrics, 68)
                height(R.id.large_overview_app_heading, 34)
                height(R.id.large_overview_next_strip, 42)
                height(R.id.large_overview_controls, 72)
                val icon = first.findViewById<ImageView>(R.id.large_overview_icon)
                assertEquals(30 * density, icon.width.toFloat(), 1f)
                assertEquals(icon.width, icon.height)
                assertEquals(42 * density, (rows.getChildAt(1).top - first.top).toFloat(), 1f)
            }
            for (count in 1..3) {
                val sparse = populated.copy(mutedCount = count, mutedApps = populated.mutedApps.take(count))
                render(context, sparse, 384, 580).reapply(context, root)
                root.measureHost(384, 580, density)
                assertEquals(count, rows.childCount)
                assertTrue(rows.height <= count * 44 * density + 1)
                assertTrue(rows.getChildAt(count - 1).bottom <= rows.height)
            }
            render(context, populated, 250, 250).reapply(context, root)
            root.measureHost(250, 250, density)
            assertEquals(3, rows.childCount)
            assertEquals(20 * density, rows.findViewById<ImageView>(R.id.large_overview_icon).width.toFloat(), 1f)
            assertEquals(48 * density, root.findViewById<View>(R.id.large_overview_controls).height.toFloat(), 1f)
        }
    }

    @Test
    fun hostSizesPreserveMetricsAppTimesAndQuickMuteTapTargets() {
        instrumentation.runOnMainSync {
            for (dark in listOf(false, true)) for (scale in listOf(1f, 1.3f, 2f)) {
                val context = context(dark, scale)
                val density = context.resources.displayMetrics.density
                for ((width, height) in listOf(210 to 210, 250 to 250, 320 to 320, 384 to 410, 500 to 430)) {
                    val size = "$width × $height at $scale dark=$dark"
                    val root = render(context, populated, width, height).apply(context, FrameLayout(context))
                    root.measureHost(width, height, density)
                    val rows = root.findViewById<ViewGroup>(R.id.large_overview_rows)
                    assertEquals(16 * density, (root.background as GradientDrawable).cornerRadius, 1f)
                    assertTrue(size, root.findViewById<View>(R.id.large_overview_apps).hasOnClickListeners())
                    val ink = context.getColor(if (dark) R.color.quick_mute_pistachio else R.color.quick_mute_olive)
                    for (id in listOf(R.id.large_overview_silenced, R.id.large_overview_digest)) {
                        val metric = root.findViewById<TextView>(id)
                        assertTrue(size, metric.hasOnClickListeners())
                        assertEquals(ink, metric.currentTextColor)
                        assertTrue(size, metric.height >= 48 * density - 1)
                        assertEquals(size, 2, metric.lineCount)
                        assertEquals(size, 0, metric.layout.getEllipsisCount(1))
                        assertTrue(size, metric.layout.height <= metric.height - metric.paddingTop - metric.paddingBottom)
                    }
                    if (height >= 250 && scale == 1f) assertEquals(size, 3, rows.childCount)
                    if (height == 210) assertTrue(size, rows.childCount in 1..2)
                    assertEquals(size, "+${5 - rows.childCount} more", root.label(R.id.large_overview_more))
                    for (index in 0 until rows.childCount) {
                        val row = rows.getChildAt(index)
                        val name = row.findViewById<TextView>(R.id.large_overview_name)
                        val end = row.findViewById<TextView>(R.id.large_overview_end)
                        assertTrue(size, name.width > 0 && name.layout.height <= name.height)
                        assertTrue(size, end.layout.height <= end.height && end.layout.getEllipsisCount(0) == 0)
                        assertTrue(size, row.height >= 20 * density - 1)
                    }
                    val strip = root.findViewById<View>(R.id.large_overview_next_strip)
                    val tint = context.getColor(if (dark) R.color.quick_mute_olive else R.color.quick_mute_pistachio)
                    assertEquals(tint, (strip.background as GradientDrawable).color!!.defaultColor)
                    assertTrue(size, (strip.background as GradientDrawable).cornerRadius > 0f)
                    val change = root.findViewById<TextView>(R.id.large_overview_change)
                    assertTrue(size, change.layout.height <= change.height && change.layout.getEllipsisCount(0) == 0)
                    assertTrue(size, root.findViewById<TextView>(R.id.large_overview_next_name).width > 0)
                    val controls = root.findViewById<ViewGroup>(R.id.large_overview_controls)
                    val controlHeight = OverviewControls.heightDp(width, height, isLarge = true)
                    assertTrue(size, controls.bottom <= root.height)
                    assertEquals(size, controlHeight * density, controls.height.toFloat(), 1f)
                    assertEquals(View.GONE, controls.findViewById<View>(R.id.quick_mute_caption).visibility)
                    for (preset in QuickMuteWidgetProvider.presets) {
                        val target = controls.findViewById<View>(preset.target)
                        assertTrue(size, target.hasOnClickListeners() && target.width >= 48 * density - 1)
                        assertEquals(size, controlHeight * density, target.height.toFloat(), 1f)
                    }
                }
            }
        }
    }
}
