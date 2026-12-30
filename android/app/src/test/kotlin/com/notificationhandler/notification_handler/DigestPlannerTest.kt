package com.notificationhandler.notification_handler

import com.notificationhandler.notification_handler.DigestPlanner.AppCount
import com.notificationhandler.notification_handler.DigestPlanner.DailySlotKind
import com.notificationhandler.notification_handler.DigestPlanner.HeldAction
import com.notificationhandler.notification_handler.DigestPlanner.HoldAction
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Calendar
import java.util.TimeZone

class DigestPlannerTest {
    private val min = DigestPlanner.MINUTE_MS
    private val now = 1_000_000L * min
    private val window = (now - 30 * min) to (now + 59 * min)

    @Test
    fun snoozesUntilTheMinuteAfterTheWindow() {
        assertEquals(HoldAction.Snooze(now + 60 * min, 60 * min), DigestPlanner.holdAction(true, true, window, now))
    }

    @Test
    fun cancelsWhenItCannotSnooze() {
        assertEquals(HoldAction.Allow, DigestPlanner.holdAction(false, true, window, now))
        assertEquals(HoldAction.Cancel, DigestPlanner.holdAction(true, false, window, now))
        assertEquals(HoldAction.Cancel, DigestPlanner.holdAction(true, true, null, now))
        assertEquals(HoldAction.Cancel, DigestPlanner.holdAction(true, true, (now - 5 * min) to (now - min), now))
    }

    @Test
    fun reconcilesHeldNotificationsAfterRuleEdits() {
        val release = now + 60 * min
        assertEquals(HeldAction.Keep, DigestPlanner.reconcileHeld(release, true, window, now))
        assertEquals(HeldAction.Release, DigestPlanner.reconcileHeld(release, false, window, now))
        assertEquals(HeldAction.Cancel, DigestPlanner.reconcileHeld(release, true, null, now))
        assertEquals(
            HeldAction.Resnooze(now + 120 * min, 120 * min),
            DigestPlanner.reconcileHeld(release, true, window.first to (now + 119 * min), now)
        )
    }

    @Test
    fun alarmOnlyWhenADigestIsPending() {
        assertNull(DigestPlanner.alarmTime(null, now))
        assertEquals(now + 5 * min + DigestPlanner.SETTLE_MS, DigestPlanner.alarmTime(now + 5 * min, now))
        assertEquals(now + DigestPlanner.SETTLE_MS, DigestPlanner.alarmTime(now - 5 * min, now))
    }

    @Test
    fun combinesWindowsEndingCloseTogether() {
        assertNull(DigestPlanner.combineDelay(now, null, now))
        assertEquals(now + 2 * min + DigestPlanner.SETTLE_MS, DigestPlanner.combineDelay(now, now + 2 * min, now))
        assertNull(DigestPlanner.combineDelay(now, now + 4 * min, now))
        assertNull(DigestPlanner.combineDelay(now - 10 * min, now + min, now))
    }

    @Test
    fun wordsSingleAppDigest() {
        val one = DigestPlanner.digestText(listOf(AppCount("WhatsApp", 1)))!!
        assertEquals("WhatsApp quiet hours ended", one.title)
        assertEquals("1 notification is back", one.body)
        assertEquals("Quiet hours ended · 1 notification", one.publicTitle)
        assertEquals("12 notifications are back", DigestPlanner.digestText(listOf(AppCount("WhatsApp", 5), AppCount("WhatsApp", 7)))!!.body)
    }

    @Test
    fun wordsMultiAppDigestByCount() {
        val text = DigestPlanner.digestText(listOf(AppCount("Slack", 4), AppCount("WhatsApp", 12), AppCount("Mail", 0)))!!
        assertEquals("Quiet hours ended", text.title)
        assertEquals("WhatsApp 12 · Slack 4", text.body)
        assertEquals("Quiet hours ended · 16 notifications", text.publicTitle)
        assertNull(DigestPlanner.digestText(listOf(AppCount("Mail", 0))))
    }

    private fun utcTime(year: Int, month: Int, day: Int, hour: Int, minute: Int = 0, second: Int = 0): Long {
        val cal = Calendar.getInstance(TimeZone.getTimeZone("UTC")).apply {
            clear()
            set(year, month, day, hour, minute, second)
            set(Calendar.MILLISECOND, 0)
        }
        return cal.timeInMillis
    }

    @Test
    fun circularDistanceAndValidationEnforceMinimumGapAcrossMidnight() {
        assertEquals(60, DigestPlanner.circularMinuteDistance(420, 480))
        assertEquals(45, DigestPlanner.circularMinuteDistance(1410, 15))
        assertEquals(60, DigestPlanner.circularMinuteDistance(1410, 30))
        assertTrue(DigestPlanner.areValidDailyTimes(420, 1140))
        assertTrue(DigestPlanner.areValidDailyTimes(1410, 30))
        assertFalse(DigestPlanner.areValidDailyTimes(1410, 15))
        assertFalse(DigestPlanner.areValidDailyTimes(420, 479))
        assertFalse(DigestPlanner.areValidDailyTimes(-1, 420))
        assertFalse(DigestPlanner.areValidDailyTimes(420, 1440))
    }

