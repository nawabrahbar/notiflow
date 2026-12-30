package com.notificationhandler.notification_handler

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.util.Calendar

class SilencedWindowTest {

    private fun at(dayOffset: Int, hour: Int, minute: Int): Long =
        Calendar.getInstance().apply {
            add(Calendar.DAY_OF_YEAR, dayOffset)
            set(Calendar.HOUR_OF_DAY, hour)
            set(Calendar.MINUTE, minute)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }.timeInMillis

    private fun rule(id: String, mode: String, sh: Int, sm: Int, eh: Int, em: Int) = """
        {"id": "$id", "appId": "app_wa", "enabled": true, "mode": "$mode",
         "startTime": {"hour": $sh, "minute": $sm}, "endTime": {"hour": $eh, "minute": $em},
         "daysOfWeek": [1, 2, 3, 4, 5, 6, 7]}
    """

    private fun evaluator(rules: List<String>, overrides: String = "") = NativeScheduleEvaluator().apply {
        parsePayload("""
            {"managedApps": [{"id": "app_wa", "packageName": "com.whatsapp", "enabled": true}],
             "schedules": [${rules.joinToString(",")}],
             "overrides": [$overrides]}
        """.trimIndent())
    }

    @Test
    fun singleRuleWindowSpansRuleTimes() {
        val ev = evaluator(listOf(rule("r1", "blockDuring", 9, 0, 17, 0)))
        val window = ev.findSilencedWindow("com.whatsapp", at(0, 12, 30) + 15_000)
        assertEquals(at(0, 9, 0), window!!.first)
        assertEquals(at(0, 17, 0), window.second)
    }

    @Test
    fun separateRulesGiveSeparateWindows() {
        val ev = evaluator(listOf(
            rule("r1", "blockDuring", 9, 0, 17, 0),
            rule("r2", "blockDuring", 19, 0, 21, 0)
        ))
        val evening = ev.findSilencedWindow("com.whatsapp", at(0, 20, 0))
        assertEquals(at(0, 19, 0), evening!!.first)
        assertEquals(at(0, 21, 0), evening.second)
        assertNull(ev.findSilencedWindow("com.whatsapp", at(0, 18, 0)))
    }

    @Test
    fun overlappingRulesMergeIntoOneWindow() {
        val ev = evaluator(listOf(
            rule("r1", "blockDuring", 9, 0, 13, 0),
            rule("r2", "blockDuring", 12, 0, 17, 0)
        ))
        val window = ev.findSilencedWindow("com.whatsapp", at(0, 10, 0))
        assertEquals(at(0, 9, 0), window!!.first)
        assertEquals(at(0, 17, 0), window.second)
    }

    @Test
    fun overnightRuleEndsNextMorning() {
        val ev = evaluator(listOf(rule("r1", "blockDuring", 22, 0, 7, 0)))
        val window = ev.findSilencedWindow("com.whatsapp", at(0, 23, 30))
        assertEquals(at(0, 22, 0), window!!.first)
        assertEquals(at(1, 7, 0), window.second)
    }

    @Test
    fun temporaryMuteIsItsOwnWindow() {
        val start = at(0, 10, 0)
        val end = start + 60 * 60_000L
        val ev = evaluator(emptyList(),
            """{"id": "o1", "appId": "global_mute", "mode": "block", "startMs": $start, "endMs": $end}""")
        val window = ev.findSilencedWindow("com.whatsapp", start + 5 * 60_000L)
        assertEquals(start, window!!.first)
        assertEquals(end - 60_000L, window.second)
    }

    @Test
    fun permanentMuteHasNoWindow() {
        val ev = evaluator(listOf(rule("r1", "allDayBlock", 0, 0, 23, 59)))
        assertNull(ev.findSilencedWindow("com.whatsapp", at(0, 12, 0)))
    }

