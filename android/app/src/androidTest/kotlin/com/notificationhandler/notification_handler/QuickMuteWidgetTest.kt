package com.notificationhandler.notification_handler

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProviderInfo
import android.content.ComponentName
import android.content.Context
import android.content.ContextWrapper
import android.content.SharedPreferences
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Rect
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.text.Spanned
import android.text.style.RelativeSizeSpan
import android.util.SizeF
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.Chronometer
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.ProgressBar
import android.widget.RemoteViews
import android.widget.TextView
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.After
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

@RunWith(AndroidJUnit4::class)
class QuickMuteWidgetTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val base = instrumentation.targetContext
    private val isolatedPrefsName = "quick-mute-widget-render-test"
    private val targetIds = listOf(R.id.quick_mute_target_1, R.id.quick_mute_target_2, R.id.quick_mute_target_3)

    private fun bounds(root: View, child: View) = Rect().also {
        child.getDrawingRect(it)
        (root as ViewGroup).offsetDescendantRectToMyCoords(child, it)
    }

    private fun label(root: View, index: Int): TextView = root.findViewById(targetIds[index])

    private fun assertNoRemovedContent(root: View) {
        fun check(view: View) {
            if (view is TextView) {
                assertNotEquals("Temporarily mute all notifications", view.text.toString())
            }
            assertFalse("The progress bar was removed", view is ProgressBar)
            if (view is ViewGroup) {
                for (index in 0 until view.childCount) check(view.getChildAt(index))
            }
        }
        check(root)
    }

    private fun context(scale: Float = 1f): Context {
        val config = Configuration(base.resources.configuration).apply { fontScale = scale }
        return object : ContextWrapper(base.createConfigurationContext(config)) {
            override fun getSharedPreferences(name: String, mode: Int): SharedPreferences =
                base.getSharedPreferences(isolatedPrefsName, mode)
        }
    }

    private fun measure(root: View, widthDp: Int, heightDp: Int, density: Float) {
        root.measure(
            View.MeasureSpec.makeMeasureSpec((widthDp * density).toInt(), View.MeasureSpec.EXACTLY),
            View.MeasureSpec.makeMeasureSpec((heightDp * density).toInt(), View.MeasureSpec.EXACTLY)
        )
        root.layout(0, 0, root.measuredWidth, root.measuredHeight)
    }

    @After
    fun cleanup() {
        assertTrue(base.getSharedPreferences(isolatedPrefsName, Context.MODE_PRIVATE).edit().clear().commit())
    }

    @Test
    fun widgetDefaultsToThreeByOneWithoutResizeHandles() {
        val info = AppWidgetManager.getInstance(base).installedProviders
            .first { it.provider == ComponentName(base, QuickMuteWidgetProvider::class.java) }
        val density = base.resources.displayMetrics.density
        assertEquals(3, info.targetCellWidth)
        assertEquals(1, info.targetCellHeight)
        assertEquals((180 * density).toInt(), info.minWidth)
        assertEquals((40 * density).toInt(), info.minHeight)
        assertEquals(AppWidgetProviderInfo.RESIZE_NONE, info.resizeMode)
    }

    @Test
    fun roundedCardHasConcentricBadgeAndThreeBalancedPresets() {
        instrumentation.runOnMainSync {
            val context = context()
            val density = context.resources.displayMetrics.density
            val root = QuickMuteWidgetProvider.render(context, null, true, heightDp = 70)
                .apply(context, FrameLayout(context))
            measure(root, 180, 70, density)
            val card = root.findViewById<View>(R.id.quick_mute_card)
            val rect = bounds(root, card)
            assertEquals(7 * density, rect.top.toFloat(), 1f)
            assertEquals(44 * density, rect.height().toFloat(), 1f)
            val radius = (card.background as GradientDrawable).cornerRadius
            assertEquals(16 * density, radius, 1f)
            val badge = root.findViewById<ImageView>(R.id.quick_mute_badge)
            val badgeBackground = badge.background as GradientDrawable
            assertEquals(GradientDrawable.RECTANGLE, badgeBackground.shape)
            assertEquals(badge.width, badge.height)
            val badgeRect = bounds(root, badge)
            assertEquals(5 * density, (badgeRect.top - rect.top).toFloat(), 1f)
            assertEquals(radius, badgeBackground.cornerRadius + badgeRect.top - rect.top, 1f)
            assertEquals(rect.exactCenterY(), badgeRect.exactCenterY(), 1f)
            val dividers = listOf(R.id.quick_mute_divider, R.id.quick_mute_divider_2)
                .map { bounds(root, root.findViewById(it)) }
            for ((index, divider) in dividers.withIndex()) {
                assertEquals(rect.exactCenterY(), divider.exactCenterY(), 1f)
                assertEquals(density, divider.width().toFloat(), 1f)
                val adjacent = listOf(bounds(root, label(root, index)), bounds(root, label(root, index + 1)))
                assertEquals(divider.left, adjacent.minOf { it.right })
                assertEquals(divider.right, adjacent.maxOf { it.left })
            }
            for (index in targetIds.indices) {
                val target = label(root, index)
                assertTrue(target.hasOnClickListeners())
                assertEquals(48 * density, target.height.toFloat(), 1f)
                assertEquals(label(root, 0).width.toFloat(), target.width.toFloat(), 1f)
                assertEquals(17 * density, target.textSize, 0.5f)
                assertFalse(Rect.intersects(bounds(root, target), badgeRect))
                val text = target.text as Spanned
                val suffix = text.getSpans(0, text.length, RelativeSizeSpan::class.java).single()
                assertTrue(suffix.sizeChange < 1f)
                assertEquals(if (index == 2) "hr" else "m",
                    text.subSequence(text.getSpanStart(suffix), text.getSpanEnd(suffix)).toString())
            }
            assertTrue(root.hasOnClickListeners())
        }
    }

    @Test
    fun eachPresetStartsTheDisplayedDurationAndExpiresAtItsBoundary() {
        val now = 1_700_000_000_000L
        val durations = mapOf("15m" to 900_000L, "30m" to 1_800_000L, "1hr" to 3_600_000L)
        val presets = QuickMuteWidgetProvider.presets
        assertEquals(3, presets.map { it.action }.distinct().size)
        for (preset in presets) {
            val end = now + durations.getValue(base.getString(preset.label))
            val payload = QuickMutePayload.change(QuickMutePayload.empty(), "start", now, preset.durationMs)
            assertNotNull(QuickMutePayload.activeMute(payload, end - 1))
            assertNull(QuickMutePayload.activeMute(payload, end))
        }
    }

    @Test
    fun overviewSizesUseActualHostPairsRatherThanUnrelatedMinima() {
        val options = Bundle().apply {
            putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 320)
            putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, 410)
            putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 250)
            putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 390)
        }
        val sizes = mutableSetOf<Pair<Int, Int>>()
        fun render(width: Int, height: Int): RemoteViews {
            sizes.add(width to height)
            return RemoteViews(base.packageName, R.layout.large_overview_widget)
        }
        OverviewWidgets.forHost(options, true, ::render)
        assertEquals(setOf(320 to 390, 410 to 250), sizes)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            sizes.clear()
            options.putParcelableArrayList(AppWidgetManager.OPTION_APPWIDGET_SIZES,
                arrayListOf(SizeF(384f, 410f), SizeF(415f, 320f)))
            OverviewWidgets.forHost(options, true, ::render)
            assertEquals(setOf(384 to 410, 415 to 320), sizes)
        }
    }

    @Test
    fun overviewActionsKeepTheirProportionsAcrossLauncherScalesAndShrinkOnReapply() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        instrumentation.runOnMainSync {
            val context = context()
            val density = context.resources.displayMetrics.density
            val now = System.currentTimeMillis()
            for (large in listOf(false, true)) {
                val layout = if (large) R.layout.large_overview_widget else R.layout.medium_overview_widget
                val slot = if (large) R.id.large_overview_controls else R.id.medium_overview_controls
                val root = RemoteViews(context.packageName, layout).apply(context, FrameLayout(context))
                val width = if (large) 384 else 340
                val height = if (large) 410 else 160
                val rowHeight = if (large) 72 else 64
                for (active in listOf(false, true)) {
                    val controls = QuickMuteWidgetProvider.render(context,
                        if (active) now + 45_296_000 else null, true, now, width, 48)
                    val views = RemoteViews(context.packageName, layout)
                    OverviewControls.attach(context, views, slot, controls, width, height, large)
                    views.reapply(context, root)
                    measure(root, width, height, density)
                    val target = label(root, 0)
                    val icon = root.findViewById<ImageView>(
                        if (active) R.id.quick_mute_stop else R.id.quick_mute_badge)
                    assertEquals(rowHeight * density, target.height.toFloat(), 1f)
                    assertEquals(34f * density * rowHeight / 48, icon.width.toFloat(), 1f)
                    assertEquals(icon.width, icon.height)
                    assertEquals(17f * density * rowHeight / 48, target.textSize, 1f)
                    assertTrue(target.layout.getLineWidth(0) <= target.width)
                    assertTrue(bounds(root, root.findViewById(slot)).contains(bounds(root, icon)))
                    if (active) {
                        val timer = root.findViewById<Chronometer>(R.id.quick_mute_button_countdown)
                        assertTrue(timer.paint.measureText(timer.text.toString()) <= timer.width)
                        assertFalse(Rect.intersects(bounds(root, timer), bounds(root, icon)))
                        timer.stop()
                    }
                }
                val compact = RemoteViews(context.packageName, layout)
                val shortHeight = if (large) 250 else 110
                OverviewControls.attach(context, compact, slot,
                    QuickMuteWidgetProvider.render(context, null, true, now, 226, 48), 250, shortHeight, large)
                compact.reapply(context, root)
                measure(root, 250, shortHeight, density)
                assertEquals(48 * density, root.findViewById<View>(slot).height.toFloat(), 1f)
                assertEquals(17 * density, label(root, 0).textSize, 1f)
            }
        }
    }

    @Test
    fun captionFitsBelowCardAndReappliesAcrossHostSizesAndErrors() {
        instrumentation.runOnMainSync {
            val context = context()
            val density = context.resources.displayMetrics.density
            val root = QuickMuteWidgetProvider.render(context, null, true)
                .apply(context, FrameLayout(context))
            val caption = root.findViewById<TextView>(R.id.quick_mute_caption)
            for (height in listOf(40, 56, 55, 70)) {
                val unavailable = height == 40 || height == 56
                val views = if (unavailable) QuickMuteWidgetProvider.unavailableViews(context, height)
                    else QuickMuteWidgetProvider.render(context, null, true, heightDp = height)
                views.reapply(context, root)
                measure(root, 180, height, density)
                assertEquals(unavailable, root.findViewById<View>(R.id.quick_mute_status).visibility == View.VISIBLE)
                assertEquals(!unavailable, root.findViewById<View>(R.id.quick_mute_buttons).visibility == View.VISIBLE)
                val card = bounds(root, root.findViewById(R.id.quick_mute_card))
                assertEquals(minOf(height, 44) * density, card.height().toFloat(), 1f)
                if (height < 56) {
                    assertEquals(View.GONE, caption.visibility)
                    assertEquals(root.height / 2f, card.exactCenterY(), 1f)
                } else {
                    assertEquals(View.VISIBLE, caption.visibility)
                    assertEquals("Quick Mute", caption.text.toString())
                    assertEquals(Gravity.CENTER_HORIZONTAL, caption.gravity and Gravity.HORIZONTAL_GRAVITY_MASK)
                    val text = bounds(root, caption)
                    assertEquals(root.width / 2f, text.exactCenterX(), 1f)
                    assertTrue(text.top >= card.bottom && text.bottom <= root.height)
                    assertTrue(caption.layout.height <= caption.height)
                    assertEquals(0, caption.layout.getEllipsisCount(0))
                }
            }
        }
    }

    @Test
    fun countdownAndStopShareOneActionAndStatesReapplyCleanly() {
        instrumentation.runOnMainSync {
            val context = context()
            assertTrue(context.getSharedPreferences("notiflow_theme", Context.MODE_PRIVATE)
                .edit().putString("mode", "light").commit())
            val parent = FrameLayout(context)
            val now = System.currentTimeMillis()
            val root = QuickMuteWidgetProvider.render(context, now + 900_000, true, now, 180)
                .apply(context, parent)
            assertEquals("+15m", label(root, 0).text.toString())
            val endTarget = root.findViewById<View>(R.id.quick_mute_end)
            val countdown = endTarget.findViewById<Chronometer>(R.id.quick_mute_button_countdown)
            val stop = endTarget.findViewById<ImageView>(R.id.quick_mute_stop)
            assertEquals(View.VISIBLE, endTarget.visibility)
            assertTrue(endTarget.hasOnClickListeners())
            assertEquals("End now", endTarget.contentDescription)
            assertEquals(Color.parseColor("#93000A"), countdown.currentTextColor)
            measure(root, 180, 70, context.resources.displayMetrics.density)
            val card = root.findViewById<View>(R.id.quick_mute_card)
            val inset = bounds(root, stop).top - bounds(root, card).top
            assertEquals(GradientDrawable.RECTANGLE, (stop.background as GradientDrawable).shape)
            assertEquals((card.background as GradientDrawable).cornerRadius,
                (stop.background as GradientDrawable).cornerRadius + inset, 1f)
            assertEquals(Color.parseColor("#FFDAD6"), (stop.background as GradientDrawable).color!!.defaultColor)
            assertEquals(View.GONE, root.findViewById<View>(R.id.quick_mute_badge).visibility)
            assertEquals(View.GONE, label(root, 1).visibility)
            assertEquals(View.GONE, label(root, 2).visibility)
            assertEquals(View.GONE, root.findViewById<View>(R.id.quick_mute_divider_2).visibility)
            assertNoRemovedContent(root)

            QuickMuteWidgetProvider.render(context, null, false).reapply(context, root)
            assertEquals("Set up", label(root, 0).text.toString())
            assertEquals("Set up", root.findViewById<View>(R.id.quick_mute_target_1).contentDescription)
            assertEquals(View.GONE, endTarget.visibility)
            assertEquals(View.GONE, root.findViewById<View>(R.id.quick_mute_divider).visibility)
            assertNoRemovedContent(root)

            QuickMuteWidgetProvider.render(context, null, true, widthDp = 180).reapply(context, root)
            assertEquals(listOf("15m", "30m", "1hr"), targetIds.indices.map { label(root, it).text.toString() })
            assertEquals(listOf("15m", "30m", "1hr"),
                targetIds.map { root.findViewById<View>(it).contentDescription })
            assertEquals(View.GONE, endTarget.visibility)
            assertEquals(View.VISIBLE, label(root, 1).visibility)
            assertEquals(View.VISIBLE, label(root, 2).visibility)
            assertEquals(View.VISIBLE, root.findViewById<View>(R.id.quick_mute_divider_2).visibility)
            assertEquals(View.VISIBLE, root.findViewById<View>(R.id.quick_mute_badge).visibility)
            assertEquals(View.VISIBLE, root.findViewById<View>(R.id.quick_mute_divider).visibility)
            assertNoRemovedContent(root)

            QuickMuteWidgetProvider.render(context, now + 1_800_000, true, now, 180).reapply(context, root)
            assertEquals(View.VISIBLE, endTarget.visibility)
            assertEquals(View.GONE, label(root, 2).visibility)
            assertEquals(View.GONE, root.findViewById<View>(R.id.quick_mute_divider_2).visibility)
            assertEquals("End now", endTarget.contentDescription)
            root.findViewById<Chronometer>(R.id.quick_mute_button_countdown).stop()
        }
    }

    @Test
    fun controlsFitLauncherSizesWithBothThemesAndLargeText() {
        instrumentation.runOnMainSync {
            for (dark in listOf(false, true)) for (scale in listOf(1f, 1.3f, 2f)) {
                val context = context(scale)
                assertTrue(context.getSharedPreferences("notiflow_theme", Context.MODE_PRIVATE)
                    .edit().putString("mode", if (dark) "dark" else "light").commit())
                for (state in listOf("idle", "active", "setup"))
                    for (width in listOf(110, 150, 180, 200, 250, 320, 500))
                        for (height in listOf(40, 70, 110, 180)) {
                    val active = state == "active"
                    val now = System.currentTimeMillis()
                    val root = QuickMuteWidgetProvider.render(
                        context, if (active) now + 45_296_000 else null, state != "setup",
                        now, width, height
                    ).apply(context, FrameLayout(context))
                    val density = context.resources.displayMetrics.density
                    measure(root, width, height, density)
                    assertNoRemovedContent(root)
                    val card = bounds(root, root.findViewById(R.id.quick_mute_card))
                    assertEquals(minOf(height, 44) * density, card.height().toFloat(), 1f)
                    val caption = root.findViewById<TextView>(R.id.quick_mute_caption)
                    assertEquals(if (height == 40) View.GONE else View.VISIBLE, caption.visibility)
                    if (caption.visibility == View.VISIBLE) {
                        assertTrue(caption.layout.height <= caption.height)
                        assertEquals(0, caption.layout.getEllipsisCount(0))
                    }
                    assertEquals(View.GONE, root.findViewById<View>(R.id.quick_mute_status).visibility)

                    val badge = root.findViewById<ImageView>(R.id.quick_mute_badge)
                    assertEquals(state == "idle" && width >= 180, badge.visibility == View.VISIBLE)
                    if (badge.visibility == View.VISIBLE) {
                        assertTrue(card.contains(bounds(root, badge)))
                        assertEquals(Color.parseColor(if (dark) "#DEE7BF" else "#414D2E"),
                            (badge.background as GradientDrawable).color!!.defaultColor)
                    }
                    assertEquals(state == "idle", label(root, 1).visibility == View.VISIBLE)
                    assertEquals(state == "idle", label(root, 2).visibility == View.VISIBLE)
                    assertEquals(state == "idle",
                        root.findViewById<View>(R.id.quick_mute_divider_2).visibility == View.VISIBLE)
                    for (index in targetIds.indices) {
                        val target = label(root, index)
                        if (target.visibility != View.VISIBLE) continue
                        assertTrue(target.hasOnClickListeners())
                        if (state == "idle") {
                            val available = card.width() - (if (badge.visibility == View.VISIBLE) 41 else 2) * density
                            assertEquals(available / 3f, target.width.toFloat(), 2f)
                        } else {
                            assertTrue(target.width >= 48 * density - 1)
                        }
                        assertTrue("Label fits at $width x $height dp/$scale/$state",
                            target.layout.getLineEnd(0) == target.text.length &&
                                target.layout.getLineWidth(0) <= target.width &&
                                target.layout.height <= card.height())
                        if (active) {
                            assertEquals(if (width < 180) "+15" else "+15m", target.text.toString())
                            assertEquals("+15m", target.contentDescription)
                        }
                    }

                    val end = root.findViewById<View>(R.id.quick_mute_end)
                    assertEquals(active, end.visibility == View.VISIBLE)
                    if (active) {
                        assertTrue(end.hasOnClickListeners())
                        assertEquals("End now", end.contentDescription)
                        val timer = root.findViewById<Chronometer>(R.id.quick_mute_button_countdown)
                        assertEquals(Color.parseColor(if (dark) "#FFDAD6" else "#93000A"), timer.currentTextColor)
                        assertTrue("Countdown ${timer.text} fits at $width x $height dp/$scale",
                            timer.paint.measureText(timer.text.toString()) <= timer.width &&
                                timer.layout.height <= card.height())
                        val stop = root.findViewById<ImageView>(R.id.quick_mute_stop)
                        assertEquals(width >= 150, stop.visibility == View.VISIBLE)
                        if (stop.visibility == View.VISIBLE) {
                            val stopRect = bounds(root, stop)
                            assertTrue(card.contains(stopRect))
                            assertFalse(Rect.intersects(stopRect, bounds(root, timer)))
                        }
                        timer.stop()
                    }
                    if (scale == 1f && width == 200 && height == 180 && state != "setup" &&
                        InstrumentationRegistry.getArguments().getString("captureWidgetPreviews") == "true") {
                        val bitmap = Bitmap.createBitmap(root.width, root.height, Bitmap.Config.ARGB_8888)
                        root.draw(Canvas(bitmap))
                        File(base.cacheDir, "quick-mute-preview-${if (dark) "dark" else "light"}-$state.png")
                            .outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
                        bitmap.recycle()
                    }
                }
            }
        }
    }

    @Test
    fun roomyHostsAllowLargerTextScalingWithoutOverflow() {
        instrumentation.runOnMainSync {
            val largeText = context(2.0f)
            val density = largeText.resources.displayMetrics.density
            val compactRoot = QuickMuteWidgetProvider.render(largeText, null, true, widthDp = 180, heightDp = 70)
                .apply(largeText, FrameLayout(largeText))
            measure(compactRoot, 180, 70, density)
            val roomyRoot = QuickMuteWidgetProvider.render(largeText, null, true, widthDp = 320, heightDp = 110)
                .apply(largeText, FrameLayout(largeText))
            measure(roomyRoot, 320, 110, density)
            val compactTarget = label(compactRoot, 0)
            val roomyTarget = label(roomyRoot, 0)
            assertTrue(roomyTarget.textSize > compactTarget.textSize)
            assertTrue(roomyTarget.textSize >= 17f * 1.4f * density)
            assertTrue(roomyTarget.layout.getLineWidth(0) <= roomyTarget.width)
        }
    }
}
