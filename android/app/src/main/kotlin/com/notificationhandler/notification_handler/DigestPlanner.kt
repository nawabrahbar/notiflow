package com.notificationhandler.notification_handler

import java.util.Calendar
import java.util.Locale
import java.util.TimeZone
import kotlin.math.abs

/**
 * Pure Catch-Up Digest decisions (no Android dependencies) so they can be unit tested:
 * snooze vs cancel, re-snoozing after rule edits, scheduled daily/weekly slot calculations,
 * and notification wording.
 */
object DigestPlanner {
    const val MINUTE_MS = 60_000L
    /** Snooze length used to hand a held notification back right away. */
    const val RELEASE_NOW_MS = 1_000L
    /** Small delay so originals returning together produce one notification. */
    const val SETTLE_MS = 15_000L
    /** Windows whose digest falls due within this span of each other are combined. */
    const val COMBINE_MS = 3 * MINUTE_MS
    /** A due digest is never held back longer than this to wait for another window. */
    const val MAX_COMBINE_WAIT_MS = 10 * MINUTE_MS

    const val DEFAULT_MORNING_MINUTES = 420
    const val DEFAULT_EVENING_MINUTES = 1140
    const val MIN_SLOT_GAP_MINUTES = 60
    const val WEEKLY_INSIGHTS_DAY_OF_WEEK = Calendar.SUNDAY
    const val WEEKLY_INSIGHTS_HOUR = 9
    const val WEEKLY_INSIGHTS_MINUTE = 0
    const val MAX_LATE_DIGEST_MS = 3 * 60 * MINUTE_MS
    const val MAX_LATE_INSIGHTS_MS = 6 * 60 * MINUTE_MS

    enum class DailySlotKind { MORNING, EVENING }

    data class DailySlot(
        val slotId: String,
        val kind: DailySlotKind,
        val windowStartMs: Long,
        val windowEndMs: Long
    )

    data class WeeklyInsightsSlot(
        val weekId: String,
        val rangeStartMs: Long,
        val rangeEndMs: Long
    )

    fun circularMinuteDistance(a: Int, b: Int): Int {
        val diff = abs(a - b) % 1440
        return minOf(diff, 1440 - diff)
    }

    fun areValidDailyTimes(morningMinutes: Int, eveningMinutes: Int): Boolean =
        morningMinutes in 0..1439 &&
            eveningMinutes in 0..1439 &&
            circularMinuteDistance(morningMinutes, eveningMinutes) >= MIN_SLOT_GAP_MINUTES

    fun nextDailySlotAlarmMs(
        nowMs: Long,
        morningMinutes: Int,
        eveningMinutes: Int,
        timeZone: TimeZone = TimeZone.getDefault()
    ): Long {
        val base = Calendar.getInstance(timeZone).apply { timeInMillis = nowMs }
        val candidates = mutableListOf<Long>()
        for (dayOffset in 0..1) {
            candidates.add(slotCalendar(base, dayOffset, morningMinutes, timeZone).timeInMillis)
            candidates.add(slotCalendar(base, dayOffset, eveningMinutes, timeZone).timeInMillis)
        }
        return candidates.filter { it > nowMs }.minOrNull()
            ?: slotCalendar(base, 1, minOf(morningMinutes, eveningMinutes), timeZone).timeInMillis
    }