    @Test
    fun nextDailySlotAlarmAdvancesStrictlyPastNow() {
        val utc = TimeZone.getTimeZone("UTC")
        val beforeMorning = utcTime(2026, Calendar.JUNE, 10, 6, 30)
        assertEquals(utcTime(2026, Calendar.JUNE, 10, 7, 0), DigestPlanner.nextDailySlotAlarmMs(beforeMorning, 420, 1140, utc))

        val atMorning = utcTime(2026, Calendar.JUNE, 10, 7, 0)
        assertEquals(utcTime(2026, Calendar.JUNE, 10, 19, 0), DigestPlanner.nextDailySlotAlarmMs(atMorning, 420, 1140, utc))

        val atEvening = utcTime(2026, Calendar.JUNE, 10, 19, 0)
        assertEquals(utcTime(2026, Calendar.JUNE, 11, 7, 0), DigestPlanner.nextDailySlotAlarmMs(atEvening, 420, 1140, utc))

        // Inverted morning > evening order (morning=20:00, evening=08:00)
        val atNineAm = utcTime(2026, Calendar.JUNE, 10, 9, 0)
        assertEquals(utcTime(2026, Calendar.JUNE, 10, 20, 0), DigestPlanner.nextDailySlotAlarmMs(atNineAm, 1200, 480, utc))
        val atNinePm = utcTime(2026, Calendar.JUNE, 10, 21, 0)
        assertEquals(utcTime(2026, Calendar.JUNE, 11, 8, 0), DigestPlanner.nextDailySlotAlarmMs(atNinePm, 1200, 480, utc))
    }

    @Test
    fun mostRecentCompletedDailySlotHandlesStandardAndMidnightSpanningOrder() {
        val utc = TimeZone.getTimeZone("UTC")
        val morningSlot = DigestPlanner.mostRecentCompletedDailySlot(utcTime(2026, Calendar.JUNE, 10, 7, 5), 420, 1140, utc)
        assertEquals("2026-06-10_MORNING", morningSlot.slotId)
        assertEquals(DailySlotKind.MORNING, morningSlot.kind)
        assertEquals(utcTime(2026, Calendar.JUNE, 9, 19, 0), morningSlot.windowStartMs)
        assertEquals(utcTime(2026, Calendar.JUNE, 10, 7, 0), morningSlot.windowEndMs)

        val eveningSlot = DigestPlanner.mostRecentCompletedDailySlot(utcTime(2026, Calendar.JUNE, 10, 19, 0), 420, 1140, utc)
        assertEquals("2026-06-10_EVENING", eveningSlot.slotId)
        assertEquals(DailySlotKind.EVENING, eveningSlot.kind)
        assertEquals(utcTime(2026, Calendar.JUNE, 10, 7, 0), eveningSlot.windowStartMs)
        assertEquals(utcTime(2026, Calendar.JUNE, 10, 19, 0), eveningSlot.windowEndMs)

        val earlyMorning = DigestPlanner.mostRecentCompletedDailySlot(utcTime(2026, Calendar.JUNE, 10, 2, 0), 420, 1140, utc)
        assertEquals("2026-06-09_EVENING", earlyMorning.slotId)
        assertEquals(utcTime(2026, Calendar.JUNE, 9, 7, 0), earlyMorning.windowStartMs)
        assertEquals(utcTime(2026, Calendar.JUNE, 9, 19, 0), earlyMorning.windowEndMs)

        // Inverted order: morning=20:00, evening=08:00
        val invertedEvening = DigestPlanner.mostRecentCompletedDailySlot(utcTime(2026, Calendar.JUNE, 10, 9, 0), 1200, 480, utc)
        assertEquals("2026-06-10_EVENING", invertedEvening.slotId)
        assertEquals(DailySlotKind.EVENING, invertedEvening.kind)
        assertEquals(utcTime(2026, Calendar.JUNE, 9, 20, 0), invertedEvening.windowStartMs)
        assertEquals(utcTime(2026, Calendar.JUNE, 10, 8, 0), invertedEvening.windowEndMs)

        val invertedMorning = DigestPlanner.mostRecentCompletedDailySlot(utcTime(2026, Calendar.JUNE, 10, 21, 0), 1200, 480, utc)
        assertEquals("2026-06-10_MORNING", invertedMorning.slotId)
        assertEquals(DailySlotKind.MORNING, invertedMorning.kind)
        assertEquals(utcTime(2026, Calendar.JUNE, 10, 8, 0), invertedMorning.windowStartMs)
        assertEquals(utcTime(2026, Calendar.JUNE, 10, 20, 0), invertedMorning.windowEndMs)
    }

