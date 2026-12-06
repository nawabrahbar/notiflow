package com.notificationhandler.notification_handler

import android.content.Context
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.json.JSONArray
import org.junit.After
import org.junit.Assert.*
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class NotiflowDatabaseTest {
    private val name = "notiflow-instrumentation-test.db"
    private lateinit var context: Context
    private lateinit var database: NotiflowDatabase

    @Before
    fun setup() {
        context = InstrumentationRegistry.getInstrumentation().targetContext
        context.deleteDatabase(name)
        database = NotiflowDatabase(context, name)
    }

    @After
    fun cleanup() {
        database.close()
        context.deleteDatabase(name)
    }

    private fun event(key: String, time: Long, title: String = "Message") =
        NotiflowDatabase.EventInput(
            "com.example.chat", "Chat", title, "Hello", "", "msg", time,
            key, "", true, "Scheduled", "Work", null, false
        )

    @Test
    fun resetAllDataClearsAllUserTablesAndRestoresInsightsDefaults() {
        val now = System.currentTimeMillis()
        val window = database.upsertWindow("com.example.chat", "Chat", "Work", now - 1000, now + 1000)
        database.recordEvent(event("held", now), window, 2000)
        database.holdNotification("held", "com.example.chat", window, now + 1000)
        database.setInsightsEnabled(false)
        database.writableDatabase.execSQL("INSERT OR REPLACE INTO insight_active VALUES('active', ?)", arrayOf(now))
        database.writableDatabase.execSQL(
            "INSERT INTO insight_summaries VALUES('com.example.chat', ?, ?, 'allowed')", arrayOf(now, now)
        )

        database.resetAllData()

        for (table in listOf(
            "held_notifications", "notification_events", "rule_windows",
            "insight_hours", "insight_active", "insight_summaries"
        )) {
            database.readableDatabase.rawQuery("SELECT COUNT(*) FROM $table", null).use {
                assertTrue(it.moveToFirst())
                assertEquals(table, 0, it.getInt(0))
            }
        }
        assertTrue(database.getInsightsJson().contains("\"enabled\":true"))
        database.readableDatabase.rawQuery("SELECT COUNT(*) FROM insight_coverage WHERE end_ms IS NULL", null).use {
            assertTrue(it.moveToFirst())
            assertEquals(1, it.getInt(0))
        }
    }

    @Test
    fun historySourceSurvivesUpdatesAndPerAppDeletionKeepsOtherActivity() {
        val window = database.upsertWindow("com.example.chat", "Chat", "Quick Mute", 1000, 9000)
        database.recordEvent(event("history", 2000).copy(isHistoryOnly = true), window, 2000)
        database.recordEvent(event("history", 5000, "Updated").copy(isHistoryOnly = false), window, 2000)
        database.recordEvent(event("rules", 8000, "Scheduled"), window, 2000)
        database.recordEvent(
            event("other", 8000).copy(packageName = "com.other", isHistoryOnly = true), null, 2000
        )
        val before = JSONArray(database.getEventsJson(0))
        val updated = (0 until before.length()).map { before.getJSONObject(it) }
            .single { it.getString("title") == "Updated" }
        assertTrue(updated.getBoolean("isHistoryOnly"))
        val digestBefore = JSONArray(database.getDigestJson(100000)).getJSONObject(0).getJSONArray("events")
        assertEquals(1, (0 until digestBefore.length()).count {
            digestBefore.getJSONObject(it).getBoolean("isHistoryOnly")
        })

        database.deleteHistoryForApp("com.example.chat")
        val after = JSONArray(database.getEventsJson(0))
        assertEquals(2, after.length())
        val digestAfter = JSONArray(database.getDigestJson(100000)).getJSONObject(0).getJSONArray("events")
        assertEquals(1, digestAfter.length())
        assertEquals("Scheduled", digestAfter.getJSONObject(0).getString("title"))
    }

    @Test
    fun versionTwoUpgradeKeepsExistingRowsWithoutHistoryClassification() {
        database.close()
        context.openOrCreateDatabase(name, Context.MODE_PRIVATE, null).use { db ->
            db.execSQL("""
                CREATE TABLE notification_events (
                    id INTEGER PRIMARY KEY AUTOINCREMENT, package_name TEXT NOT NULL,
                    app_name TEXT, title TEXT, message TEXT, sub_text TEXT, category TEXT,
                    post_time_ms INTEGER NOT NULL, notification_key TEXT, conversation_key TEXT,
                    action TEXT NOT NULL, reason TEXT, rule_name TEXT, time_window TEXT,
                    window_id INTEGER, is_group_summary INTEGER NOT NULL DEFAULT 0, delivery TEXT
                )
            """.trimIndent())
            db.execSQL("""
                INSERT INTO notification_events(package_name,title,post_time_ms,action)
                VALUES('com.example.chat','Before upgrade',1000,'allowed')
            """.trimIndent())
            db.execSQL("""
                CREATE TABLE rule_windows (
                    id INTEGER PRIMARY KEY AUTOINCREMENT, package_name TEXT NOT NULL,
                    app_name TEXT, rule_name TEXT, start_ms INTEGER NOT NULL,
                    end_ms INTEGER NOT NULL, reviewed INTEGER NOT NULL DEFAULT 0,
                    digest_posted INTEGER NOT NULL DEFAULT 0
                )
            """.trimIndent())
            db.execSQL("""
                INSERT INTO rule_windows(package_name,start_ms,end_ms)
                VALUES('com.example.chat',1000,9000)
            """.trimIndent())
            db.version = 2
        }
        database = NotiflowDatabase(context, name)
        val events = JSONArray(database.getEventsJson(0))
        assertEquals(1, events.length())
        assertEquals("Before upgrade", events.getJSONObject(0).getString("title"))
        assertFalse(events.getJSONObject(0).getBoolean("isHistoryOnly"))
        fun backupId(table: String): String =
            database.readableDatabase.rawQuery("SELECT backup_id FROM $table", null).use {
                assertTrue(it.moveToFirst())
                it.getString(0).also { id -> assertTrue(id.isNotBlank()) }
            }
        val eventId = backupId("notification_events")
        val windowId = backupId("rule_windows")
        database.close()
        database = NotiflowDatabase(context, name)
        assertEquals(eventId, backupId("notification_events"))
        assertEquals(windowId, backupId("rule_windows"))
    }

    @Test
    fun backupIdentitiesStayStableOnUpdatesAndDifferForDistinctRows() {
        val window = database.upsertWindow("com.example.chat", "Chat", "Work", 1000, 9000)
        database.recordEvent(event("first", 2000), window, 2000)
        fun ids(table: String): List<String> =
            database.readableDatabase.rawQuery("SELECT backup_id FROM $table ORDER BY id", null).use { c ->
                buildList { while (c.moveToNext()) add(c.getString(0)) }
            }
        val originalEventId = ids("notification_events").single()
        val originalWindowId = ids("rule_windows").single()

        database.recordEvent(event("first", 3000, "Updated"), window, 2000)
        database.upsertWindow("com.example.chat", "Chat", "Work", 1000, 10000)
        database.recordEvent(event("second", 6000), window, 2000)

        assertEquals(originalWindowId, ids("rule_windows").single())
        val eventIds = ids("notification_events")
        assertEquals(originalEventId, eventIds.first())
        assertEquals(2, eventIds.toSet().size)
    }

    @Test
    fun backupSnapshotIncludesOnlySelectedRecentDataAndDeduplicatesOverlaps() {
        val now = System.currentTimeMillis()
        val window = database.upsertWindow("com.example.chat", "Chat", "Work", now - 300_000, now - 120_000)
        database.recordEvent(event("history", now - 180_000).copy(isHistoryOnly = true), window, 2000)
        database.recordEvent(event("allowed", now - 90_000).copy(isBlocked = false), null, 2000)
        database.recordEvent(event("old", now - NotiflowDatabase.RETENTION_MS - 1), null, 2000)

        val selected = org.json.JSONObject(database.getBackupSnapshot(setOf("history", "silenced", "digest"), false, now))
        assertFalse(selected.has("insights"))
        val activity = selected.getJSONObject("activity")
        val events = activity.getJSONArray("events")
        assertEquals(1, events.length())
        assertTrue(events.getJSONObject(0).getBoolean("historyOnly"))
        assertEquals(1, activity.getJSONArray("windows").length())
        assertEquals(activity.getJSONArray("windows").getJSONObject(0).getString("id"), events.getJSONObject(0).getString("windowId"))
        val ranges = activity.getJSONArray("ranges")
        assertEquals(3, ranges.length())
        for (i in 0 until ranges.length()) {
            assertEquals(now - 180_000, ranges.getJSONObject(i).getLong("startMs"))
            assertEquals(now - 180_000, ranges.getJSONObject(i).getLong("endMs"))
        }

        val insights = org.json.JSONObject(database.getBackupSnapshot(emptySet(), true, now))
        assertFalse(insights.has("activity"))
        assertTrue(insights.getJSONObject("insights").getJSONArray("buckets").length() > 0)
        val noDigest = org.json.JSONObject(database.getBackupSnapshot(setOf("history"), false, now))
            .getJSONObject("activity")
        assertEquals(0, noDigest.getJSONArray("windows").length())
        assertFalse(noDigest.getJSONArray("events").getJSONObject(0).has("windowId"))
    }

    @Test
    fun backupSnapshotRejectsUnknownCategories() {
        try {
            database.getBackupSnapshot(setOf("unexpected"), false, System.currentTimeMillis())
            fail("Unknown categories must be rejected")
        } catch (_: IllegalArgumentException) {
            assertEquals(0, JSONArray(database.getEventsJson(0)).length())
        }

        @Test
        fun restoreCountsOnlyExpiredEventsInSelectedCategories() {
            val now = System.currentTimeMillis()
            val old = now - NotiflowDatabase.RETENTION_MS - 1
            val snapshot = """{"activity":{"ranges":[],"windows":[],"events":[
                {"id":"history","packageName":"com.example.chat","timestampMs":$old,"action":"allowed","historyOnly":true},
                {"id":"other","packageName":"com.example.chat","timestampMs":$old,"action":"silenced","historyOnly":false}
            ]}}"""
            val result = database.restoreBackupSnapshot(
                snapshot, setOf("com.example.chat"), setOf("history"), false,
                emptySet(), false, now
            )
            assertEquals(1, result.getInt("oldEvents"))
            assertEquals(0, result.getInt("events"))
        }
    }

    @Test
    fun groupSummaryRepeatingAMessageIsHidden() {
        val message = event("child", 2000)
        val summary = message.copy(notificationKey = "summary", postTimeMs = 2010, isGroupSummary = true)
        assertTrue(database.recordEvent(message, null, 2000))
        assertFalse(database.recordEvent(summary, null, 2000))

        // A summary that arrived before its message is still hidden from the log.
        database.recordEvent(summary.copy(postTimeMs = 9000), null, 2000)
        database.recordEvent(event("later", 9010, "Other"), null, 2000)
        val events = JSONArray(database.getEventsJson(0))
        assertEquals(2, events.length())
        assertEquals("Other", events.getJSONObject(0).getString("title"))
    }

    @Test
    fun migrationIsAtomicAndIdempotent() {
        val legacy = """[{"packageName":"com.example.chat","timestampMs":1000,"title":"Old"}]"""
        database.importLegacyEvents(legacy)
        database.importLegacyEvents(legacy)
        assertEquals(1, JSONArray(database.getEventsJson(0)).length())
    }

    @Test
    fun malformedMigrationDoesNotCommitOrPreventRetry() {
        try {
            database.importLegacyEvents("""[{"packageName":"com.example.chat"},{}]""")
            fail("Malformed activity must not be discarded")
        } catch (_: Exception) {
            assertEquals(0, JSONArray(database.getEventsJson(0)).length())
        }
        database.importLegacyEvents("""[{"packageName":"com.example.chat","timestampMs":1000}]""")
        assertEquals(1, JSONArray(database.getEventsJson(0)).length())
    }

    @Test
    fun distinctKeysCountSeparatelyAndUpdatesDeduplicate() {
        val window = database.upsertWindow("com.example.chat", "Chat", "Work", 1000, 5000)
        database.recordEvent(event("first", 2000), window, 2000)
        database.recordEvent(event("second", 2500), window, 2000)
        database.recordEvent(event("first", 3000, "Updated"), window, 2000)
        val digest = JSONArray(database.getDigestJson(65000))
        assertEquals(1, digest.length())
        assertEquals(2, digest.getJSONObject(0).getJSONArray("events").length())
        assertEquals(2, JSONArray(database.getEventsJson(0)).length())
    }

    @Test
    fun insightsSurviveLogDeletionAndDoNotCountUpdatesTwice() {
        val now = System.currentTimeMillis()
        database.recordEvent(event("first", now), null, 2000)
        database.recordEvent(event("first", now + 3000, "Updated"), null, 2000)
        database.clearAll()
        database.recordEvent(event("first", now + 6000, "Updated again"), null, 2000)
        var insights = org.json.JSONObject(database.getInsightsJson())
        assertEquals(1, insights.getJSONArray("buckets").getJSONObject(0).getInt("silenced"))
        database.forgetInsightNotification("first")
        database.recordEvent(event("first", now + 9000, "New notification"), null, 2000)
        insights = org.json.JSONObject(database.getInsightsJson())
        assertEquals(2, insights.getJSONArray("buckets").getJSONObject(0).getInt("silenced"))
        database.clearInsights()
        assertEquals(0, org.json.JSONObject(database.getInsightsJson()).getJSONArray("buckets").length())
        assertTrue(JSONArray(database.getEventsJson(0)).length() > 0)
    }

    @Test
    fun insightsRespectCollectionToggleAndReplaceSummaryCounts() {
        val now = System.currentTimeMillis()
        database.recordEvent(event("summary", now).copy(isGroupSummary = true), null, 2000)
        database.recordEvent(event("child", now + 1000), null, 2000)
        val bucket = org.json.JSONObject(database.getInsightsJson()).getJSONArray("buckets").getJSONObject(0)
        assertEquals(1, bucket.getInt("silenced"))
        database.setInsightsEnabled(false)
        database.recordEvent(event("paused", now + 5000), null, 2000)
        database.setInsightsEnabled(true)
        database.recordEvent(event("resumed", now + 8000), null, 2000)
        val result = org.json.JSONObject(database.getInsightsJson())
        assertEquals(2, result.getJSONArray("buckets").getJSONObject(0).getInt("silenced"))
        assertEquals(2, result.getJSONArray("coverage").length())
    }

    @Test
    fun clearingSelectedAppsKeepsOtherEventsAndInsightCounts() {
        val now = System.currentTimeMillis()
        database.recordEvent(event("first", now), null, 2000)
        database.recordEvent(event("second", now).copy(packageName = "com.other"), null, 2000)
        database.deleteActivityForApps(listOf("com.example.chat"))
        val events = JSONArray(database.getEventsJson(0))
        assertEquals(1, events.length())
        assertEquals("com.other", events.getJSONObject(0).getString("packageName"))
        assertEquals(2, org.json.JSONObject(database.getInsightsJson()).getJSONArray("buckets").length())
    }

    @Test
    fun ruleExtendedAfterItsNotificationGetsANewWindow() {
        val first = database.upsertWindow("com.example.chat", "Chat", "Work", 1000, 5000)
        database.recordEvent(event("first", 2000), first, 2000)
        database.markDigestPosted(listOf(first), NotiflowDatabase.DIGEST_SHOWN)
        database.markWindowsReviewed(listOf(first), 70000)

        val second = database.upsertWindow("com.example.chat", "Chat", "Work", 1000, 9000)
        assertNotEquals(first, second)
        database.recordEvent(event("second", 8000), second, 8000)
        assertEquals(listOf(second), database.getDueDigestWindows(70000).map { it.id })
        assertEquals(second, database.upsertWindow("com.example.chat", "Chat", "Work", 1000, 9500))

        val windows = JSONArray(database.getDigestJson(100000))
        val extended = (0 until windows.length()).map { windows.getJSONObject(it) }.first { it.getLong("id") == second }
        assertEquals(5000, extended.getLong("startMs"))
    }

        @Test
    fun reviewedStatePersistsAndPruningRemovesOldEvents() {
        val old = database.upsertWindow("old", "Old", null, 0, 1000)
        database.recordEvent(event("old", 500).copy(packageName = "old"), old, 2000)
        val recent = database.upsertWindow("com.example.chat", "Chat", null, 10000, 20000)
        database.recordEvent(event("new", 15000), recent, 2000)
        database.markWindowsReviewed(listOf(recent))
        database.close()
        database = NotiflowDatabase(context, name)
        val digest = JSONArray(database.getDigestJson(100000))
        assertTrue(digest.getJSONObject(0).getBoolean("reviewed"))
        database.pruneOlderThan(5000)
        assertEquals(1, JSONArray(database.getEventsJson(0)).length())
        assertEquals(1, JSONArray(database.getDigestJson(100000)).length())
    }

    @Test
    fun retentionPrunesEventsJustOverThirtyDaysButKeepsBoundary() {
        val now = 2 * NotiflowDatabase.RETENTION_MS
        val cutoff = now - NotiflowDatabase.RETENTION_MS
        database.recordEvent(event("expired", cutoff - 1), null, 2000)
        database.recordEvent(event("boundary", cutoff), null, 2000)
        database.pruneOlderThan(cutoff)
        val events = JSONArray(database.getEventsJson(0))
        assertEquals(1, events.length())
        assertEquals(cutoff, events.getJSONObject(0).getLong("timestampMs"))
    }

    private fun insightTotals(): Pair<Int, Int> {
        val buckets = org.json.JSONObject(database.getInsightsJson()).getJSONArray("buckets")
        var allowed = 0
        var silenced = 0
        for (i in 0 until buckets.length()) {
            val bucket = buckets.getJSONObject(i)
            allowed += bucket.getInt("allowed")
            silenced += bucket.getInt("silenced")
        }
        return allowed to silenced
    }

    private fun eventTitles(): Set<String> {
        val events = JSONArray(database.getEventsJson(0))
        return (0 until events.length()).map { events.getJSONObject(it).getString("title") }.toSet()
    }

    @Test
    fun scopedActivityClearRejectsUnknownScope() {
        try {
            database.deleteActivityForApps(listOf("com.example.chat"), "unknown")
            fail("Unknown scope must be rejected for deleteActivityForApps")
        } catch (_: IllegalArgumentException) {
        }
        try {
            database.deleteAllActivityDetails("unknown")
            fail("Unknown scope must be rejected for deleteAllActivityDetails")
        } catch (_: IllegalArgumentException) {
        }
    }

    @Test
    fun scopedClearAllRemovesTargetedOrAllEventsAndKeepsInsights() {
        val now = System.currentTimeMillis()
        database.recordEvent(event("a1", now, "ChatSilenced"), null, 2000)
        database.recordEvent(event("a2", now + 100, "ChatAllowed").copy(isBlocked = false), null, 2000)
        database.recordEvent(event("a3", now + 200, "ChatHistory").copy(isBlocked = false, isHistoryOnly = true), null, 2000)
        database.recordEvent(event("b1", now + 300, "OtherSilenced").copy(packageName = "com.other"), null, 2000)
        val insightsBefore = insightTotals()
        assertEquals(2 to 2, insightsBefore)

        database.deleteActivityForApps(listOf("com.example.chat"), "all", now)
        assertEquals(setOf("OtherSilenced"), eventTitles())
        assertEquals(insightsBefore, insightTotals())

        database.deleteAllActivityDetails("all", now)
        assertEquals(0, JSONArray(database.getEventsJson(0)).length())
        assertEquals(insightsBefore, insightTotals())
    }

    @Test
    fun scopedClearDigestDetachesCompletedWindowsWithoutDeletingEventsOrActiveWindows() {
        val now = System.currentTimeMillis()
        val chatCompleted = database.upsertWindow("com.example.chat", "Chat", "Work", now - 240_000, now - 60_000)
        val otherCompleted = database.upsertWindow("com.other", "Other", "Focus", now - 240_000, now - 60_000)
        val chatActive = database.upsertWindow("com.example.chat", "Chat", "Night", now - 30_000, now)

        database.recordEvent(event("c1", now - 120_000, "ChatCompletedDigest"), chatCompleted, 2000)
        database.recordEvent(event("o1", now - 110_000, "OtherCompletedDigest").copy(packageName = "com.other"), otherCompleted, 2000)
        database.recordEvent(event("c2", now - 10_000, "ChatActiveDigest"), chatActive, 2000)
        val insightsBefore = insightTotals()
        assertEquals(0 to 3, insightsBefore)

        assertEquals(2, JSONArray(database.getDigestJson(now)).length())

        database.deleteActivityForApps(listOf("com.example.chat"), "digest", now)
        val digestAfterAppClear = JSONArray(database.getDigestJson(now))
        assertEquals(1, digestAfterAppClear.length())
        assertEquals("com.other", digestAfterAppClear.getJSONObject(0).getString("packageName"))
        assertEquals(
            setOf("ChatCompletedDigest", "OtherCompletedDigest", "ChatActiveDigest"),
            eventTitles()
        )
        assertEquals(insightsBefore, insightTotals())

        fun windowReviewed(id: Long): Int = database.readableDatabase.rawQuery(
            "SELECT reviewed FROM rule_windows WHERE id = ?",
            arrayOf(id.toString())
        ).use { c -> assertTrue(c.moveToFirst()); c.getInt(0) }

        assertEquals(1, windowReviewed(chatCompleted))
        assertEquals(0, windowReviewed(otherCompleted))
        assertEquals(0, windowReviewed(chatActive))

        database.deleteAllActivityDetails("digest", now)
        assertEquals(0, JSONArray(database.getDigestJson(now)).length())
        assertEquals(
            setOf("ChatCompletedDigest", "OtherCompletedDigest", "ChatActiveDigest"),
            eventTitles()
        )
        assertEquals(1, windowReviewed(otherCompleted))
        assertEquals(0, windowReviewed(chatActive))
        // Active window still shows up in digest once its minute finishes.
        val futureDigest = JSONArray(database.getDigestJson(now + 60_000))
        assertEquals(1, futureDigest.length())
        assertEquals(chatActive, futureDigest.getJSONObject(0).getLong("id"))
        assertEquals(insightsBefore, insightTotals())
    }

    @Test
    fun scopedClearHistorySilencedAndAllowedDeleteOnlyMatchingEventsAndKeepInsights() {
        val now = System.currentTimeMillis()
        database.recordEvent(event("ch1", now, "ChatHistory").copy(isBlocked = false, isHistoryOnly = true), null, 2000)
        database.recordEvent(event("oh1", now + 100, "OtherHistory").copy(packageName = "com.other", isBlocked = false, isHistoryOnly = true), null, 2000)
        database.recordEvent(event("cs1", now + 200, "ChatSilenced").copy(isBlocked = true, isHistoryOnly = false), null, 2000)
        database.recordEvent(event("os1", now + 300, "OtherSilenced").copy(packageName = "com.other", isBlocked = true, isHistoryOnly = false), null, 2000)
        database.recordEvent(event("ca1", now + 400, "ChatAllowed").copy(isBlocked = false, isHistoryOnly = false), null, 2000)
        database.recordEvent(event("oa1", now + 500, "OtherAllowed").copy(packageName = "com.other", isBlocked = false, isHistoryOnly = false), null, 2000)
        val insightsBefore = insightTotals()
        assertEquals(4 to 2, insightsBefore)

        // History scope
        database.deleteActivityForApps(listOf("com.example.chat"), "history", now)
        assertEquals(
            setOf("OtherHistory", "ChatSilenced", "OtherSilenced", "ChatAllowed", "OtherAllowed"),
            eventTitles()
        )
        database.deleteAllActivityDetails("history", now)
        assertEquals(
            setOf("ChatSilenced", "OtherSilenced", "ChatAllowed", "OtherAllowed"),
            eventTitles()
        )
        assertEquals(insightsBefore, insightTotals())

        // Silenced scope
        database.deleteActivityForApps(listOf("com.example.chat"), "silenced", now)
        assertEquals(
            setOf("OtherSilenced", "ChatAllowed", "OtherAllowed"),
            eventTitles()
        )
        database.deleteAllActivityDetails("silenced", now)
        assertEquals(
            setOf("ChatAllowed", "OtherAllowed"),
            eventTitles()
        )
        assertEquals(insightsBefore, insightTotals())

        // Re-add a history-only allowed event and a silenced event to verify "allowed" excludes both.
        database.recordEvent(event("ch2", now + 600, "ChatHistoryAllowed").copy(isBlocked = false, isHistoryOnly = true), null, 2000)
        database.recordEvent(event("cs2", now + 700, "ChatSilencedAgain").copy(isBlocked = true, isHistoryOnly = false), null, 2000)
        val insightsAfterAdds = insightTotals()
        assertEquals(5 to 3, insightsAfterAdds)

        database.deleteActivityForApps(listOf("com.example.chat"), "allowed", now)
        assertEquals(
            setOf("OtherAllowed", "ChatHistoryAllowed", "ChatSilencedAgain"),
            eventTitles()
        )
        database.deleteAllActivityDetails("allowed", now)
        assertEquals(
            setOf("ChatHistoryAllowed", "ChatSilencedAgain"),
            eventTitles()
        )
        assertEquals(insightsAfterAdds, insightTotals())
    }

    @Test
    fun unreviewedEndedWindowsInRangeFiltersBySlotBoundsAndState() {
        val slotStart = 1_000_000L
        val slotEnd = 2_000_000L
        val now = 2_500_000L

        // Ends exactly at slotStart (release = slotStart) -> excluded from (slotStart, slotEnd]
        val beforeSlot = database.upsertWindow("com.before", "Before", "Work", slotStart - 120_000, slotStart - 60_000)
        database.recordEvent(event("k1", slotStart - 90_000).copy(packageName = "com.before", appName = "Before"), beforeSlot, 2000)

        // Ends inside slot -> included
        val insideSlot = database.upsertWindow("com.inside", "Inside", "Work", slotStart + 10_000, slotStart + 120_000)
        database.recordEvent(event("k2", slotStart + 60_000).copy(packageName = "com.inside", appName = "Inside"), insideSlot, 2000)

        // Ends exactly at slotEnd (release = slotEnd) -> included
        val atSlotEnd = database.upsertWindow("com.atend", "AtEnd", "Work", slotEnd - 120_000, slotEnd - 60_000)
        database.recordEvent(event("k3", slotEnd - 90_000).copy(packageName = "com.atend", appName = "AtEnd"), atSlotEnd, 2000)

        // Already posted -> excluded
        val alreadyPosted = database.upsertWindow("com.posted", "Posted", "Work", slotStart + 20_000, slotStart + 80_000)
        database.recordEvent(event("k4", slotStart + 30_000).copy(packageName = "com.posted", appName = "Posted"), alreadyPosted, 2000)
        database.markDigestPosted(listOf(alreadyPosted), NotiflowDatabase.DIGEST_SHOWN)

        // Already reviewed -> excluded
        val alreadyReviewed = database.upsertWindow("com.reviewed", "Reviewed", "Work", slotStart + 20_000, slotStart + 80_000)
        database.recordEvent(event("k5", slotStart + 30_000).copy(packageName = "com.reviewed", appName = "Reviewed"), alreadyReviewed, 2000)
        database.markWindowsReviewed(listOf(alreadyReviewed), now)

        // Still running at now -> excluded
        val stillRunning = database.upsertWindow("com.running", "Running", "Work", slotStart + 20_000, now)
        database.recordEvent(event("k6", slotStart + 30_000).copy(packageName = "com.running", appName = "Running"), stillRunning, 2000)

        // Only group summary event -> excluded
        val summaryOnly = database.upsertWindow("com.summary", "Summary", "Work", slotStart + 20_000, slotStart + 80_000)
        database.recordEvent(
            event("k7", slotStart + 30_000).copy(packageName = "com.summary", appName = "Summary", isGroupSummary = true),
            summaryOnly,
            2000
        )

        val due = database.getUnreviewedEndedWindowsInRange(slotStart, slotEnd, now)
        assertEquals(listOf(insideSlot, atSlotEnd), due.map { it.id })
    }

    @Test
    fun weeklyInsightsSummaryAggregatesRangeAndUsesDisplayNames() {
        val rangeStart = 3_600_000L * 100
        val rangeEnd = rangeStart + 3_600_000L * 10
        val db = database.writableDatabase

        // Outside range (before and after)
        db.execSQL(
            "INSERT INTO insight_hours(package_name, app_name, hour_ms, allowed, silenced) VALUES(?, ?, ?, ?, ?)",
            arrayOf<Any>("com.outside", "Outside", rangeStart - 3_600_000L, 50, 50)
        )
        db.execSQL(
            "INSERT INTO insight_hours(package_name, app_name, hour_ms, allowed, silenced) VALUES(?, ?, ?, ?, ?)",
            arrayOf<Any>("com.outside", "Outside", rangeEnd + 3_600_000L, 40, 40)
        )

        // Inside range
        db.execSQL(
            "INSERT INTO insight_hours(package_name, app_name, hour_ms, allowed, silenced) VALUES(?, ?, ?, ?, ?)",
            arrayOf<Any>("com.example.chat", "Chat App", rangeStart, 3, 2)
        )
        db.execSQL(
            "INSERT INTO insight_hours(package_name, app_name, hour_ms, allowed, silenced) VALUES(?, ?, ?, ?, ?)",
            arrayOf<Any>("com.example.chat", "Chat App", rangeEnd, 4, 1)
        )
        db.execSQL(
            "INSERT INTO insight_hours(package_name, app_name, hour_ms, allowed, silenced) VALUES(?, ?, ?, ?, ?)",
            arrayOf<Any>("com.example.mail", "Mail", rangeStart + 3_600_000L, 2, 1)
        )

        val summary = database.getWeeklyInsightsSummary(rangeStart, rangeEnd)
        assertTrue(summary.enabled)
        assertEquals(13, summary.totalRecorded)
        assertEquals(4, summary.totalSilenced)
        assertEquals("Chat App", summary.busiestAppName)

        // Blank app_name falls back to package name only when no display name exists
        db.execSQL(
            "INSERT INTO insight_hours(package_name, app_name, hour_ms, allowed, silenced) VALUES(?, ?, ?, ?, ?)",
            arrayOf<Any>("com.unnamed", " ", rangeStart + 7_200_000L, 20, 0)
        )
        val fallbackSummary = database.getWeeklyInsightsSummary(rangeStart, rangeEnd)
        assertEquals("com.unnamed", fallbackSummary.busiestAppName)

        // Empty range
        val emptySummary = database.getWeeklyInsightsSummary(rangeEnd + 10_000_000L, rangeEnd + 20_000_000L)
        assertEquals(0, emptySummary.totalRecorded)
        assertEquals(0, emptySummary.totalSilenced)
        assertNull(emptySummary.busiestAppName)
    }

    @Test
    fun isInsightsCollectionEnabledReflectsToggle() {
        assertTrue(database.isInsightsCollectionEnabled())
        database.setInsightsEnabled(false)
        assertFalse(database.isInsightsCollectionEnabled())
        database.setInsightsEnabled(true)
        assertTrue(database.isInsightsCollectionEnabled())
    }
}