    fun mostRecentCompletedDailySlot(
        nowMs: Long,
        morningMinutes: Int,
        eveningMinutes: Int,
        timeZone: TimeZone = TimeZone.getDefault()
    ): DailySlot {
        val base = Calendar.getInstance(timeZone).apply { timeInMillis = nowMs }
        data class Boundary(val timeMs: Long, val kind: DailySlotKind, val slotId: String)

        val boundaries = mutableListOf<Boundary>()
        for (dayOffset in -2..0) {
            val morningCal = slotCalendar(base, dayOffset, morningMinutes, timeZone)
            boundaries.add(
                Boundary(
                    timeMs = morningCal.timeInMillis,
                    kind = DailySlotKind.MORNING,
                    slotId = "${formatDate(morningCal)}_MORNING"
                )
            )
            val eveningCal = slotCalendar(base, dayOffset, eveningMinutes, timeZone)
            boundaries.add(
                Boundary(
                    timeMs = eveningCal.timeInMillis,
                    kind = DailySlotKind.EVENING,
                    slotId = "${formatDate(eveningCal)}_EVENING"
                )
            )
        }
        val sortedDue = boundaries
            .filter { it.timeMs <= nowMs }
            .sortedWith(compareBy<Boundary> { it.timeMs }.thenBy { it.kind.ordinal })
        val end = sortedDue.last()
        val start = sortedDue.lastOrNull { it.timeMs < end.timeMs && it.kind != end.kind }
            ?: sortedDue[sortedDue.lastIndex - 1]
        return DailySlot(
            slotId = end.slotId,
            kind = end.kind,
            windowStartMs = start.timeMs,
            windowEndMs = end.timeMs
        )
    }

    fun shouldPostDailySlot(slot: DailySlot, nowMs: Long, lastPostedSlotId: String?): Boolean =
        slot.slotId != lastPostedSlotId &&
            nowMs >= slot.windowEndMs &&
            nowMs - slot.windowEndMs <= MAX_LATE_DIGEST_MS

    fun hasOverdueDailySlot(
        nowMs: Long,
        morningMinutes: Int,
        eveningMinutes: Int,
        lastPostedSlotId: String?,
        timeZone: TimeZone = TimeZone.getDefault()
    ): Boolean {
        val slot = mostRecentCompletedDailySlot(nowMs, morningMinutes, eveningMinutes, timeZone)
        return shouldPostDailySlot(slot, nowMs, lastPostedSlotId)
    }

    fun nextWeeklyInsightsAlarmMs(
        nowMs: Long,
        timeZone: TimeZone = TimeZone.getDefault()
    ): Long {
        val base = Calendar.getInstance(timeZone).apply { timeInMillis = nowMs }
        for (dayOffset in 0..7) {
            val cal = weeklyCalendar(base, dayOffset, timeZone)
            if (cal.get(Calendar.DAY_OF_WEEK) == WEEKLY_INSIGHTS_DAY_OF_WEEK && cal.timeInMillis > nowMs) {
                return cal.timeInMillis
            }
        }
        return weeklyCalendar(base, 7, timeZone).timeInMillis
    }

    fun mostRecentCompletedWeeklySlot(
        nowMs: Long,
        timeZone: TimeZone = TimeZone.getDefault()
    ): WeeklyInsightsSlot {
        val base = Calendar.getInstance(timeZone).apply { timeInMillis = nowMs }
        var sundayCal: Calendar? = null
        for (dayOffset in 0 downTo -7) {
            val cal = weeklyCalendar(base, dayOffset, timeZone)
            if (cal.get(Calendar.DAY_OF_WEEK) == WEEKLY_INSIGHTS_DAY_OF_WEEK && cal.timeInMillis <= nowMs) {
                sundayCal = cal
                break
            }
        }
        val resolvedSunday = sundayCal ?: weeklyCalendar(base, -7, timeZone)
        val rangeStartCal = (resolvedSunday.clone() as Calendar).apply {
            add(Calendar.DAY_OF_MONTH, -6)
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }
        return WeeklyInsightsSlot(
            weekId = formatDate(resolvedSunday),
            rangeStartMs = rangeStartCal.timeInMillis,
            rangeEndMs = resolvedSunday.timeInMillis
        )
    }

    fun shouldPostWeeklySlot(slot: WeeklyInsightsSlot, nowMs: Long, lastPostedWeekId: String?): Boolean =
        slot.weekId != lastPostedWeekId &&
            nowMs >= slot.rangeEndMs &&
            nowMs - slot.rangeEndMs <= MAX_LATE_INSIGHTS_MS