    @Test
    fun allowedTimeHasNoWindow() {
        val ev = evaluator(listOf(rule("r1", "blockDuring", 9, 0, 17, 0)))
        assertNull(ev.findSilencedWindow("com.whatsapp", at(0, 18, 30)))
    }

    @Test
    fun timeZoneChangeShiftsSilencedWindowBounds() {
        val originalTz = java.util.TimeZone.getDefault()
        try {
            val utc = java.util.TimeZone.getTimeZone("UTC")
            val utcPlus2 = java.util.TimeZone.getTimeZone("GMT+02:00")
            val ev = evaluator(listOf(rule("r1", "blockDuring", 9, 0, 17, 0)))

            java.util.TimeZone.setDefault(utc)
            val tenUtc = Calendar.getInstance(utc).apply {
                set(2026, Calendar.JUNE, 10, 10, 0, 0)
                set(Calendar.MILLISECOND, 0)
            }.timeInMillis
            val utcWindow = ev.findSilencedWindow("com.whatsapp", tenUtc)!!
            val expectedUtcEnd = Calendar.getInstance(utc).apply {
                set(2026, Calendar.JUNE, 10, 17, 0, 0)
                set(Calendar.MILLISECOND, 0)
            }.timeInMillis
            assertEquals(expectedUtcEnd, utcWindow.second)

            java.util.TimeZone.setDefault(utcPlus2)
            val shiftedWindow = ev.findSilencedWindow("com.whatsapp", tenUtc)!!
            val expectedPlus2End = Calendar.getInstance(utcPlus2).apply {
                set(2026, Calendar.JUNE, 10, 17, 0, 0)
                set(Calendar.MILLISECOND, 0)
            }.timeInMillis
            assertEquals(expectedPlus2End, shiftedWindow.second)
            assertEquals(utcWindow.second - 2 * 60 * 60_000L, shiftedWindow.second)
        } finally {
            java.util.TimeZone.setDefault(originalTz)
        }
    }

    private fun utcAt(year: Int, month: Int, day: Int, hour: Int, minute: Int): Long =
        Calendar.getInstance(java.util.TimeZone.getTimeZone("UTC")).apply {
            set(year, month, day, hour, minute, 0)
            set(Calendar.MILLISECOND, 0)
        }.timeInMillis

    @Test
    fun permanentBlockShortCircuitsWithoutScanning() {
        val originalTz = java.util.TimeZone.getDefault()
        try {
            java.util.TimeZone.setDefault(java.util.TimeZone.getTimeZone("UTC"))
            val wedTen = utcAt(2026, Calendar.JUNE, 10, 10, 0)

            // 1. Single allDayBlock covering all 7 days
            val allDayEv = evaluator(listOf(rule("r1", "allDayBlock", 0, 0, 23, 59)))
            assertNull(allDayEv.findSilencedWindow("com.whatsapp", wedTen))
            assertEquals(0, allDayEv.lastWindowProbeCount)

            // 2. Overlapping blockDuring rules covering 24x7
            val overlapEv = evaluator(
                listOf(
                    rule("r1", "blockDuring", 0, 0, 14, 0),
                    rule("r2", "blockDuring", 13, 0, 23, 59)
                )
            )
            assertNull(overlapEv.findSilencedWindow("com.whatsapp", wedTen))
            assertEquals(0, overlapEv.lastWindowProbeCount)

            // 3. Overnight + daytime pair covering 24x7
            val overnightEv = evaluator(
                listOf(
                    rule("r1", "blockDuring", 20, 0, 8, 0),
                    rule("r2", "blockDuring", 8, 0, 20, 0)
                )
            )
            assertNull(overnightEv.findSilencedWindow("com.whatsapp", wedTen))
            assertEquals(0, overnightEv.lastWindowProbeCount)

            // 4. Strict Mode unmanaged app
            val strictEv = NativeScheduleEvaluator().apply {
                parsePayload("""{"unmanagedAppsUntouched": false, "managedApps": [], "schedules": [], "overrides": []}""")
            }
            assertNull(strictEv.findSilencedWindow("com.unmanaged.app", wedTen))
            assertEquals(0, strictEv.lastWindowProbeCount)

            // 5. allowDuring shadowed by a 24x7 block
            val shadowedAllowEv = evaluator(
                listOf(
                    rule("r1", "allDayBlock", 0, 0, 23, 59),
                    rule("r2", "allowDuring", 9, 0, 17, 0)
                )
            )
            assertNull(shadowedAllowEv.findSilencedWindow("com.whatsapp", wedTen))
            assertEquals(0, shadowedAllowEv.lastWindowProbeCount)
        } finally {
            java.util.TimeZone.setDefault(originalTz)
        }
    }

