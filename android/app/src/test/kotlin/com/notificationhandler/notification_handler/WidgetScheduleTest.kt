package com.notificationhandler.notification_handler

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Test
import java.time.Instant
import java.util.Calendar
import java.util.TimeZone

class WidgetScheduleTest {
    private fun at(hour: Int, minute: Int = 0, day: Int = 0) = Calendar.getInstance().apply {
        clear()
        set(2026, Calendar.JANUARY, 12 + day, hour, minute) // Monday
    }.timeInMillis

    private fun payload(apps: String, rules: String = "", overrides: String = "") = JSONObject(
        """{"managedApps":[$apps],"schedules":[$rules],"overrides":[$overrides]}"""
    )

    private fun rule(
        app: String, mode: String, start: Int = 0, end: Int = 0,
        days: String = "1,2,3,4,5,6,7", enabled: Boolean = true
    ) = """
        {"id":"$app-$mode-$start","appId":"$app","mode":"$mode","daysOfWeek":[$days],"enabled":$enabled,
         "startTime":{"hour":$start,"minute":0},"endTime":{"hour":$end,"minute":0}}
    """

    private val chat = """{"id":"chat","packageName":"org.chat","displayName":"Chat"}"""

    @Test
    fun quickMuteCountsAllBlockedProfilesButRespectsPausesAndTemporaryAllows() {
        val end = at(12, 30) + 24_123
        val data = payload(
            apps = """
                $chat,
                {"id":"copy","packageName":"org.chat","userId":10,"displayName":"Chat copy"},
                {"id":"history","packageName":"org.news","displayName":"News","isHistoryOnly":true},
                {"id":"paused","packageName":"org.paused","displayName":"Paused","enabled":false},
                {"id":"mail","packageName":"org.mail","displayName":" Mail "},
                {"id":"work","packageName":"org.work","displayName":"Work"}
            """,
            rules = """
                ${rule("chat", "blockDuring", 12, 14)},
                ${rule("history", "allDayBlock")},
                ${rule("work", "allDayBlock")}
            """,
            overrides = """
                {"id":"quick","appId":"global_mute","mode":"block","startMs":1,"endMs":$end},
                {"id":"except","appId":"org.chat#10","mode":"allow","startMs":1,"endMs":$end}
            """
        )
        val snapshot = WidgetSchedule.evaluate(data, at(12, 5))
        assertEquals(
            listOf(
                WidgetScheduleApp("org.mail", "Mail", end),
                WidgetScheduleApp("org.news", "News", end),
                WidgetScheduleApp("org.chat", "Chat", at(14, 1)),
                WidgetScheduleApp("org.work", "Work", null)
            ), snapshot.muted
        )
        assertEquals(WidgetChange("Mail", end, false), snapshot.nextChange)
        assertEquals(end, snapshot.refreshAtMs)
        assertEquals(listOf("Chat", "Work"), WidgetSchedule.evaluate(data, end).muted.map { it.name })
    }

    @Test
    fun overlappingBlocksHideAnAllowWindowStartAndResumeAfterTheFinalInclusiveMinute() {
        val data = payload(
            chat, """
                ${rule("chat", "allowDuring", 9, 18)},
                ${rule("chat", "blockDuring", 8, 11)},
                ${rule("chat", "blockDuring", 10, 12)}
            """
        )
        val before = WidgetSchedule.evaluate(data, at(7))
        assertEquals(at(12, 1), before.muted.single().endMs)
        assertEquals(WidgetChange("Chat", at(12, 1), false), before.nextChange)
        val after = WidgetSchedule.evaluate(data, at(12, 1))
        assertEquals(emptyList<WidgetScheduleApp>(), after.muted)
        assertEquals(WidgetChange("Chat", at(18, 1), true), after.nextChange)
    }

    @Test
    fun sundayOvernightAndMondayAllDayMergeUntilTuesdayMidnight() {
        val data = payload(
            chat, """
                ${rule("chat", "blockDuring", 22, 6, days = "7")},
                ${rule("chat", "allDayBlock", days = "1")}
            """
        )
        assertEquals(
            WidgetChange("Chat", at(0, day = 1), false),
            WidgetSchedule.evaluate(data, at(23, day = -1)).nextChange
        )
        assertEquals(
            WidgetChange("Chat", at(22, day = 6), true),
            WidgetSchedule.evaluate(data, at(0, day = 1)).nextChange
        )
    }

    @Test
    fun permanentMuteAndDisabledRulesDoNotInventChangesOrExposePackageNames() {
        val data = payload(
            apps = """$chat,{"id":"other","packageName":"org.other","displayName":"org.other"}""",
            rules = """
                ${rule("other", "allDayBlock")},
                ${rule("chat", "blockDuring", 9, 17, enabled = false)}
            """
        )
        assertEquals(
            WidgetScheduleSnapshot(listOf(WidgetScheduleApp("org.other", "App name unavailable", null)), null, null),
            WidgetSchedule.evaluate(data, at(10))
        )
    }