    fun hasOverdueWeeklySlot(
        nowMs: Long,
        lastPostedWeekId: String?,
        timeZone: TimeZone = TimeZone.getDefault()
    ): Boolean {
        val slot = mostRecentCompletedWeeklySlot(nowMs, timeZone)
        return shouldPostWeeklySlot(slot, nowMs, lastPostedWeekId)
    }

    const val MAX_SLOT_RETRIES = 3

    data class SlotRetryDecision(
        val retrySlotId: String?,
        val retryCount: Int,
        val markSlotDone: Boolean
    )

    fun evaluateSlotFailure(
        slotId: String,
        priorRetrySlotId: String?,
        priorRetryCount: Int,
        maxRetries: Int = MAX_SLOT_RETRIES
    ): SlotRetryDecision {
        val nextCount = if (priorRetrySlotId == slotId) priorRetryCount + 1 else 1
        return if (nextCount >= maxRetries) {
            SlotRetryDecision(retrySlotId = null, retryCount = 0, markSlotDone = true)
        } else {
            SlotRetryDecision(retrySlotId = slotId, retryCount = nextCount, markSlotDone = false)
        }
    }

    private fun slotCalendar(
        base: Calendar,
        dayOffset: Int,
        minutesOfDay: Int,
        timeZone: TimeZone
    ): Calendar = Calendar.getInstance(timeZone).apply {
        timeInMillis = base.timeInMillis
        if (dayOffset != 0) add(Calendar.DAY_OF_MONTH, dayOffset)
        set(Calendar.HOUR_OF_DAY, minutesOfDay / 60)
        set(Calendar.MINUTE, minutesOfDay % 60)
        set(Calendar.SECOND, 0)
        set(Calendar.MILLISECOND, 0)
    }

    private fun weeklyCalendar(
        base: Calendar,
        dayOffset: Int,
        timeZone: TimeZone
    ): Calendar = Calendar.getInstance(timeZone).apply {
        timeInMillis = base.timeInMillis
        if (dayOffset != 0) add(Calendar.DAY_OF_MONTH, dayOffset)
        set(Calendar.HOUR_OF_DAY, WEEKLY_INSIGHTS_HOUR)
        set(Calendar.MINUTE, WEEKLY_INSIGHTS_MINUTE)
        set(Calendar.SECOND, 0)
        set(Calendar.MILLISECOND, 0)
    }

    private fun formatDate(cal: Calendar): String {
        val y = cal.get(Calendar.YEAR)
        val m = cal.get(Calendar.MONTH) + 1
        val d = cal.get(Calendar.DAY_OF_MONTH)
        return "%04d-%02d-%02d".format(Locale.US, y, m, d)
    }

    sealed class HoldAction {
        object Allow : HoldAction()
        object Cancel : HoldAction()
        data class Snooze(val releaseAtMs: Long, val durationMs: Long) : HoldAction()
    }

    sealed class HeldAction {
        object Keep : HeldAction()
        object Release : HeldAction()
        object Cancel : HeldAction()
        data class Resnooze(val releaseAtMs: Long, val durationMs: Long) : HeldAction()
    }

    /** First allowed moment after a window whose last silenced minute starts at [windowEndMs]. */
    fun releaseAt(windowEndMs: Long): Long = windowEndMs + MINUTE_MS

    /**
     * How to silence a notification. Snooze needs a finite window and a notification that
     * can sensibly come back later; permanent mute, ongoing/foreground notifications and
     * calls keep the cancel behaviour.
     */
    fun holdAction(shouldBlock: Boolean, canSnooze: Boolean, window: Pair<Long, Long>?, nowMs: Long): HoldAction {
        if (!shouldBlock) return HoldAction.Allow
        if (!canSnooze || window == null) return HoldAction.Cancel
        val release = releaseAt(window.second)
        if (release <= nowMs) return HoldAction.Cancel
        return HoldAction.Snooze(release, release - nowMs)
    }

