package com.notificationhandler.notification_handler

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProviderInfo
import android.content.ComponentName
import android.content.Context
import android.content.ContextWrapper
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Rect
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.TextView
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.After
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class MediumOverviewWidgetTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val base = instrumentation.targetContext
    private val testIntent = PendingIntent.getActivity(
        base, 0, Intent(base, MainActivity::class.java).setAction("test.medium.overview"),
        PendingIntent.FLAG_IMMUTABLE
    )

    @After
    fun cleanup() = testIntent.cancel()

    private fun context(dark: Boolean, scale: Float): Context {
        val config = Configuration(base.resources.configuration).apply {
            fontScale = scale
            val night = if (dark) Configuration.UI_MODE_NIGHT_YES else Configuration.UI_MODE_NIGHT_NO
            uiMode = (uiMode and Configuration.UI_MODE_NIGHT_MASK.inv()) or night
        }
        return object : ContextWrapper(base.createConfigurationContext(config)) {
            override fun getSharedPreferences(name: String, mode: Int) =
                base.getSharedPreferences("medium-overview-widget-render-test", mode)
        }
    }

    private fun render(
        context: Context, data: WidgetOverview, dark: Boolean = false,
        width: Int = 250, height: Int = 110, access: Boolean = true
    ) = MediumOverviewWidget.render(
        context, data, dark, width, height,
        QuickMuteWidgetProvider.render(context, null, access, widthDp = width, heightDp = 48),
        testIntent, testIntent, testIntent
    )

    private fun measure(root: View, widthDp: Int, heightDp: Int, density: Float) {
        root.measure(
            View.MeasureSpec.makeMeasureSpec((widthDp * density).toInt(), View.MeasureSpec.EXACTLY),
            View.MeasureSpec.makeMeasureSpec((heightDp * density).toInt(), View.MeasureSpec.EXACTLY)
        )
        root.layout(0, 0, root.measuredWidth, root.measuredHeight)
    }

    @Test
    fun fixedFourByTwoWidgetUsesOverviewForInitialAndPickerLayout() {
        val info = AppWidgetManager.getInstance(base).installedProviders
            .first { it.provider == ComponentName(base, MediumOverviewWidgetProvider::class.java) }
        assertEquals(R.layout.medium_overview_widget, info.initialLayout)
        assertEquals(AppWidgetProviderInfo.RESIZE_NONE, info.resizeMode)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            assertEquals(4, info.targetCellWidth)
            assertEquals(2, info.targetCellHeight)
            assertEquals(R.layout.medium_overview_widget, info.previewLayout)
        }
    }

    @Test
    fun reapplyingClearsStaleCountsAndReplacesControlsWithoutDuplicatingThem() {
        instrumentation.runOnMainSync {
            val context = context(false, 1f)
            val root = render(context, WidgetOverview(5, 9)).apply(context, FrameLayout(context))
            val apps = root.findViewById<View>(R.id.medium_overview_apps)
            val digest = root.findViewById<View>(R.id.medium_overview_digest)
            val muted = root.findViewById<TextView>(R.id.medium_overview_apps_count)
            val unread = root.findViewById<TextView>(R.id.medium_overview_digest_count)
            val digestLabel = root.findViewById<TextView>(R.id.medium_overview_digest_label)
            val controls = root.findViewById<FrameLayout>(R.id.medium_overview_controls)
            assertTrue(root.hasOnClickListeners() && apps.hasOnClickListeners() && digest.hasOnClickListeners())
            assertEquals("5", muted.text.toString())
            assertEquals("9", unread.text.toString())
            assertEquals("Unread in Digest", digestLabel.text.toString())
            assertEquals(1, controls.childCount)

            render(context, WidgetOverview(0, null), access = false).reapply(context, root)
            assertEquals("None", muted.text.toString())
            assertEquals("Unavailable", unread.text.toString())
            assertEquals("Muted managed apps: 0. Open Apps.", apps.contentDescription)
            assertEquals("Unread in Digest: Unavailable. Open Digest.", digest.contentDescription)
            assertEquals(1, controls.childCount)
            assertEquals("Set up", controls.findViewById<TextView>(R.id.quick_mute_target_1).text.toString())

            render(context, WidgetOverview(null, 0)).reapply(context, root)
            assertEquals("Unavailable", muted.text.toString())
            assertEquals("Caught up", unread.text.toString())
            assertEquals("Digest", digestLabel.text.toString())
            assertEquals("Muted managed apps: Unavailable. Open Apps.", apps.contentDescription)
            assertEquals("Unread in Digest: 0. Open Digest.", digest.contentDescription)
            assertEquals(1, controls.childCount)
            assertEquals("15m", controls.findViewById<TextView>(R.id.quick_mute_target_1).text.toString())
            assertTrue(controls.findViewById<View>(R.id.quick_mute_target_3).hasOnClickListeners())

            render(context, WidgetOverview(0, 2)).reapply(context, root)
            assertEquals("2", unread.text.toString())
            assertEquals("Unread in Digest", digestLabel.text.toString())
            assertEquals("Unread in Digest: 2. Open Digest.", digest.contentDescription)
        }
    }

    @Test
    fun metricsGrowAt340By160EvenAtDefaultTextScaleAndReturnToCompactSize() {
        instrumentation.runOnMainSync {
            for (dark in listOf(false, true)) {
                val context = context(dark, 1f)
                val density = context.resources.displayMetrics.density
                val root = render(context, WidgetOverview(4, 0), dark, 340, 160)
                    .apply(context, FrameLayout(context))
                measure(root, 340, 160, density)
                val number = root.findViewById<TextView>(R.id.medium_overview_apps_count)
                val empty = root.findViewById<TextView>(R.id.medium_overview_digest_count)
                val appsLabel = root.findViewById<TextView>(R.id.medium_overview_apps_label)
                val digestLabel = root.findViewById<TextView>(R.id.medium_overview_digest_label)
                val icon = root.findViewById<ImageView>(R.id.medium_overview_apps_icon)
                assertEquals(32 * density, number.textSize, 1f)
                assertEquals(21 * density, empty.textSize, 1f)
                assertEquals(16 * density, appsLabel.textSize, 1f)
                assertEquals(appsLabel.textSize, digestLabel.textSize, 1f)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    assertEquals(27 * density, icon.width.toFloat(), 1f)
                    assertEquals(icon.width, icon.height)
                    assertEquals(appsLabel.top, digestLabel.top)
                }

                render(context, WidgetOverview(4, 0), dark, 250, 110).reapply(context, root)
                measure(root, 250, 110, density)
                assertEquals(24 * density, number.textSize, 1f)
                assertEquals(17 * density, empty.textSize, 1f)
                assertEquals(13 * density, appsLabel.textSize, 1f)
                assertEquals(20 * density, icon.width.toFloat(), 1f)
                assertEquals(icon.width, icon.height)
            }
        }
    }

    @Test
    fun metricTargetsAndQuickMuteFitBothThemesAndEnlargedText() {
        instrumentation.runOnMainSync {
            for (dark in listOf(false, true)) for (scale in listOf(1f, 1.3f, 2f)) {
                val context = context(dark, scale)
                val density = context.resources.displayMetrics.density
                val ink = context.getColor(if (dark) R.color.quick_mute_pistachio else R.color.quick_mute_olive)
                for ((width, height) in listOf(250 to 110, 320 to 140, 340 to 160, 500 to 180)) {
                    for (data in listOf(WidgetOverview(12, 12345), WidgetOverview(0, 0), WidgetOverview(null, null))) {
                        val root = render(context, data, dark, width, height)
                            .apply(context, FrameLayout(context)) as ViewGroup
                        measure(root, width, height, density)
                        fun bounds(id: Int): Rect {
                            val view = root.findViewById<View>(id)
                            return Rect().also {
                                view.getDrawingRect(it)
                                root.offsetDescendantRectToMyCoords(view, it)
                            }
                        }
                        val card = root.background as GradientDrawable
                        assertEquals(16 * density, card.cornerRadius, 1f)
                        val quickCard = root.findViewById<View>(R.id.quick_mute_card).background as GradientDrawable
                        assertEquals(card.color!!.defaultColor, quickCard.color!!.defaultColor)
                        val controls = bounds(R.id.medium_overview_controls)
                        assertEquals(root.height, controls.bottom)
                        val rowHeight = OverviewControls.heightDp(width, height, isLarge = false)
                        assertEquals(rowHeight * density, controls.height().toFloat(), 1f)
                        assertEquals(View.GONE, root.findViewById<View>(R.id.quick_mute_caption).visibility)
                        assertTrue(controls.contains(bounds(R.id.quick_mute_target_1)))

                        fun checkMetric(target: Int, icon: Int, count: Int, label: Int) {
                            val area = bounds(target)
                            assertTrue(area.height() >= 48 * density - 1)
                            assertTrue(area.bottom <= controls.top)
                            assertNotNull(root.findViewById<ImageView>(icon).drawable)
                            assertTrue(area.contains(bounds(icon)))
                            assertFalse(Rect.intersects(bounds(icon), bounds(count)))
                            assertTrue(bounds(count).bottom <= bounds(label).top)
                            for (id in listOf(count, label)) {
                                val text = root.findViewById<TextView>(id)
                                assertEquals(ink, text.currentTextColor)
                                assertTrue(area.contains(bounds(id)))
                                assertTrue("${text.text} at $width × $height, $scale",
                                    text.layout.getLineEnd(0) == text.text.length &&
                                        text.layout.getLineWidth(0) <= text.width &&
                                        text.layout.height <= text.height)
                            }
                        }
                        checkMetric(R.id.medium_overview_apps, R.id.medium_overview_apps_icon,
                            R.id.medium_overview_apps_count, R.id.medium_overview_apps_label)
                        checkMetric(R.id.medium_overview_digest, R.id.medium_overview_digest_icon,
                            R.id.medium_overview_digest_count, R.id.medium_overview_digest_label)
                        val apps = bounds(R.id.medium_overview_apps)
                        val digest = bounds(R.id.medium_overview_digest)
                        assertEquals(apps.width().toFloat(), digest.width().toFloat(), 1f)
                        assertFalse(Rect.intersects(apps, digest))
                    }
                }
            }
        }
    }
}
