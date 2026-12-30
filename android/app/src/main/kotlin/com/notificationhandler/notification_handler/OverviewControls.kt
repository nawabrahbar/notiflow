package com.notificationhandler.notification_handler

import android.content.Context
import android.os.Build
import android.util.TypedValue.COMPLEX_UNIT_DIP
import android.widget.RemoteViews
import kotlin.math.roundToInt

/** Keep the action row proportional to the overview, not the standalone 3×1 card. */
internal object OverviewControls {
    fun heightDp(widthDp: Int, heightDp: Int, isLarge: Boolean): Int {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return 48
        val widthBudget = widthDp * 48f / 256
        val heightBudget = if (isLarge) heightDp * 48f / 256 else heightDp * 0.4f
        return minOf(widthBudget, heightBudget).roundToInt().coerceIn(48, if (isLarge) 72 else 64)
    }

    fun attach(
        context: Context, views: RemoteViews, slot: Int, controls: RemoteViews,
        widthDp: Int, heightDp: Int, isLarge: Boolean
    ) {
        val height = this.heightDp(widthDp, heightDp, isLarge)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            // Always reset the slot on reapply, including when moving to a smaller host.
            views.setViewLayoutHeight(slot, height.toFloat(), COMPLEX_UNIT_DIP)
            if (height > 48) {
                val scale = height / 48f
                val fontScale = QuickMuteWidgetProvider.effectiveFontScale(
                    context.resources.configuration.fontScale, widthDp, height
                )
                val textScale = scale * fontScale
                controls.setViewLayoutHeight(R.id.quick_mute_row, height.toFloat(), COMPLEX_UNIT_DIP)
                val presetSize = minOf(17f * textScale, height * 0.5f)
                for (preset in QuickMuteWidgetProvider.presets) {
                    controls.setTextViewTextSize(preset.target, COMPLEX_UNIT_DIP, presetSize)
                }
                controls.setTextViewTextSize(
                    R.id.quick_mute_button_countdown,
                    COMPLEX_UNIT_DIP,
                    minOf(19f * textScale, height * 0.52f)
                )
                controls.setTextViewTextSize(
                    R.id.quick_mute_status,
                    COMPLEX_UNIT_DIP,
                    minOf(12f * textScale, height * 0.36f)
                )
                for (divider in listOf(R.id.quick_mute_divider, R.id.quick_mute_divider_2)) {
                    controls.setViewLayoutHeight(divider, 18f * scale, COMPLEX_UNIT_DIP)
                }
                fun icon(id: Int, edge: Int, paddingDp: Int) {
                    val pad = (paddingDp * scale * context.resources.displayMetrics.density).roundToInt()
                    controls.setViewLayoutWidth(id, 34f * scale, COMPLEX_UNIT_DIP)
                    controls.setViewLayoutHeight(id, 34f * scale, COMPLEX_UNIT_DIP)
                    controls.setViewLayoutMargin(id, edge, 5f * scale, COMPLEX_UNIT_DIP)
                    controls.setViewPadding(id, pad, pad, pad, pad)
                }
                icon(R.id.quick_mute_badge, RemoteViews.MARGIN_START, 7)
                icon(R.id.quick_mute_stop, RemoteViews.MARGIN_END, 11)
            }
        }
        views.removeAllViews(slot)
        views.addView(slot, controls)
    }
}