    /**
     * What to do with a notification that is already snoozed after the rules changed.
     * [stillBlocked] is the current decision for its app; [window] is the window around now.
     */
    fun reconcileHeld(currentReleaseAtMs: Long, stillBlocked: Boolean, window: Pair<Long, Long>?, nowMs: Long): HeldAction {
        if (!stillBlocked) return HeldAction.Release
        if (window == null) return HeldAction.Cancel
        val release = releaseAt(window.second)
        if (release <= nowMs) return HeldAction.Release
        if (release == currentReleaseAtMs) return HeldAction.Keep
        return HeldAction.Resnooze(release, release - nowMs)
    }

    /** When the digest alarm should fire for the earliest pending window, or null for none. */
    fun alarmTime(earliestDueMs: Long?, nowMs: Long): Long? {
        if (earliestDueMs == null) return null
        return maxOf(earliestDueMs, nowMs) + SETTLE_MS
    }

    /**
     * Returns a later time to post at when another window ends within [COMBINE_MS], so
     * windows ending close together produce one notification; null to post now.
     */
    fun combineDelay(oldestDueMs: Long, nextPendingDueMs: Long?, nowMs: Long): Long? {
        if (nextPendingDueMs == null) return null
        if (nextPendingDueMs - nowMs > COMBINE_MS) return null
        if (nowMs - oldestDueMs >= MAX_COMBINE_WAIT_MS) return null
        return nextPendingDueMs + SETTLE_MS
    }

    data class AppCount(val appName: String, val count: Int)
    data class DigestText(val title: String, val body: String, val publicTitle: String)

    /** Notification wording; app names and counts only. Null when there is nothing to report. */
    fun digestText(counts: List<AppCount>): DigestText? {
        val merged = mergeCounts(counts)
        if (merged.isEmpty()) return null
        val total = merged.sumOf { it.count }
        val publicTitle = "Quiet hours ended · $total ${plural(total)}"
        if (merged.size == 1) {
            val only = merged.first()
            return DigestText(
                title = "${only.appName} quiet hours ended",
                body = if (total == 1) "1 notification is back" else "$total notifications are back",
                publicTitle = publicTitle
            )
        }
        return DigestText(
            title = "Quiet hours ended",
            body = merged.joinToString(" · ") { "${it.appName} ${it.count}" },
            publicTitle = publicTitle
        )
    }

    /** Twice-daily scheduled catch-up summary wording. Null when nothing was silenced. */
    fun scheduledDigestText(counts: List<AppCount>, rangeLabel: String): DigestText? {
        val merged = mergeCounts(counts)
        if (merged.isEmpty()) return null
        val total = merged.sumOf { it.count }
        val title = "Quiet summary · $rangeLabel"
        val publicTitle = "Quiet summary · $total silenced"
        val body = if (merged.size == 1) {
            "${merged.first().appName}: $total silenced"
        } else {
            "$total silenced · ${merged.joinToString(" · ") { "${it.appName} ${it.count}" }}"
        }
        return DigestText(title = title, body = body, publicTitle = publicTitle)
    }

    /** Weekly insights summary wording with factual activity counts only. Null when nothing was recorded. */
    fun weeklyInsightsText(totalRecorded: Int, totalSilenced: Int, busiestAppName: String?): DigestText? {
        if (totalRecorded <= 0) return null
        val baseBody = if (totalSilenced > 0) {
            "$totalSilenced silenced of $totalRecorded recorded"
        } else {
            "$totalRecorded notifications recorded"
        }
        val body = if (!busiestAppName.isNullOrBlank()) {
            "$baseBody · $busiestAppName was busiest"
        } else {
            baseBody
        }
        return DigestText(
            title = "Weekly Insights",
            body = body,
            publicTitle = "Weekly Insights · $totalRecorded recorded"
        )
    }

    private fun mergeCounts(counts: List<AppCount>): List<AppCount> =
        counts.filter { it.count > 0 }
            .groupBy { it.appName }
            .map { (name, items) -> AppCount(name, items.sumOf { it.count }) }
            .sortedWith(compareByDescending<AppCount> { it.count }.thenBy { it.appName.lowercase() })

    private fun plural(count: Int) = if (count == 1) "notification" else "notifications"
}
