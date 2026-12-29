package com.notificationhandler.notification_handler

import android.app.PendingIntent
import android.content.Context
import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.drawable.Icon
import android.os.Build
import android.util.TypedValue.COMPLEX_UNIT_DIP
import android.widget.RemoteViews

internal object MediumOverviewWidget {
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
        val views = RemoteViews(context.packageName, R.layout.medium_overview_widget)
        val ink = context.getColor(if (dark) R.color.quick_mute_pistachio else R.color.quick_mute_olive)
        views.setInt(R.id.medium_overview_root, "setBackgroundResource",
            if (dark) R.drawable.quick_mute_widget_background_dark else R.drawable.quick_mute_widget_background_light)
        views.setInt(R.id.medium_overview_divider, "setBackgroundColor", ink)
        views.setInt(R.id.medium_overview_rule, "setBackgroundColor", ink)
        views.setOnClickPendingIntent(R.id.medium_overview_root, openIntent)

        // Grow from the compact 250 × 110 layout to the 340 × 160 phone layout
        // using only the space left above Quick Mute and the 1 dp separator.
        val metricHeight = heightDp - OverviewControls.heightDp(widthDp, heightDp, isLarge = false) - 1
        val growth = minOf((widthDp - 250) / 90f, (metricHeight - 61) / 34f).coerceIn(0f, 1.5f)
        val numberDp = 24f + 8f * growth
        val labelDp = 13f + 3f * growth
        val scale = minOf(context.resources.configuration.fontScale,
            (metricHeight - 6f) / (1.3f * (numberDp + labelDp)))
            .coerceIn(0.9f, 1.5f)
        val iconDp = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) 20f + 7f * growth else 20f
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            for (id in listOf(R.id.medium_overview_apps_icon, R.id.medium_overview_digest_icon)) {
                views.setViewLayoutWidth(id, iconDp, COMPLEX_UNIT_DIP)
                views.setViewLayoutHeight(id, iconDp, COMPLEX_UNIT_DIP)
            }
            // Keep the labels aligned when one side shows a number and the other a short phrase.
            for (id in listOf(R.id.medium_overview_apps_headline, R.id.medium_overview_digest_headline)) {
                views.setViewLayoutHeight(id, 1.3f * numberDp * scale, COMPLEX_UNIT_DIP)
            }
            views.setViewLayoutHeight(R.id.medium_overview_divider, 32f + 12f * growth, COMPLEX_UNIT_DIP)
        }
        val column = widthDp.coerceAtLeast(180) / 2f - 6f
        val paint = Paint().apply { typeface = Typeface.DEFAULT_BOLD }
        fun fit(text: String, size: Float, available: Float): Float {
            paint.textSize = size * scale
            return paint.textSize * minOf(1f, available / paint.measureText(text))
        }
        val digestLabel = context.getString(
            if (data.unreadCount == 0) R.string.medium_overview_digest_name else R.string.medium_overview_digest
        )
        views.setTextViewText(R.id.medium_overview_digest_label, digestLabel)
        val labelSize = minOf(
            fit(context.getString(R.string.medium_overview_apps), labelDp, column),
            fit(digestLabel, labelDp, column)
        )

        fun metric(
            target: Int, icon: Int, image: Int, value: Int, label: Int,
            count: Int?, empty: Int, action: Int, intent: PendingIntent
        ) {
            val (text, size) = when (count) {
                null -> context.getString(R.string.medium_overview_unavailable) to (14f + 4f * growth)
                0 -> context.getString(empty) to (17f + 4f * growth)
                else -> count.toString() to numberDp
            }
            views.setImageViewIcon(icon, Icon.createWithResource(context, image).setTint(ink))
            views.setTextViewText(value, text)
            views.setTextColor(value, ink)
            views.setTextColor(label, ink)
            views.setTextViewTextSize(value, COMPLEX_UNIT_DIP, fit(text, size, column - iconDp - 6f))
            views.setTextViewTextSize(label, COMPLEX_UNIT_DIP, labelSize)
            views.setContentDescription(target, context.getString(action, count?.toString() ?: text))
            views.setOnClickPendingIntent(target, intent)
        }
        metric(
            R.id.medium_overview_apps, R.id.medium_overview_apps_icon, R.drawable.medium_overview_muted_apps,
            R.id.medium_overview_apps_count, R.id.medium_overview_apps_label,
            data.mutedCount, R.string.medium_overview_apps_empty, R.string.medium_overview_apps_action, appsIntent
        )
        metric(
            R.id.medium_overview_digest, R.id.medium_overview_digest_icon, R.drawable.medium_overview_digest,
            R.id.medium_overview_digest_count, R.id.medium_overview_digest_label,
            data.unreadCount, R.string.medium_overview_digest_empty, R.string.medium_overview_digest_action, digestIntent
        )
        OverviewControls.attach(
            context, views, R.id.medium_overview_controls, controls, widthDp, heightDp, isLarge = false
        )
        return views
    }
}
