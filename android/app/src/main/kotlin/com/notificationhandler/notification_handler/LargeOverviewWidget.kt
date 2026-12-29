package com.notificationhandler.notification_handler

import android.app.PendingIntent
import android.content.Context
import android.graphics.Typeface
import android.graphics.drawable.Icon
import android.os.Build
import android.text.SpannableString
import android.text.Spanned
import android.text.format.DateFormat
import android.text.format.DateUtils
import android.text.style.RelativeSizeSpan
import android.text.style.StyleSpan
import android.util.TypedValue.COMPLEX_UNIT_DIP
import android.view.View
import android.widget.RemoteViews
import java.util.Date
import kotlin.math.ceil
import kotlin.math.roundToInt

internal object LargeOverviewWidget {
    private class Sizes(context: Context, width: Int, height: Int) {
        private val controls = OverviewControls.heightDp(width, height, isLarge = true)
        // Interpolate between the compact 250dp host and a roomy 410dp host, excluding controls.
        private val growth = ((height - controls - 202) / 136f).coerceIn(0f, 1f)
        private val limit = minOf((width - 16) / 198f, height / 210f).coerceIn(1f, 2f)
        private val fontScale = context.resources.configuration.fontScale.coerceAtLeast(1f)
        val scale = ((1f + 0.3f * growth) * fontScale).coerceAtMost(limit)
        private fun size(compact: Int, roomy: Int) = (compact + growth * (roomy - compact)).roundToInt()
        private fun textHeight(dp: Int) = ceil(dp * scale).toInt()

        val metric = maxOf(size(48, 68), textHeight(42) + 6)
        val heading = maxOf(size(26, 34), textHeight(24))
        val next = maxOf(size(22, 42), textHeight(18))
        val icon = size(20, 30)
        // Exclude the 11dp outer padding and 1dp below the status strip. Trim row padding
        // before dropping apps at larger font scales, allowing for pixel rounding.
        val available = height - controls - metric - heading - next - 12
        private val row = minOf(size(22, 42), (available - 3) / 3)
            .coerceAtLeast(maxOf(icon + 2, textHeight(17) + 1))
        val capacity = ((available - 3) / row).coerceIn(0, 3)