    @Test
    fun nextChangeCanMuteAnotherAppBeforeTheFirstMutedAppResumes() {
        val allowEnd = at(10) + 3_456
        val data = payload(
            apps = """$chat,{"id":"other","packageName":"org.other"}""",
            rules = rule("other", "allDayBlock"),
            overrides = """
                {"id":"allow","appId":"global_allow","mode":"allow","startMs":1,"endMs":$allowEnd},
                {"id":"temp","appId":"chat","mode":"block","startMs":1,"endMs":${at(11)}}
            """
        )
        val snapshot = WidgetSchedule.evaluate(data, at(9))
        assertEquals(WidgetScheduleApp("org.chat", "Chat", at(11)), snapshot.muted.single())
        assertEquals(WidgetChange("App name unavailable", allowEnd, true), snapshot.nextChange)
        assertEquals(allowEnd, snapshot.refreshAtMs)
    }

    @Test
    fun longOverrideEndsInsideARecurringBlockAndDoesNotCreateAFalseResume() {
        val end = at(11, day = 30)
        val data = payload(
            chat, rule("chat", "blockDuring", 9, 12),
            """{"id":"temp","appId":"chat","mode":"block","startMs":${at(8)},"endMs":$end}"""
        )
        assertEquals(
            WidgetChange("Chat", at(8), true),
            WidgetSchedule.evaluate(data, at(7)).nextChange
        )
        assertEquals(at(12, 1, day = 30), WidgetSchedule.evaluate(data, at(8)).muted.single().endMs)
    }

    @Test
    fun scheduledQuickMuteRefreshesControlsEvenWithoutManagedApps() {
        val data = payload("", overrides =
            """{"id":"night","appId":"global_mute","mode":"block","startMs":${at(21)},"endMs":${at(6, day = 1)}}""")
        assertEquals(WidgetScheduleSnapshot(emptyList(), null, at(21)), WidgetSchedule.evaluate(data, at(20)))
    }

    @Test
    fun springClockJumpSkipsANonexistentWeeklyWindow() {
        val original = TimeZone.getDefault()
        try {
            TimeZone.setDefault(TimeZone.getTimeZone("America/New_York"))
            val data = payload(chat, rule("chat", "blockDuring", 2, 2, days = "7"))
            val beforeJump = Instant.parse("2026-03-08T06:45:00Z").toEpochMilli()
            val followingSunday = Instant.parse("2026-03-15T06:00:00Z").toEpochMilli()
            assertEquals(
                WidgetChange("Chat", followingSunday, true),
                WidgetSchedule.evaluate(data, beforeJump).nextChange
            )
        } finally {
            TimeZone.setDefault(original)
        }
    }

    @Test
    fun widgetScheduleCacheReusesAcrossBurstsAndInvalidatesOnBoundariesOrStateChanges() {
        val cache = WidgetScheduleCache()
        val raw = payload(chat, rule("chat", "blockDuring", 9, 12)).toString()
        val zone = TimeZone.getTimeZone("UTC")

        // Repeated count updates before the 09:00 boundary reuse the single evaluation.
        val first = cache.getOrEvaluate(raw, generation = 1, access = true, nowMs = at(8, 0), zone = zone)
        val burst = cache.getOrEvaluate(raw, generation = 1, access = true, nowMs = at(8, 30), zone = zone)
        assertEquals(1, cache.evaluationCount)
        assertEquals(first, burst)
        assertEquals(0, burst.schedule!!.muted.size)

        // Reaching the 09:00 boundary invalidates and recomputes.
        val atBoundary = cache.getOrEvaluate(raw, generation = 1, access = true, nowMs = at(9, 0), zone = zone)
        assertEquals(2, cache.evaluationCount)
        assertEquals(1, atBoundary.schedule!!.muted.size)

        // Reset generation bump invalidates even before the next boundary.
        cache.getOrEvaluate(raw, generation = 2, access = true, nowMs = at(9, 5), zone = zone)
        assertEquals(3, cache.evaluationCount)

        // Backward clock jump invalidates.
        cache.getOrEvaluate(raw, generation = 2, access = true, nowMs = at(9, 4), zone = zone)
        assertEquals(4, cache.evaluationCount)

        // Time-zone change invalidates.
        cache.getOrEvaluate(
            raw, generation = 2, access = true, nowMs = at(9, 5),
            zone = TimeZone.getTimeZone("America/New_York")
        )
        assertEquals(5, cache.evaluationCount)

        // Access toggle invalidates.
        val noAccess = cache.getOrEvaluate(
            raw, generation = 2, access = false, nowMs = at(9, 6),
            zone = TimeZone.getTimeZone("America/New_York")
        )
        assertEquals(6, cache.evaluationCount)
        assertEquals(null, noAccess.schedule)
    }
}