    @Test
    fun shouldPostDailySlotChecksDuplicateAndLateWindow() {
        val utc = TimeZone.getTimeZone("UTC")
        val slot = DigestPlanner.mostRecentCompletedDailySlot(utcTime(2026, Calendar.JUNE, 10, 7, 0), 420, 1140, utc)
        assertTrue(DigestPlanner.shouldPostDailySlot(slot, slot.windowEndMs, null))
        assertTrue(DigestPlanner.shouldPostDailySlot(slot, slot.windowEndMs + DigestPlanner.MAX_LATE_DIGEST_MS, null))
        assertFalse(DigestPlanner.shouldPostDailySlot(slot, slot.windowEndMs + DigestPlanner.MAX_LATE_DIGEST_MS + 1, null))
        assertFalse(DigestPlanner.shouldPostDailySlot(slot, slot.windowEndMs - 1, null))
        assertFalse(DigestPlanner.shouldPostDailySlot(slot, slot.windowEndMs + 1000, slot.slotId))
    }

    @Test
    fun weeklyInsightsScheduleTargetsSundayNineAmAndSevenDayRange() {
        val utc = TimeZone.getTimeZone("UTC")
        // 2026-06-10 is Wednesday; 2026-06-14 is Sunday, 2026-06-07 is previous Sunday
        val wednesday = utcTime(2026, Calendar.JUNE, 10, 12, 0)
        assertEquals(utcTime(2026, Calendar.JUNE, 14, 9, 0), DigestPlanner.nextWeeklyInsightsAlarmMs(wednesday, utc))

        val sundayBeforeNine = utcTime(2026, Calendar.JUNE, 14, 8, 59)
        assertEquals(utcTime(2026, Calendar.JUNE, 14, 9, 0), DigestPlanner.nextWeeklyInsightsAlarmMs(sundayBeforeNine, utc))

        val sundayAtNine = utcTime(2026, Calendar.JUNE, 14, 9, 0)
        assertEquals(utcTime(2026, Calendar.JUNE, 21, 9, 0), DigestPlanner.nextWeeklyInsightsAlarmMs(sundayAtNine, utc))

        val completedAtNine = DigestPlanner.mostRecentCompletedWeeklySlot(sundayAtNine, utc)
        assertEquals("2026-06-14", completedAtNine.weekId)
        assertEquals(utcTime(2026, Calendar.JUNE, 8, 0, 0), completedAtNine.rangeStartMs)
        assertEquals(utcTime(2026, Calendar.JUNE, 14, 9, 0), completedAtNine.rangeEndMs)

        val completedBeforeNine = DigestPlanner.mostRecentCompletedWeeklySlot(sundayBeforeNine, utc)
        assertEquals("2026-06-07", completedBeforeNine.weekId)
        assertEquals(utcTime(2026, Calendar.JUNE, 1, 0, 0), completedBeforeNine.rangeStartMs)
        assertEquals(utcTime(2026, Calendar.JUNE, 7, 9, 0), completedBeforeNine.rangeEndMs)

        assertTrue(DigestPlanner.shouldPostWeeklySlot(completedAtNine, sundayAtNine, null))
        assertTrue(DigestPlanner.shouldPostWeeklySlot(completedAtNine, sundayAtNine + DigestPlanner.MAX_LATE_INSIGHTS_MS, null))
        assertFalse(DigestPlanner.shouldPostWeeklySlot(completedAtNine, sundayAtNine + DigestPlanner.MAX_LATE_INSIGHTS_MS + 1, null))
        assertFalse(DigestPlanner.shouldPostWeeklySlot(completedAtNine, sundayAtNine + 1000, completedAtNine.weekId))
    }

    @Test
    fun scheduledDigestTextFormatsSingleAndMultiAppRanges() {
        assertNull(DigestPlanner.scheduledDigestText(emptyList(), "7:00 AM – 7:00 PM"))
        assertNull(DigestPlanner.scheduledDigestText(listOf(AppCount("Chat", 0)), "7:00 AM – 7:00 PM"))

        val single = DigestPlanner.scheduledDigestText(
            listOf(AppCount("WhatsApp", 2), AppCount("WhatsApp", 3)),
            "7:00 AM – 7:00 PM"
        )!!
        assertEquals("Quiet summary · 7:00 AM – 7:00 PM", single.title)
        assertEquals("WhatsApp: 5 silenced", single.body)
        assertEquals("Quiet summary · 5 silenced", single.publicTitle)

        val multi = DigestPlanner.scheduledDigestText(
            listOf(AppCount("Slack", 3), AppCount("alpha", 3), AppCount("WhatsApp", 8), AppCount("Mail", 0)),
            "7:00 PM – 7:00 AM"
        )!!
        assertEquals("Quiet summary · 7:00 PM – 7:00 AM", multi.title)
        assertEquals("14 silenced · WhatsApp 8 · alpha 3 · Slack 3", multi.body)
        assertEquals("Quiet summary · 14 silenced", multi.publicTitle)
    }