        fun applyTo(views: RemoteViews) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                views.setViewLayoutHeight(R.id.large_overview_silenced, metric.toFloat(), COMPLEX_UNIT_DIP)
                views.setViewLayoutHeight(R.id.large_overview_digest, metric.toFloat(), COMPLEX_UNIT_DIP)
                views.setViewLayoutHeight(R.id.large_overview_metric_divider, size(28, 40).toFloat(), COMPLEX_UNIT_DIP)
                views.setViewLayoutHeight(R.id.large_overview_app_heading, heading.toFloat(), COMPLEX_UNIT_DIP)
                views.setViewLayoutHeight(R.id.large_overview_next_strip, next.toFloat(), COMPLEX_UNIT_DIP)
            }
        }

        fun applyRow(context: Context, views: RemoteViews) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                views.setViewLayoutHeight(R.id.large_overview_app_row, row.toFloat(), COMPLEX_UNIT_DIP)
                views.setViewLayoutHeight(R.id.large_overview_icon, icon.toFloat(), COMPLEX_UNIT_DIP)
                views.setViewLayoutWidth(R.id.large_overview_icon, icon.toFloat(), COMPLEX_UNIT_DIP)
            } else {
                val padding = (row - maxOf(20, textHeight(17))) * context.resources.displayMetrics.density / 2
                views.setViewPadding(R.id.large_overview_app_row, 0, padding.toInt(), 0, padding.toInt())
            }
        }
    }

    fun render(
        context: Context,
        data: WidgetOverview,
        dark: Boolean,
        widthDp: Int,
        heightDp: Int,
        controls: RemoteViews,
        appsIntent: PendingIntent,
        digestIntent: PendingIntent,
        openIntent: PendingIntent
    ): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.large_overview_widget)
        val ink = context.getColor(if (dark) R.color.quick_mute_pistachio else R.color.quick_mute_olive)
        views.setInt(R.id.large_overview_root, "setBackgroundResource",
            if (dark) R.drawable.quick_mute_widget_background_dark else R.drawable.quick_mute_widget_background_light)
        val tint = if (dark) R.drawable.quick_mute_widget_badge_light else R.drawable.quick_mute_widget_badge_dark
        views.setInt(R.id.large_overview_metrics, "setBackgroundResource", tint)
        views.setInt(R.id.large_overview_next_strip, "setBackgroundResource", tint)
        views.setInt(R.id.large_overview_metric_divider, "setBackgroundColor", ink)
        views.setOnClickPendingIntent(R.id.large_overview_root, openIntent)
        views.setOnClickPendingIntent(R.id.large_overview_apps, appsIntent)

        val sizes = Sizes(context, widthDp, heightDp)
        sizes.applyTo(views)
        fun RemoteViews.text(id: Int, label: CharSequence, size: Float = 12f) {
            setTextViewText(id, label)
            setTextColor(id, ink)
            setTextViewTextSize(id, COMPLEX_UNIT_DIP, size * sizes.scale)
        }
        fun show(id: Int, visible: Boolean) {
            views.setViewVisibility(id, if (visible) View.VISIBLE else View.GONE)
        }
        val unavailable = context.getString(R.string.large_overview_unavailable)
        fun describe(label: String, count: Int?) = context.getString(
            R.string.large_overview_metric_description, label, count?.toString() ?: unavailable
        )
        fun metric(
            id: Int, labelId: Int, count: Int?, emptyId: Int, intent: PendingIntent, emptyLabelId: Int = labelId
        ) {
            val label = context.getString(labelId)
            val caption = if (count == 0) context.getString(emptyLabelId) else label
            val value = when (count) {
                null -> unavailable
                0 -> context.getString(emptyId)
                else -> count.toString()
            }
            val text = SpannableString("$value\n$caption").apply {
                val size = if (count == null || count == 0) 1.1f else minOf(1.85f, 12f / value.length)
                setSpan(RelativeSizeSpan(size), 0, value.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                setSpan(StyleSpan(Typeface.BOLD), 0, value.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            }
            views.text(id, text)
            views.setContentDescription(id, describe(label, count))
            views.setOnClickPendingIntent(id, intent)
        }
        metric(R.id.large_overview_silenced, R.string.large_overview_silenced, data.silencedToday,
            R.string.large_overview_none_yet, openIntent)
        metric(R.id.large_overview_digest, R.string.large_overview_unread, data.unreadCount,
            R.string.large_overview_caught_up, digestIntent, R.string.large_overview_digest)
        show(R.id.large_overview_muted_count, data.mutedCount != 0)
        views.text(R.id.large_overview_muted_count,
            data.mutedCount?.toString() ?: context.getString(R.string.large_overview_unknown), 19f)
        val mutedLabel = context.getString(R.string.large_overview_muted)
        views.text(R.id.large_overview_muted_label, mutedLabel, 13f)
        views.setContentDescription(R.id.large_overview_muted_label, describe(mutedLabel, data.mutedCount))

        val clock = DateFormat.getTimeFormat(context)
        fun time(ms: Long): String {
            val hour = clock.format(Date(ms))
            if (DateUtils.isToday(ms)) return hour
            val flags = if (ms - System.currentTimeMillis() < 7 * DateUtils.DAY_IN_MILLIS) {
                DateUtils.FORMAT_SHOW_WEEKDAY or DateUtils.FORMAT_ABBREV_WEEKDAY
            } else DateUtils.FORMAT_SHOW_DATE or DateUtils.FORMAT_ABBREV_MONTH
            return "${DateUtils.formatDateTime(context, ms, flags)} $hour"
        }

        val count = data.mutedCount ?: 0
        val apps = data.mutedApps.take(minOf(count, sizes.capacity))
        views.removeAllViews(R.id.large_overview_rows)
        for (app in apps) {
            val row = RemoteViews(context.packageName, R.layout.large_overview_widget_app)
            sizes.applyRow(context, row)
            if (app.icon != null) {
                row.setImageViewBitmap(R.id.large_overview_icon, app.icon)
            } else {
                row.setImageViewIcon(R.id.large_overview_icon,
                    Icon.createWithResource(context, R.drawable.quick_mute_widget_bell).setTint(ink))
            }
            row.text(R.id.large_overview_name, app.name.ifBlank { context.getString(R.string.large_overview_app) }, 13f)
            row.text(R.id.large_overview_end, app.endMs?.let {
                context.getString(R.string.large_overview_until, time(it))
            } ?: context.getString(R.string.large_overview_no_end))
            views.addView(R.id.large_overview_rows, row)
        }
        show(R.id.large_overview_rows, apps.isNotEmpty())
        show(R.id.large_overview_more, apps.isNotEmpty() && count > apps.size)
        views.text(R.id.large_overview_more, context.getString(R.string.large_overview_more, count - apps.size))
        show(R.id.large_overview_empty, apps.isEmpty() && sizes.available >= 16 * sizes.scale)
        views.text(R.id.large_overview_empty, when (data.mutedCount) {
            null -> unavailable
            0 -> context.getString(R.string.large_overview_none)
            else -> context.getString(R.string.large_overview_see_apps)
        })

        val next = data.nextChange
        show(R.id.large_overview_next, next != null)
        show(R.id.large_overview_change, next != null)
        views.text(R.id.large_overview_next, context.getString(R.string.large_overview_next))
        if (next == null) {
            views.text(R.id.large_overview_change, "")
            views.text(R.id.large_overview_next_name, context.getString(
                if (data.mutedCount == null) R.string.large_overview_schedule_unavailable
                else R.string.large_overview_no_changes
            ))
        } else {
            val today = DateUtils.isToday(next.atMs)
            val action = when {
                next.willMute && today -> R.string.large_overview_mutes
                next.willMute -> R.string.large_overview_mutes_day
                today -> R.string.large_overview_unmutes
                else -> R.string.large_overview_unmutes_day
            }
            views.text(R.id.large_overview_next_name, next.name.ifBlank { context.getString(R.string.large_overview_app) })
            val whenText = time(next.atMs)
            val status = SpannableString(context.getString(action, whenText)).apply {
                val start = indexOf(whenText)
                setSpan(StyleSpan(Typeface.BOLD), start, start + whenText.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            }
            views.text(R.id.large_overview_change, status)
        }
        OverviewControls.attach(context, views, R.id.large_overview_controls, controls, widthDp, heightDp, isLarge = true)
        return views
    }
}
