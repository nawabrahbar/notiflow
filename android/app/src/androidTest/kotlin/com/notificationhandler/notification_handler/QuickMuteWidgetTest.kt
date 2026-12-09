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
import android.view.View
import android.view.ViewGroup
import android.widget.Chronometer
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.ProgressBar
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
    private val buttonIds = listOf(R.id.quick_mute_button_1, R.id.quick_mute_button_2)

    private fun label(root: View, index: Int): TextView =
        root.findViewById<View>(buttonIds[index]).findViewById(R.id.quick_mute_button_label)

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

    private fun assertNoPresetIcons(root: View) {
        for (id in buttonIds) {
            val button = root.findViewById<View>(id)
            if (button.visibility == View.VISIBLE) {
                button.findViewById<View>(R.id.quick_mute_button_icon)?.let {
                    assertEquals(View.GONE, it.visibility)
                }
            }
        }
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
    fun compactCardHasFourDpPaddingAndMatchingCornerRadius() {
        instrumentation.runOnMainSync {
            val context = context()
            val density = context.resources.displayMetrics.density
            val root = QuickMuteWidgetProvider.render(context, null, true, heightDp = 70)
                .apply(context, FrameLayout(context))
            measure(root, 180, 70, density)
            val card = root.findViewById<View>(R.id.quick_mute_card)
            val expectedPadding = (4 * density).toInt()
            assertEquals(expectedPadding, card.paddingLeft)
            assertEquals(expectedPadding, card.paddingTop)
            assertEquals(expectedPadding, card.paddingRight)
            assertEquals(expectedPadding, card.paddingBottom)
            assertEquals((56 * density).toInt(), card.height)

            val rootRadius = (card.background as GradientDrawable).cornerRadius
            assertEquals(12 * density, rootRadius, 0.1f)
            for (id in buttonIds) {
                val button = root.findViewById<View>(id)
                assertEquals(card.height - card.paddingTop - card.paddingBottom, button.height)
                assertEquals(rootRadius, (button.background as GradientDrawable).cornerRadius, 0.1f)
            }
        }
    }

    @Test
    fun countdownUsesRedEndNowButtonAndStatesReapplyCleanly() {
        instrumentation.runOnMainSync {
            val context = context()
            assertTrue(context.getSharedPreferences("notiflow_theme", Context.MODE_PRIVATE)
                .edit().putString("mode", "light").commit())
            val parent = FrameLayout(context)
            val now = System.currentTimeMillis()
            val root = QuickMuteWidgetProvider.render(context, now + 900_000, true, now, 180)
                .apply(context, parent)
            assertEquals("+15m", label(root, 0).text.toString())
            val endButton = root.findViewById<View>(R.id.quick_mute_button_2)
            val countdown = endButton.findViewById<Chronometer>(R.id.quick_mute_button_countdown)
            assertNotNull(countdown)
            assertEquals(View.VISIBLE, countdown.visibility)
            assertEquals("End now", endButton.contentDescription)
            assertEquals(Color.parseColor("#93000A"), countdown.currentTextColor)
            assertEquals(Color.parseColor("#FFDAD6"),
                (endButton.background as GradientDrawable).color!!.defaultColor)
            assertNoPresetIcons(root)
            assertNoRemovedContent(root)

            QuickMuteWidgetProvider.render(context, null, false).reapply(context, root)
            assertEquals("Set up", label(root, 0).text.toString())
            assertEquals("Set up", root.findViewById<View>(R.id.quick_mute_button_1).contentDescription)
            assertEquals(View.GONE, endButton.visibility)
            assertNoRemovedContent(root)

            QuickMuteWidgetProvider.render(context, null, true, widthDp = 180).reapply(context, root)
            assertEquals(listOf("15m", "30m"), buttonIds.indices.map { label(root, it).text.toString() })
            assertEquals(listOf("15m", "30m"),
                buttonIds.map { root.findViewById<View>(it).contentDescription })
            assertNoRemovedContent(root)

            QuickMuteWidgetProvider.render(context, now + 1_800_000, true, now, 180).reapply(context, root)
            assertEquals(View.VISIBLE,
                root.findViewById<Chronometer>(R.id.quick_mute_button_countdown).visibility)
            assertEquals("End now",
                root.findViewById<View>(R.id.quick_mute_button_2).contentDescription)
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
                        context, if (active) now + 3_600_000 else null, state != "setup",
                        now, width, height
                    ).apply(context, FrameLayout(context))
                    val density = context.resources.displayMetrics.density
                    measure(root, width, height, density)
                    assertNoRemovedContent(root)
                    val card = root.findViewById<ViewGroup>(R.id.quick_mute_card)
                    assertEquals((4 * density).toInt(), card.paddingLeft)
                    assertEquals((4 * density).toInt(), card.paddingTop)
                    assertEquals((minOf(height, 56) * density).toInt(), card.height)
                    assertEquals(View.GONE, root.findViewById<View>(R.id.quick_mute_status).visibility)

                    for (index in buttonIds.indices) {
                        val button = root.findViewById<View>(buttonIds[index])
                        if (button.visibility != View.VISIBLE) continue
                        val rect = Rect()
                        button.getDrawingRect(rect)
                        card.offsetDescendantRectToMyCoords(button, rect)
                        assertTrue("Control fits at $width x $height dp/$scale/$state",
                            rect.top >= card.paddingTop &&
                                rect.bottom <= card.height - card.paddingBottom &&
                                rect.left >= card.paddingLeft &&
                                rect.right <= card.width - card.paddingRight)
                        val buttonBackground = button.background as GradientDrawable
                        assertEquals((12 * density), buttonBackground.cornerRadius, 0.1f)

                        if (state == "active" && index == 1) {
                            assertEquals("End now", button.contentDescription)
                            val timer = button.findViewById<Chronometer>(
                                R.id.quick_mute_button_countdown)
                            assertNotNull(timer)
                            assertEquals(View.VISIBLE, timer.visibility)
                            assertEquals(Color.parseColor(if (dark) "#FFDAD6" else "#93000A"),
                                timer.currentTextColor)
                            assertTrue("Countdown fits at $width x $height dp/$scale",
                                timer.paint.measureText(timer.text.toString()) <= timer.width)
                            val timerRect = Rect()
                            timer.getDrawingRect(timerRect)
                            card.offsetDescendantRectToMyCoords(timer, timerRect)
                            assertTrue("Countdown remains visible at $width x $height dp/$scale",
                                timerRect.top >= card.paddingTop &&
                                    timerRect.bottom <= card.height - card.paddingBottom)
                        } else {
                            val label = label(root, index)
                            assertEquals(View.VISIBLE, label.visibility)
                            val labelRect = Rect()
                            label.getDrawingRect(labelRect)
                            card.offsetDescendantRectToMyCoords(label, labelRect)
                            assertTrue("Label remains visible at $width x $height dp/$scale/$state",
                                labelRect.top >= card.paddingTop &&
                                    labelRect.bottom <= card.height - card.paddingBottom)
                            if (state == "active") {
                                assertEquals(if (width < 180) "+15" else "+15m", label.text.toString())
                                assertEquals("+15m", button.contentDescription)
                            }
                            assertTrue("Label fits at $width x $height dp/$scale/$state",
                                label.paint.measureText(label.text.toString()) <=
                                    label.width - label.compoundPaddingLeft - label.compoundPaddingRight)
                            if (state == "idle") {
                                val icon = button.findViewById<ImageView>(R.id.quick_mute_button_icon)
                                val iconVisible = width >= 150 && scale <= 1.3f
                                assertEquals(if (iconVisible) View.VISIBLE else View.GONE, icon.visibility)
                            }
                        }
                    }

                    if (active) {
                        val timer = root.findViewById<Chronometer>(R.id.quick_mute_button_countdown)
                        assertEquals(View.VISIBLE, timer.visibility)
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
}