    @Test
    fun weeklyInsightsTextHandlesEmptyZeroSilencedPluralAndBusiestApp() {
        assertNull(DigestPlanner.weeklyInsightsText(0, 0, "WhatsApp"))
        assertNull(DigestPlanner.weeklyInsightsText(-1, 0, null))

        val zeroSilenced = DigestPlanner.weeklyInsightsText(12, 0, null)!!
        assertEquals("Weekly Insights", zeroSilenced.title)
        assertEquals("12 notifications recorded", zeroSilenced.body)
        assertEquals("Weekly Insights · 12 recorded", zeroSilenced.publicTitle)

        val zeroSilencedWithBusiest = DigestPlanner.weeklyInsightsText(5, 0, "Slack")!!
        assertEquals("5 notifications recorded · Slack was busiest", zeroSilencedWithBusiest.body)

        val pluralWithSilenced = DigestPlanner.weeklyInsightsText(20, 7, "WhatsApp")!!
        assertEquals("Weekly Insights", pluralWithSilenced.title)
        assertEquals("7 silenced of 20 recorded · WhatsApp was busiest", pluralWithSilenced.body)
        assertEquals("Weekly Insights · 20 recorded", pluralWithSilenced.publicTitle)

        val silencedWithoutBusiest = DigestPlanner.weeklyInsightsText(3, 1, "")!!
        assertEquals("1 silenced of 3 recorded", silencedWithoutBusiest.body)
    }

    @Test
    fun overdueSlotChecksDetectDelayedDailyAndWeeklyWork() {
        val utc = TimeZone.getTimeZone("UTC")
        // 07:05 UTC is 5 minutes past the 07:00 morning slot (within MAX_LATE_DIGEST_MS).
        val morningDelayed = utcTime(2026, Calendar.JUNE, 10, 7, 5)
        assertTrue(DigestPlanner.hasOverdueDailySlot(morningDelayed, 420, 1140, null, utc))
        assertFalse(DigestPlanner.hasOverdueDailySlot(morningDelayed, 420, 1140, "2026-06-10_MORNING", utc))

        // Past MAX_LATE_DIGEST_MS (3h), no longer overdue.
        val tooLateDaily = utcTime(2026, Calendar.JUNE, 10, 10, 1)
        assertFalse(DigestPlanner.hasOverdueDailySlot(tooLateDaily, 420, 1140, null, utc))

        // Sunday 09:15 UTC is 15 minutes past the 09:00 weekly slot (within MAX_LATE_INSIGHTS_MS).
        val sundayDelayed = utcTime(2026, Calendar.JUNE, 14, 9, 15)
        assertTrue(DigestPlanner.hasOverdueWeeklySlot(sundayDelayed, null, utc))
        assertFalse(DigestPlanner.hasOverdueWeeklySlot(sundayDelayed, "2026-06-14", utc))

        // Past MAX_LATE_INSIGHTS_MS (6h), no longer overdue.
        val tooLateWeekly = utcTime(2026, Calendar.JUNE, 14, 15, 1)
        assertFalse(DigestPlanner.hasOverdueWeeklySlot(tooLateWeekly, null, utc))
    }

    @Test
    fun evaluateSlotFailureBoundsRetriesAndResetsOnNewSlot() {
        val first = DigestPlanner.evaluateSlotFailure("2026-06-10_MORNING", null, 0)
        assertEquals("2026-06-10_MORNING", first.retrySlotId)
        assertEquals(1, first.retryCount)
        assertFalse(first.markSlotDone)

        val second = DigestPlanner.evaluateSlotFailure("2026-06-10_MORNING", first.retrySlotId, first.retryCount)
        assertEquals("2026-06-10_MORNING", second.retrySlotId)
        assertEquals(2, second.retryCount)
        assertFalse(second.markSlotDone)

        val exhausted = DigestPlanner.evaluateSlotFailure("2026-06-10_MORNING", second.retrySlotId, second.retryCount)
        assertNull(exhausted.retrySlotId)
        assertEquals(0, exhausted.retryCount)
        assertTrue(exhausted.markSlotDone)

        // Switching to a new slot restarts the retry counter at 1.
        val nextSlot = DigestPlanner.evaluateSlotFailure("2026-06-10_EVENING", second.retrySlotId, second.retryCount)
        assertEquals("2026-06-10_EVENING", nextSlot.retrySlotId)
        assertEquals(1, nextSlot.retryCount)
        assertFalse(nextSlot.markSlotDone)
    }
}