    @Test
    fun permanentBlockWithSurroundingAllowOverridesReturnsExactWindow() {
        val originalTz = java.util.TimeZone.getDefault()
        try {
            java.util.TimeZone.setDefault(java.util.TimeZone.getTimeZone("UTC"))
            val wedEight = utcAt(2026, Calendar.JUNE, 10, 8, 0)
            val wedNine = utcAt(2026, Calendar.JUNE, 10, 9, 0)
            val wedTen = utcAt(2026, Calendar.JUNE, 10, 10, 0)
            val wedElevenFiftyNine = utcAt(2026, Calendar.JUNE, 10, 11, 59)
            val wedTwelve = utcAt(2026, Calendar.JUNE, 10, 12, 0)
            val wedThirteen = utcAt(2026, Calendar.JUNE, 10, 13, 0)

            val surroundedEv = evaluator(
                listOf(rule("r1", "allDayBlock", 0, 0, 23, 59)),
                overrides = """
                    {"id": "ov1", "appId": "app_wa", "mode": "allow", "startMs": $wedEight, "endMs": $wedNine},
                    {"id": "ov2", "appId": "global_allow", "mode": "allow", "startMs": $wedTwelve, "endMs": $wedThirteen}
                """.trimIndent()
            )
            val window = surroundedEv.findSilencedWindow("com.whatsapp", wedTen)!!
            assertEquals(wedNine, window.first)
            assertEquals(wedElevenFiftyNine, window.second)

            val futureOnlyEv = evaluator(
                listOf(rule("r1", "allDayBlock", 0, 0, 23, 59)),
                overrides = """{"id": "ov2", "appId": "global_allow", "mode": "allow", "startMs": $wedTwelve, "endMs": $wedThirteen}"""
            )
            assertNull(futureOnlyEv.findSilencedWindow("com.whatsapp", wedTen))
            assertEquals(0, futureOnlyEv.lastWindowProbeCount)
        } finally {
            java.util.TimeZone.setDefault(originalTz)
        }
    }

    @Test
    fun partialWeekBlockStillReturnsFiniteWindow() {
        val originalTz = java.util.TimeZone.getDefault()
        try {
            java.util.TimeZone.setDefault(java.util.TimeZone.getTimeZone("UTC"))
            val monToSat = """
                {"id": "r1", "appId": "app_wa", "enabled": true, "mode": "allDayBlock",
                 "startTime": {"hour": 0, "minute": 0}, "endTime": {"hour": 23, "minute": 59},
                 "daysOfWeek": [1, 2, 3, 4, 5, 6]}
            """.trimIndent()
            val ev = evaluator(listOf(monToSat))
            // 2026-06-10 is Wednesday; Monday is 2026-06-08; Saturday is 2026-06-13
            val window = ev.findSilencedWindow("com.whatsapp", utcAt(2026, Calendar.JUNE, 10, 10, 0))!!
            assertEquals(utcAt(2026, Calendar.JUNE, 8, 0, 0), window.first)
            assertEquals(utcAt(2026, Calendar.JUNE, 13, 23, 59), window.second)
        } finally {
            java.util.TimeZone.setDefault(originalTz)
        }
    }
}
