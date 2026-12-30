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
        context.deleteDatabase("$name.encrypted")
        context.deleteDatabase("$name.migrating")
        database = NotiflowDatabase(context, name)
    }

    @After
    fun cleanup() {
        database.close()
        context.deleteDatabase(name)
        context.deleteDatabase("$name.encrypted")
        context.deleteDatabase("$name.migrating")
    }

    private fun event(key: String, time: Long, title: String = "Message") =
        NotiflowDatabase.EventInput(
            "com.example.chat", "Chat", title, "Hello", "", "msg", time,
            key, "", true, "Scheduled", "Work", null, false
        )

    private fun activityVersion(row: org.json.JSONObject): NotiflowDatabase.ActivityEventVersion {
        val summaries = row.getJSONArray("hiddenSummaryVersions")
        return NotiflowDatabase.ActivityEventVersion(
            row.getLong("id"), row.getLong("activityRevision"),
            (0 until summaries.length()).map {
                val summary = summaries.getJSONObject(it)
                NotiflowDatabase.ActivitySummaryVersion(summary.getLong("id"), summary.getLong("revision"))
            }
        )
    }

    @Test
    fun widgetCountsSeparateTodayFromUnreadAndFollowReviewsAndDeletes() {
        val now = System.currentTimeMillis()
        val start = now - 60_000
        val old = database.upsertWindow("com.example.chat", "Chat", null, start - 90_000, start - 10_000)
        val current = database.upsertWindow("com.example.chat", "Chat", null, start, now + 60_000)
        database.recordEvent(event("yesterday", start - 20_000), old, 0)
        database.recordEvent(event("allowed", start + 10_000).copy(isBlocked = false), null, 0)
        database.recordEvent(event("summary", start + 29_000, "Group").copy(isGroupSummary = true), current, 0)
        database.recordEvent(event("today", start + 30_000), current, 0)
        database.recordEvent(event("outside-digest", now), null, 0)
        assertEquals(2, database.widgetUnreadCount())
        assertEquals(2, database.widgetSilencedCount(start, now))
        database.markWindowsReviewed(listOf(old), now)
        assertEquals(1, database.widgetUnreadCount())
        assertEquals(2, database.widgetSilencedCount(start, now))
        database.deleteWindowEvents(listOf(current))
        assertEquals(0, database.widgetUnreadCount())
        assertEquals(1, database.widgetSilencedCount(start, now))
        database.resetAllData()
        assertEquals(0, database.widgetSilencedCount(start, now))
    }

    @Test
    fun notificationPaddingIsCleanedForNewRecordsWithoutRewritingExistingRows() {
        val now = System.currentTimeMillis()
        val padding = ("\u200c\u2003 ").repeat(400)
        val input = event("padded", now).copy(message = "First\n\nLast.\n$padding\u200c")
        assertTrue(database.recordEvent(input, null, 2000))
        assertFalse(database.recordEvent(input.copy(postTimeMs = now + 100), null, 2000))
        database.readableDatabase.rawQuery(
            "SELECT message FROM notification_events WHERE notification_key = ?",
            arrayOf("padded")
        ).use {
            assertTrue(it.moveToFirst())
            assertEquals("First\n\nLast.", it.getString(0))
        }

        assertTrue(database.recordEvent(event("legacy", now + 3000), null, 2000))
        val legacy = "Previously stored.\n${padding.take(90)}"
        database.writableDatabase.execSQL(
            "UPDATE notification_events SET message = ? WHERE notification_key = ?",
            arrayOf(legacy, "legacy")
        )
        assertFalse(
            database.recordEvent(
                event("legacy", now + 3100).copy(message = legacy),
                null,
                2000
            )
        )
        database.readableDatabase.rawQuery(
            "SELECT message FROM notification_events WHERE notification_key = ?",
            arrayOf("legacy")
        ).use {
            assertTrue(it.moveToFirst())
            assertEquals(legacy, it.getString(0))
        }
    }

    @Test
    fun notificationPaddingDoesNotCauseDuplicateDigestUpdates() {
        val now = System.currentTimeMillis()
        val window = database.upsertWindow("com.example.chat", "Chat", "Work", now - 1000, now + 60000)
        val input = event("padded-digest", now).copy(message = "Hello\n${("\u200c\u2003 ").repeat(20)}")
        assertTrue(database.recordEvent(input, window, 2000))
        assertFalse(database.recordEvent(input.copy(postTimeMs = now + 100), window, 2000))
        val rows = JSONArray(database.getEventsJson(now - 1000))
        assertEquals(1, rows.length())
        assertEquals("Hello", rows.getJSONObject(0).getString("message"))
    }

    @Test
    fun legacyImportanceRemainsStoredWithoutAffectingDigestOrSender() {
        val now = System.currentTimeMillis()
        val window = database.upsertWindow("com.example.chat", "Chat", "Work", now - 120000, now - 90000)
        assertTrue(database.recordEvent(event("legacy-important", now - 100000).copy(senderName = "Mom"), window, 2000))
        database.writableDatabase.execSQL(
            "UPDATE notification_events SET is_important = 1, importance_reason = 'Legacy' WHERE notification_key = ?",
            arrayOf("legacy-important")
        )

        val digest = JSONArray(database.getDigestJson(now)).getJSONObject(0)
        val item = digest.getJSONArray("events").getJSONObject(0)
        assertEquals("Mom", item.getString("senderName"))
        assertFalse(item.has("isImportant"))
        assertFalse(item.has("importanceReason"))
        assertFalse(digest.has("importantCount"))
        assertEquals(1, database.getUnreviewedEndedWindowsInRange(now - 60000, now, now).single().count)

        database.readableDatabase.rawQuery(
            "SELECT is_important, importance_reason FROM notification_events WHERE notification_key = ?",
            arrayOf("legacy-important")
        ).use {
            assertTrue(it.moveToFirst())
            assertEquals(1, it.getInt(0))
            assertEquals("Legacy", it.getString(1))
        }
    }

    @Test
    fun legacyDeletionCleansOrphanSummaryButPreservesOtherProfile() {
        val now = System.currentTimeMillis()
        assertTrue(database.recordEvent(event("summary", now, "Summary").copy(isGroupSummary = true), null, 2000))
        assertTrue(database.recordEvent(event("message", now + 10, "Message"), null, 2000))
        assertTrue(database.recordEvent(event("clone-summary", now, "Clone summary").copy(isGroupSummary = true, userId = 999), null, 2000))
        assertTrue(database.recordEvent(event("clone-message", now + 10, "Clone message").copy(userId = 999), null, 2000))
        val events = JSONArray(database.getEventsJson(0))
        val selected = (0 until events.length()).map { events.getJSONObject(it) }
            .single { it.getString("title") == "Message" }

        database.deleteEvents(listOf(selected.getLong("id")))

        database.readableDatabase.rawQuery("SELECT user_id FROM notification_events WHERE is_group_summary = 1", null).use {
            assertTrue(it.moveToFirst())
            assertEquals(999, it.getInt(0))
            assertFalse(it.moveToNext())
        }
    }

    @Test
    fun versionedDeletionPreservesButDoesNotRevealTheCapturedSummary() {
        val now = System.currentTimeMillis()
        assertTrue(database.recordEvent(event("summary", now, "Summary").copy(isGroupSummary = true), null, 2000))
        assertTrue(database.recordEvent(event("message", now + 10, "Message"), null, 2000))
        val before = JSONArray(database.getEventsJson(0))
        assertEquals(1, before.length())
        val message = before.getJSONObject(0)
        assertEquals(1, message.getJSONArray("hiddenSummaryVersions").length())
        val result = database.deleteActivityEventVersions(listOf(activityVersion(message)))
        assertEquals(listOf(message.getLong("id")), result.deletedIds)
        assertEquals(0, JSONArray(database.getEventsJson(0)).length())
        database.close()
        database = NotiflowDatabase(context, name)
        assertEquals(0, JSONArray(database.getEventsJson(0)).length())
        database.writableDatabase.rawQuery("SELECT COUNT(*) FROM notification_events WHERE is_group_summary = 1", null).use {
            assertTrue(it.moveToFirst())
            assertEquals(1, it.getInt(0))
        }
        database.writableDatabase.execSQL("UPDATE notification_events SET title = 'Updated summary' WHERE is_group_summary = 1")
        assertEquals("Updated summary", JSONArray(database.getEventsJson(0)).getJSONObject(0).getString("title"))
        database.resetAllData()
        assertTrue(database.recordEvent(event("after-reset", now + 100, "After reset").copy(isGroupSummary = true), null, 2000))
        assertEquals("After reset", JSONArray(database.getEventsJson(0)).getJSONObject(0).getString("title"))
    }

    @Test
    fun deletionDoesNotSuppressUpdatedOrNewSummaryVersions() {
        val now = System.currentTimeMillis()
        val window = database.upsertWindow("com.example.chat", "Chat", "Work", now - 1000, now + 60000)
        assertTrue(database.recordEvent(event("summary", now, "Summary").copy(isGroupSummary = true), window, 2000))
        assertTrue(database.recordEvent(event("message", now + 10, "Message"), window, 2000))
        val activity = JSONArray(database.getEventsJson(0)).getJSONObject(0)
        val digest = JSONArray(database.getDigestJson(now)).getJSONObject(0).getJSONArray("events").getJSONObject(0)
        assertEquals(activity.getJSONArray("hiddenSummaryVersions").toString(), digest.getJSONArray("hiddenSummaryVersions").toString())
        database.writableDatabase.execSQL("UPDATE notification_events SET title = 'Changed summary' WHERE is_group_summary = 1")
        database.writableDatabase.execSQL(
            "INSERT INTO notification_events(package_name, user_id, title, post_time_ms, action, is_group_summary, backup_id) VALUES(?, ?, ?, ?, ?, ?, ?)",
            arrayOf<Any>("com.example.chat", 0, "New summary", now + 20, "silenced", 1, "new-summary")
        )
        database.deleteActivityEventVersions(listOf(activityVersion(digest)))
        val remaining = JSONArray(database.getEventsJson(0))
        assertEquals(setOf("Changed summary", "New summary"), (0 until remaining.length()).map { remaining.getJSONObject(it).getString("title") }.toSet())
    }

    @Test
    fun summaryMarkerWaitsUntilNoUnselectedSiblingRemains() {
        val now = System.currentTimeMillis()
        assertTrue(database.recordEvent(event("summary", now, "Summary").copy(isGroupSummary = true), null, 2000))
        assertTrue(database.recordEvent(event("one", now + 10, "One"), null, 2000))
        val first = activityVersion(JSONArray(database.getEventsJson(0)).getJSONObject(0))
        assertTrue(database.recordEvent(event("two", now + 20, "Two"), null, 2000))
        database.deleteActivityEventVersions(listOf(first))
        database.readableDatabase.rawQuery("SELECT suppressed_summary_revision FROM notification_events WHERE is_group_summary = 1", null).use {
            assertTrue(it.moveToFirst())
            assertTrue(it.isNull(0))
        }
        val remaining = JSONArray(database.getEventsJson(0))
        assertEquals(1, remaining.length())
        assertEquals("Two", remaining.getJSONObject(0).getString("title"))
        database.deleteActivityEventVersions(listOf(activityVersion(remaining.getJSONObject(0))))
        assertEquals(0, JSONArray(database.getEventsJson(0)).length())
    }

    @Test
    fun deletionOnlySuppressesRelatedSummariesForDeletedVersions() {
        val now = System.currentTimeMillis()
        assertTrue(database.recordEvent(event("summary", now, "Summary").copy(isGroupSummary = true), null, 2000))
        assertTrue(database.recordEvent(event("message", now + 10, "Message"), null, 2000))
        assertTrue(database.recordEvent(event("other-summary", now, "Other summary").copy(isGroupSummary = true, userId = 999), null, 2000))
        val rows = JSONArray(database.getEventsJson(0))
        val message = (0 until rows.length()).map { rows.getJSONObject(it) }.single { it.getString("title") == "Message" }
        val other = (0 until rows.length()).map { rows.getJSONObject(it) }.single { it.getString("title") == "Other summary" }
        val snapshot = activityVersion(message)
        val forged = NotiflowDatabase.ActivitySummaryVersion(other.getLong("id"), other.getLong("activityRevision"))
        val stale = snapshot.copy(revision = snapshot.revision + 1, hiddenSummaries = snapshot.hiddenSummaries + forged)
        assertEquals(listOf(stale.id), database.deleteActivityEventVersions(listOf(stale)).staleIds)
        database.deleteActivityEventVersions(listOf(snapshot.copy(hiddenSummaries = snapshot.hiddenSummaries + forged)))
        val remaining = JSONArray(database.getEventsJson(0))
        assertEquals(1, remaining.length())
        assertEquals("Other summary", remaining.getJSONObject(0).getString("title"))
    }

    @Test
    fun summaryMarkerFailureRollsBackSelectedDeletion() {
        val now = System.currentTimeMillis()
        assertTrue(database.recordEvent(event("summary", now, "Summary").copy(isGroupSummary = true), null, 2000))
        assertTrue(database.recordEvent(event("message", now + 10, "Message"), null, 2000))
        val snapshot = activityVersion(JSONArray(database.getEventsJson(0)).getJSONObject(0))
        database.writableDatabase.execSQL(
            "CREATE TRIGGER fail_summary_marker BEFORE UPDATE OF suppressed_summary_revision ON notification_events BEGIN SELECT RAISE(ABORT, 'test failure'); END"
        )
        try {
            database.deleteActivityEventVersions(listOf(snapshot))
            fail("Deletion and marker must roll back together")
        } catch (_: android.database.sqlite.SQLiteException) {
            val rows = JSONArray(database.getEventsJson(0))
            assertEquals(1, rows.length())
            assertEquals("Message", rows.getJSONObject(0).getString("title"))
        }
    }

    @Test
    fun snapshotDeletionPreservesChangedNewHiddenAndOtherProfileRows() {
        val now = System.currentTimeMillis()
        val original = database.upsertWindow("com.example.chat", "Chat", "Work", now - 1000, now + 60000)
        val clone = database.upsertWindow("com.example.chat", "Chat (Dual)", "Work", now - 1000, now + 60000, 999)
        assertTrue(database.recordEvent(event("summary", now).copy(isGroupSummary = true), original, 2000))
        assertTrue(database.recordEvent(event("selected", now + 10, "Selected"), original, 2000))
        assertTrue(database.recordEvent(event("changed", now + 20, "Changed"), original, 2000))
        assertTrue(database.recordEvent(event("clone", now + 30, "Clone").copy(userId = 999), clone, 2000))
        database.holdNotification("selected", "com.example.chat", original, now + 60000)
        fun insightCount(): Int =
            database.readableDatabase.rawQuery("SELECT COALESCE(SUM(allowed + silenced), 0) FROM insight_hours", null).use {
                it.moveToFirst()
                it.getInt(0)
            }
        val digestEvents = JSONArray(database.getDigestJson(now)).let { windows ->
            (0 until windows.length()).map { windows.getJSONObject(it) }
                .first { it.getLong("id") == original }.getJSONArray("events")
        }
        val snapshot = (0 until digestEvents.length()).map { digestEvents.getJSONObject(it) }
        val selected = snapshot.first { it.getString("title") == "Selected" }
        val changed = snapshot.first { it.getString("title") == "Changed" }
        val activity = JSONArray(database.getEventsJson(0))
        val selectedInActivity = (0 until activity.length()).map { activity.getJSONObject(it) }
            .first { it.getString("id") == selected.getString("id") }
        assertEquals(selected.getLong("activityRevision"), selectedInActivity.getLong("activityRevision"))
        assertEquals(selected.getJSONArray("hiddenSummaryVersions").toString(), selectedInActivity.getJSONArray("hiddenSummaryVersions").toString())
        assertTrue(database.recordEvent(event("changed", now + 3000, "Updated"), original, 2000))
        assertTrue(database.recordEvent(event("new", now + 4000, "New"), original, 2000))
        val insightsBeforeDelete = insightCount()

        fun version(row: org.json.JSONObject) = NotiflowDatabase.ActivityEventVersion(
            row.getLong("id"), row.getLong("activityRevision")
        )
        val result = database.deleteActivityEventVersions(listOf(version(selected), version(changed)))
        assertEquals(listOf(selected.getLong("id")), result.deletedIds)
        assertEquals(listOf(changed.getLong("id")), result.staleIds)
        assertTrue(result.removedKeys.isEmpty()) // The selected notification is still held.
        assertNotNull(database.getHeld("selected"))
        assertEquals(insightsBeforeDelete, insightCount())
        val remaining = JSONArray(database.getDigestJson(now)).let { windows ->
            (0 until windows.length()).flatMap { index ->
                val events = windows.getJSONObject(index).getJSONArray("events")
                (0 until events.length()).map { events.getJSONObject(it).getString("title") }
            }.toSet()
        }
        assertEquals(setOf("Updated", "New", "Clone"), remaining)
        val db = database.readableDatabase
        db.rawQuery("SELECT COUNT(*) FROM notification_events WHERE is_group_summary = 1", null).use {
            assertTrue(it.moveToFirst())
            assertEquals(1, it.getInt(0))
        }
        assertEquals(2, database.getOpenWindows(now).size)
    }

    @Test
    fun snapshotDeletionRetainsCacheKeysStillUsedByOtherRows() {
        val now = System.currentTimeMillis()
        assertTrue(database.recordEvent(event("shared", now, "First"), null, 2000))
        assertTrue(database.recordEvent(event("shared", now + 3000, "Second"), null, 2000))
        val rows = JSONArray(database.getEventsJson(0))
        val first = rows.getJSONObject(0)
        val result = database.deleteActivityEventVersions(listOf(
            NotiflowDatabase.ActivityEventVersion(first.getLong("id"), first.getLong("activityRevision"))
        ))
        assertTrue(result.removedKeys.isEmpty())
        assertEquals(1, JSONArray(database.getEventsJson(0)).length())
    }

    @Test
    fun snapshotDeletionDetectsReviewChangesAndRollsBackOnFailure() {
        val now = System.currentTimeMillis()
        val window = database.upsertWindow("com.example.chat", "Chat", "Work", now - 1000, now + 60000)
        database.recordEvent(event("one", now, "One"), window, 2000)
        database.recordEvent(event("two", now + 10, "Two"), window, 2000)
        fun rows(): List<org.json.JSONObject> {
            val array = JSONArray(database.getDigestJson(now)).getJSONObject(0).getJSONArray("events")
            return (0 until array.length()).map { array.getJSONObject(it) }
        }
        fun version(row: org.json.JSONObject) = NotiflowDatabase.ActivityEventVersion(
            row.getLong("id"), row.getLong("activityRevision")
        )
        val before = rows()
        database.markDigestEventsReviewed(window, listOf(NotiflowDatabase.DigestEventVersion(
            before[0].getLong("id"), before[0].getLong("digestRevision")
        )))
        assertEquals(listOf(before[0].getLong("id")), database.deleteActivityEventVersions(listOf(version(before[0]))).staleIds)

        val fresh = rows().map(::version)
        database.writableDatabase.execSQL(
            "CREATE TRIGGER fail_activity_delete BEFORE DELETE ON notification_events WHEN OLD.id = ${fresh[1].id} BEGIN SELECT RAISE(ABORT, 'test failure'); END"
        )
        try {
            database.deleteActivityEventVersions(fresh)
            fail("Deletion should roll back")
        } catch (_: android.database.sqlite.SQLiteException) {
            assertEquals(2, rows().size)
        }
    }

    @Test
    fun cloneWindowsEventsAndHeldNotificationsKeepTheirProfileIdentity() {
        val now = System.currentTimeMillis()
        val original = database.upsertWindow("com.example.chat", "Chat", "Original", now - 1000, now + 60000)
        val clone = database.upsertWindow("com.example.chat", "Chat (Dual)", "Clone", now - 1000, now + 60000, 999)
        assertNotEquals(original, clone)
        assertTrue(database.recordEvent(event("original", now), original, 2000))
        assertTrue(database.recordEvent(event("clone", now).copy(userId = 999), clone, 2000))
        database.holdNotification("clone", "com.example.chat", clone, now + 60000, 999)

        assertEquals(999, database.getHeld("clone")!!.userId)
        assertEquals(setOf(0, 999), database.getOpenWindows(now).map { it.userId }.toSet())
        val events = JSONArray(database.getEventsJson(0))
        assertEquals(setOf(0, 999), (0 until events.length()).map { events.getJSONObject(it).getInt("userId") }.toSet())
        val digest = JSONArray(database.getDigestJson(now))
        assertEquals(setOf(0, 999), (0 until digest.length()).map { digest.getJSONObject(it).getInt("userId") }.toSet())
        val activity = org.json.JSONObject(database.getBackupSnapshot(setOf("silenced", "digest"), false, now + 120000))
            .getJSONObject("activity")
        for (field in listOf("events", "windows")) {
            val entries = activity.getJSONArray(field)
            assertEquals(setOf(0, 999), (0 until entries.length()).map { entries.getJSONObject(it).getInt("userId") }.toSet())
        }

        database.close()
        database = NotiflowDatabase(context, name)
        assertEquals(999, database.getHeld("clone")!!.userId)
        assertEquals(2, JSONArray(database.getDigestJson(now)).length())
        database.resetAllData()
        database.close()
        database = NotiflowDatabase(context, name)
        assertTrue(database.getAllHeld().isEmpty())
        assertEquals(0, JSONArray(database.getEventsJson(0)).length())
        assertEquals(0, JSONArray(database.getDigestJson(now)).length())
    }

    @Test
    fun sensitiveNewEventsAreHiddenWithoutChangingExistingOrImportedContent() {
        database.recordEvent(event("old", 1000, "Before"), null, 2000)
        val old = database.writableDatabase
        old.execSQL("UPDATE notification_events SET message = 'OTP 123456' WHERE notification_key = 'old'")
        database.recordEvent(event("one", 4000).copy(message = "OTP 123456"), null, 2000)
        database.recordEvent(event("two", 4100).copy(message = "OTP 987654"), null, 2000)
        val events = JSONArray(database.getEventsJson(0))
        assertEquals(3, events.length())
        val rows = (0 until events.length()).map { events.getJSONObject(it) }
        assertTrue(rows.any { it.getString("message") == "OTP 123456" })
        val hidden = rows.filter { it.getString("title") == SensitiveContent.HIDDEN }
        assertEquals(2, hidden.size)
        hidden.forEach {
            assertEquals(SensitiveContent.HIDDEN, it.getString("message"))
            assertEquals(SensitiveContent.HIDDEN, it.getString("subText"))
        }
    }

    @Test
    fun sensitiveEventsKeepMaskedSenderAndResetRemovesIt() {
        val now = System.currentTimeMillis()
        val first = event("safe-sender", now, "Alice").copy(
            senderName = "alice@example.com", message = "Your OTP 3454"
        )
        val second = event("sensitive-sender", now + 3000, "Your OTP 3454").copy(
            senderName = "Your OTP 3454", message = "Your OTP 3454"
        )
        val third = event("subtext-sender", now + 6000, "").copy(
            senderName = "private details", subText = "private details", message = "Your OTP 3454"
        )
        assertTrue(database.recordEvent(first, null, 2000))
        assertTrue(database.recordEvent(second, null, 2000))
        assertTrue(database.recordEvent(third, null, 2000))
        val events = JSONArray(database.getEventsJson(0))
        assertEquals(3, events.length())
        val rows = (0 until events.length()).map { events.getJSONObject(it) }
        val safe = rows.single { it.getString("notificationKey") == "safe-sender" }
        val masked = rows.single { it.getString("notificationKey") == "sensitive-sender" }
        assertEquals("alice@example.com", safe.getString("senderName"))
        assertEquals("Your OTP ****", masked.getString("senderName"))
        assertEquals("Your OTP ****", masked.getString("title"))
        assertEquals("", rows.single { it.getString("notificationKey") == "subtext-sender" }.getString("senderName"))
        assertEquals(SensitiveContent.HIDDEN, safe.getString("message"))
        assertEquals(SensitiveContent.HIDDEN, masked.getString("message"))
        database.resetAllData()
        assertEquals(0, JSONArray(database.getEventsJson(0)).length())
    }

    @Test
    fun insightsOnlyEventsLeaveActivityEmptyAndResetClearsCounts() {
        val now = System.currentTimeMillis()
        val input = event("status", now)
        database.recordInsightOnly(input)
        database.recordInsightOnly(input)
        database.holdNotification("status", "com.example.chat", null, now + 60000)
        assertNotNull(database.getHeld("status"))
        assertEquals(0, JSONArray(database.getEventsJson(0)).length())
        assertEquals(0, JSONArray(database.getDigestJson(now)).length())
        assertEquals(1, org.json.JSONObject(database.getInsightsJson()).getJSONArray("buckets").getJSONObject(0).getInt("silenced"))
        database.resetAllData()
        assertNull(database.getHeld("status"))
        assertEquals(0, org.json.JSONObject(database.getInsightsJson()).getJSONArray("buckets").length())
        database.setInsightsEnabled(false)
        database.recordInsightOnly(input)
        assertEquals(0, org.json.JSONObject(database.getInsightsJson()).getJSONArray("buckets").length())
    }

    @Test
    fun sensitiveRapidRepeatsRequireSameKeyAndCompleteContentAndDoNotSurviveRestart() {
        val first = event("same", 10000).copy(message = "Verification code is 123 456")
        assertTrue(database.recordEvent(first, null, 2000))
        assertFalse(database.recordEvent(first.copy(postTimeMs = 10100), null, 2000))
        assertTrue(database.recordEvent(first.copy(postTimeMs = 10200, message = "Verification code is 654 321"), null, 2000))
        assertTrue(database.recordEvent(first.copy(postTimeMs = 10300, notificationKey = "other"), null, 2000))
        assertTrue(database.recordEvent(first.copy(postTimeMs = 10400, notificationKey = ""), null, 2000))
        assertTrue(database.recordEvent(first.copy(postTimeMs = 10500, notificationKey = ""), null, 2000))
        assertTrue(database.recordEvent(first.copy(postTimeMs = 10600, subText = "different"), null, 2000))
        database.close()
        database = NotiflowDatabase(context, name)
        assertTrue(database.recordEvent(first.copy(postTimeMs = 10700, subText = "different"), null, 2000))
        assertEquals(7, JSONArray(database.getEventsJson(0)).length())
    }

    @Test
    fun sensitiveRapidRepeatIsDetectedDespiteInterveningDifferentContent() {
        val first = event("same", 10000).copy(message = "Verification code is 123 456")
        val second = first.copy(postTimeMs = 10100, message = "Verification code is 654 321")
        assertTrue(database.recordEvent(first, null, 2000))
        assertTrue(database.recordEvent(second, null, 2000))
        assertFalse(database.recordEvent(first.copy(postTimeMs = 10200), null, 2000))
        assertTrue(database.recordEvent(first.copy(postTimeMs = 10300, notificationKey = "other"), null, 2000))
        assertTrue(database.recordEvent(first.copy(postTimeMs = 13000), null, 2000))
        assertEquals(4, JSONArray(database.getEventsJson(0)).length())
    }

    @Test
    fun sensitiveFingerprintIsNotCommittedWhenEventTransactionFails() {
        val db = database.writableDatabase
        db.execSQL("CREATE TRIGGER fail_insight BEFORE INSERT ON insight_hours BEGIN SELECT RAISE(ABORT, 'test failure'); END")
        val input = event("same", System.currentTimeMillis()).copy(message = "OTP 123456")
        try {
            database.recordEvent(input, null, 2000)
            fail("Transaction should fail")
        } catch (_: android.database.sqlite.SQLiteException) {
            assertEquals(0, JSONArray(database.getEventsJson(0)).length())
        }
        db.execSQL("DROP TRIGGER fail_insight")
        assertTrue(database.recordEvent(input, null, 2000))
        assertFalse(database.recordEvent(input.copy(postTimeMs = input.postTimeMs + 100), null, 2000))
    }

    @Test
    fun resetClearsSensitiveRepeatStateAndNewActivityCanBeRecorded() {
        val input = event("same", System.currentTimeMillis()).copy(message = "OTP 123456")
        assertTrue(database.recordEvent(input, null, 2000))
        database.resetAllData()
        assertTrue(database.recordEvent(input.copy(postTimeMs = input.postTimeMs + 100), null, 2000))
        assertFalse(database.recordEvent(input.copy(postTimeMs = input.postTimeMs + 200), null, 2000))
        assertEquals(1, JSONArray(database.getEventsJson(0)).length())
    }

    @Test
    fun backupPreservesHiddenNewContentAndUnchangedLegacyContent() {
        val now = System.currentTimeMillis()
        database.recordEvent(event("new", now).copy(message = "OTP 123456"), null, 2000)
        val snapshot = org.json.JSONObject(database.getBackupSnapshot(setOf("silenced"), false, now))
        val exported = snapshot.getJSONObject("activity").getJSONArray("events")
        assertEquals(SensitiveContent.HIDDEN, exported.getJSONObject(0).getString("message"))
        exported.getJSONObject(0).put("message", "OTP 987654")
        exported.getJSONObject(0).put("title", "Legacy")
        exported.getJSONObject(0).put("id", "legacy-event")
        val result = database.restoreBackupSnapshot(
            snapshot.toString(), setOf("com.example.chat"), setOf("silenced"), false,
            emptySet(), false, now
        )
        assertEquals(1, result.getInt("events"))
        val events = JSONArray(database.getEventsJson(0))
        assertTrue((0 until events.length()).any { events.getJSONObject(it).getString("message") == "OTP 987654" })
    }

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
        database.close()
        database = NotiflowDatabase(context, name)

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
    fun versionTenPrivacySchemaUpgradesWithoutChangingPrivacyOrEvents() {
        verifyVersionTenUpgrade(hasPrivacy = true)
    }

    @Test
    fun versionTenSenderSchemaUpgradesWithoutLosingImportance() {
        verifyVersionTenUpgrade(hasPrivacy = false)
    }

    private fun verifyVersionTenUpgrade(hasPrivacy: Boolean) {
        database.close()
        context.deleteDatabase(name)
        context.deleteDatabase("$name.encrypted")
        context.openOrCreateDatabase(name, Context.MODE_PRIVATE, null).use { db ->
            val senderColumns = if (hasPrivacy) "" else
                ", is_important INTEGER NOT NULL DEFAULT 0, importance_reason TEXT NOT NULL DEFAULT '', sender_name TEXT NOT NULL DEFAULT ''"
            db.execSQL("CREATE TABLE notification_events (id INTEGER PRIMARY KEY, title TEXT NOT NULL$senderColumns)")
            if (hasPrivacy) {
                db.execSQL("CREATE TABLE privacy_settings (id INTEGER PRIMARY KEY, sensitive_content_protection_enabled INTEGER NOT NULL)")
                db.execSQL("INSERT INTO privacy_settings VALUES(1, 0)")
                db.execSQL("INSERT INTO notification_events(id, title) VALUES(1, 'Existing')")
            } else {
                db.execSQL("INSERT INTO notification_events(id, title, is_important, importance_reason, sender_name) VALUES(1, 'Existing', 1, 'VIP', 'Alice')")
            }
            db.version = 10
        }
        database = NotiflowDatabase(context, name)
        val db = database.readableDatabase
        assertEquals(11, db.version)
        db.rawQuery("SELECT sensitive_content_protection_enabled FROM privacy_settings WHERE id = 1", null).use {
            assertTrue(it.moveToFirst())
            assertEquals(if (hasPrivacy) 0 else 1, it.getInt(0))
        }
        db.rawQuery("SELECT title, is_important, importance_reason, sender_name FROM notification_events WHERE id = 1", null).use {
            assertTrue(it.moveToFirst())
            assertEquals("Existing", it.getString(0))
            assertEquals(if (hasPrivacy) 0 else 1, it.getInt(1))
            assertEquals(if (hasPrivacy) "" else "VIP", it.getString(2))
            assertEquals(if (hasPrivacy) "" else "Alice", it.getString(3))
        }
    }

    @Test
    fun versionTwoUpgradeKeepsExistingRowsWithoutHistoryClassification() {
        database.close()
        context.deleteDatabase("$name.encrypted")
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
            db.execSQL("UPDATE rule_windows SET reviewed = 1")
            db.execSQL("UPDATE notification_events SET window_id = 1")
            db.version = 2
        }
        database = NotiflowDatabase(context, name)
        val events = JSONArray(database.getEventsJson(0))
        assertEquals(1, events.length())
        assertEquals("Before upgrade", events.getJSONObject(0).getString("title"))
        assertEquals(0, events.getJSONObject(0).getInt("userId"))
        assertFalse(events.getJSONObject(0).getBoolean("isHistoryOnly"))
        assertEquals(1L, events.getJSONObject(0).getLong("activityRevision"))
        database.readableDatabase.rawQuery("SELECT suppressed_summary_revision FROM notification_events", null).use {
            assertTrue(it.moveToFirst())
            assertTrue(it.isNull(0))
        }
        assertTrue(JSONArray(database.getDigestJson(100000)).getJSONObject(0).getBoolean("reviewed"))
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
    fun versionFiveUpgradePreservesReviewedAndUnreadDigestEvents() {
        database.close()
        context.deleteDatabase("$name.encrypted")
        context.openOrCreateDatabase(name, Context.MODE_PRIVATE, null).use { db ->
            db.execSQL("""
                CREATE TABLE notification_events (
                    id INTEGER PRIMARY KEY AUTOINCREMENT, package_name TEXT NOT NULL,
                    app_name TEXT, title TEXT, message TEXT, sub_text TEXT, category TEXT,
                    post_time_ms INTEGER NOT NULL, notification_key TEXT, conversation_key TEXT,
                    action TEXT NOT NULL, reason TEXT, rule_name TEXT, time_window TEXT,
                    window_id INTEGER, is_group_summary INTEGER NOT NULL DEFAULT 0, delivery TEXT,
                    history_only INTEGER NOT NULL DEFAULT 0, backup_id TEXT NOT NULL UNIQUE
                )
            """.trimIndent())
            db.execSQL("""
                CREATE TABLE rule_windows (
                    id INTEGER PRIMARY KEY AUTOINCREMENT, package_name TEXT NOT NULL, app_name TEXT,
                    rule_name TEXT, start_ms INTEGER NOT NULL, end_ms INTEGER NOT NULL,
                    reviewed INTEGER NOT NULL DEFAULT 0, digest_posted INTEGER NOT NULL DEFAULT 0,
                    backup_id TEXT NOT NULL UNIQUE
                )
            """.trimIndent())
            db.execSQL("INSERT INTO rule_windows(id,package_name,start_ms,end_ms,reviewed,backup_id) VALUES(1,'com.example.chat',1000,9000,1,'window-read'),(2,'com.example.chat',10000,20000,0,'window-unread')")
            db.execSQL("INSERT INTO notification_events(package_name,title,message,post_time_ms,notification_key,action,window_id,backup_id) VALUES('com.example.chat','Seen','Hello',2000,'seen','silenced',1,'event-read'),('com.example.chat','Unseen','Hello',11000,'unseen','silenced',2,'event-unread')")
            db.execSQL("CREATE TABLE insight_settings (id INTEGER PRIMARY KEY, enabled INTEGER NOT NULL)")
            db.execSQL("INSERT INTO insight_settings VALUES(1, 0)")
            db.version = 5
        }
        database = NotiflowDatabase(context, name)
        fun windows() = JSONArray(database.getDigestJson(100000))
        fun window(id: Long): org.json.JSONObject =
            (0 until windows().length()).map { windows().getJSONObject(it) }.single { it.getLong("id") == id }
        assertTrue(window(1).getBoolean("reviewed"))
        assertEquals(0, window(1).getInt("unreadCount"))
        assertFalse(window(2).getBoolean("reviewed"))
        assertEquals(1, window(2).getInt("unreadCount"))
        val first = window(1).getJSONArray("events").getJSONObject(0)
        assertEquals("Seen", first.getString("title"))
        assertEquals(1L, first.getLong("digestRevision"))
        database.recordEvent(event("seen", 3000, "Changed"), 1, 2000)
        assertEquals(1, window(1).getInt("unreadCount"))
        database.close()
        database = NotiflowDatabase(context, name)
        assertEquals(1, window(1).getInt("unreadCount"))
        assertEquals(1, window(2).getInt("unreadCount"))
    }

    @Test
    fun identicalWindowRepostsStayReadWhileChangesAndNewKeysBecomeUnread() {
        val window = database.upsertWindow("com.example.chat", "Chat", "Work", 1000, 100000)
        val first = event("one", 2000).copy(conversationKey = "conversation")
        database.recordEvent(first, window, 2000)
        fun digest() = JSONArray(database.getDigestJson(3000)).getJSONObject(0)
        fun review() {
            val item = digest().getJSONArray("events").getJSONObject(0)
            database.markDigestEventsReviewed(window, listOf(NotiflowDatabase.DigestEventVersion(item.getLong("id"), item.getLong("digestRevision"))))
        }
        review()
        assertFalse(database.recordEvent(first.copy(postTimeMs = 3000), window, 2000))
        assertEquals(0, digest().getInt("unreadCount"))
        assertTrue(database.recordEvent(first.copy(postTimeMs = 4001), window, 2000))
        assertEquals(1, digest().getInt("unreadCount"))
        review()
        assertTrue(database.recordEvent(first.copy(postTimeMs = 5000, subText = "Changed"), window, 2000))
        assertEquals(1, digest().getInt("unreadCount"))
        review()
        assertTrue(database.recordEvent(first.copy(postTimeMs = 6000, notificationKey = "two", subText = "Changed"), window, 2000))
        assertEquals(1, digest().getInt("unreadCount"))
    }

    @Test
    fun sensitiveWindowRepostsUseOnlyEphemeralFingerprintAndFailSafeAfterRestart() {
        val window = database.upsertWindow("com.example.chat", "Chat", "Work", 1000, 100000)
        val input = event("secret", 2000).copy(message = "OTP 123456")
        database.recordEvent(input, window, 2000)
        fun digest() = JSONArray(database.getDigestJson(3000)).getJSONObject(0)
        fun review() {
            val item = digest().getJSONArray("events").getJSONObject(0)
            database.markDigestEventsReviewed(window, listOf(NotiflowDatabase.DigestEventVersion(item.getLong("id"), item.getLong("digestRevision"))))
        }
        review()
        assertFalse(database.recordEvent(input.copy(postTimeMs = 3000), window, 2000))
        assertEquals(0, digest().getInt("unreadCount"))
        assertTrue(database.recordEvent(input.copy(postTimeMs = 4001), window, 2000))
        assertEquals(1, digest().getInt("unreadCount"))
        review()
        assertTrue(database.recordEvent(input.copy(postTimeMs = 5000, message = "OTP 654321"), window, 2000))
        assertEquals(1, digest().getInt("unreadCount"))
        review()
        database.close()
        database = NotiflowDatabase(context, name)
        assertTrue(database.recordEvent(input.copy(postTimeMs = 6000, message = "OTP 654321"), window, 2000))
        assertEquals(1, digest().getInt("unreadCount"))
        assertFalse(database.getEventsJson(0).contains("654321"))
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
    fun reviewUsesEventVersionsAndPersistsUnreadArrivalsAndUpdates() {
        val window = database.upsertWindow("com.example.chat", "Chat", "Work", 1000, 100000)
        database.recordEvent(event("one", 2000), window, 2000)
        database.recordEvent(event("two", 3000), window, 2000)
        fun digest() = JSONArray(database.getDigestJson(4000)).getJSONObject(0)
        fun snapshot(): List<NotiflowDatabase.DigestEventVersion> {
            val events = digest().getJSONArray("events")
            return (0 until events.length()).map {
                val item = events.getJSONObject(it)
                NotiflowDatabase.DigestEventVersion(item.getLong("id"), item.getLong("digestRevision"))
            }
        }
        val seen = snapshot()
        database.recordEvent(event("one", 4000, "Updated"), window, 2000)
        database.recordEvent(event("three", 5000), window, 2000)
        database.markDigestEventsReviewed(window, seen)
        assertEquals(2, digest().getInt("unreadCount"))
        database.close()
        database = NotiflowDatabase(context, name)
        assertEquals(2, digest().getInt("unreadCount"))
        database.markDigestEventsReviewed(window, snapshot())
        assertTrue(digest().getBoolean("reviewed"))
        assertTrue(database.getUnreviewedEndedWindowsInRange(0, 200000, 200000).isEmpty())
        database.recordEvent(event("four", 6000), window, 2000)
        assertEquals(1, digest().getInt("unreadCount"))
        assertEquals(1, database.getUnreviewedEndedWindowsInRange(0, 200000, 200000).single().count)
        database.resetAllData()
        assertEquals(0, JSONArray(database.getDigestJson(200000)).length())
    }

    @Test
    fun failedReviewTransactionDoesNotMarkEventsRead() {
        val window = database.upsertWindow("com.example.chat", "Chat", "Work", 1000, 100000)
        database.recordEvent(event("one", 2000), window, 2000)
        val item = JSONArray(database.getDigestJson(3000)).getJSONObject(0).getJSONArray("events").getJSONObject(0)
        database.writableDatabase.execSQL("CREATE TRIGGER fail_review BEFORE UPDATE OF digest_read ON notification_events BEGIN SELECT RAISE(ABORT, 'test failure'); END")
        try {
            database.markDigestEventsReviewed(window, listOf(NotiflowDatabase.DigestEventVersion(item.getLong("id"), item.getLong("digestRevision"))))
            fail("Review should fail")
        } catch (_: android.database.sqlite.SQLiteException) {
            assertEquals(1, JSONArray(database.getDigestJson(3000)).getJSONObject(0).getInt("unreadCount"))
        }
    }

    @Test
    fun digestBackupRestoresPartialReadState() {
        val now = System.currentTimeMillis()
        val window = database.upsertWindow("com.example.chat", "Chat", "Work", now - 240000, now - 120000)
        database.recordEvent(event("one", now - 180000), window, 2000)
        val first = JSONArray(database.getDigestJson(now)).getJSONObject(0).getJSONArray("events").getJSONObject(0)
        database.markDigestEventsReviewed(window, listOf(NotiflowDatabase.DigestEventVersion(first.getLong("id"), first.getLong("digestRevision"))))
        database.recordEvent(event("two", now - 170000), window, 2000)
        val snapshot = database.getBackupSnapshot(setOf("digest"), false, now)
        database.resetAllData()
        database.restoreBackupSnapshot(snapshot, setOf("com.example.chat"), setOf("digest"), false, emptySet(), false, now)
        val restored = JSONArray(database.getDigestJson(now)).getJSONObject(0)
        assertEquals(2, restored.getInt("count"))
        assertEquals(1, restored.getInt("unreadCount"))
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
    fun scopedClearDigestDetachesActiveAndEndedEventsWithoutChangingHoldsOrHistory() {
        val now = System.currentTimeMillis()
        val chatCompleted = database.upsertWindow("com.example.chat", "Chat", "Work", now - 240_000, now - 60_000)
        val otherCompleted = database.upsertWindow("com.other", "Other", "Focus", now - 240_000, now - 60_000)
        val chatActive = database.upsertWindow("com.example.chat", "Chat", "Night", now - 30_000, now)

        database.recordEvent(event("c1", now - 120_000, "ChatCompletedDigest"), chatCompleted, 2000)
        database.recordEvent(event("o1", now - 110_000, "OtherCompletedDigest").copy(packageName = "com.other"), otherCompleted, 2000)
        database.recordEvent(event("c2", now - 10_000, "ChatActiveDigest"), chatActive, 2000)
        database.holdNotification("c2", "com.example.chat", chatActive, now + 60_000)
        val insightsBefore = insightTotals()
        assertEquals(0 to 3, insightsBefore)

        assertEquals(3, JSONArray(database.getDigestJson(now)).length())

        database.deleteActivityForApps(listOf("com.example.chat"), "digest", now)
        val digestAfterAppClear = JSONArray(database.getDigestJson(now))
        assertEquals(1, digestAfterAppClear.length())
        assertTrue((0 until digestAfterAppClear.length()).any { digestAfterAppClear.getJSONObject(it).getString("packageName") == "com.other" })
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
        assertEquals(1, windowReviewed(chatActive))
        assertEquals(chatActive, database.getHeld("c2")?.windowId)
        assertEquals(now + 60_000, database.getHeld("c2")?.releaseAtMs)

        database.finishHeld("c2", NotiflowDatabase.DELIVERY_RELEASED)
        val released = JSONArray(database.getEventsJson(0))
        val releasedEvent = (0 until released.length()).map { released.getJSONObject(it) }
            .first { it.getString("title") == "ChatActiveDigest" }
        assertEquals(NotiflowDatabase.DELIVERY_RELEASED, releasedEvent.getString("delivery"))
        database.recordEvent(event("new", now + 1000, "NewActiveDigest"), chatActive, 2000)
        database.holdNotification("new", "com.example.chat", chatActive, now + 90_000)
        assertEquals(1, JSONArray(database.getDigestJson(now)).getJSONObject(0).getInt("unreadCount"))
        assertEquals(0 to 4, insightTotals())

        database.deleteAllActivityDetails("digest", now)
        assertEquals(0, JSONArray(database.getDigestJson(now)).length())
        assertEquals(
            setOf("ChatCompletedDigest", "OtherCompletedDigest", "ChatActiveDigest", "NewActiveDigest"),
            eventTitles()
        )
        assertEquals(1, windowReviewed(otherCompleted))
        assertEquals(1, windowReviewed(chatActive))
        assertEquals(0 to 4, insightTotals())
        assertEquals(chatActive, database.getHeld("new")?.windowId)
        database.finishHeld("new", NotiflowDatabase.DELIVERY_RELEASED)
        val afterRelease = JSONArray(database.getEventsJson(0))
        val newEvent = (0 until afterRelease.length()).map { afterRelease.getJSONObject(it) }
            .first { it.getString("title") == "NewActiveDigest" }
        assertEquals(NotiflowDatabase.DELIVERY_RELEASED, newEvent.getString("delivery"))
        database.recordEvent(event("later", now + 2000, "LaterActiveDigest"), chatActive, 2000)
        assertEquals(1, JSONArray(database.getDigestJson(now)).getJSONObject(0).getInt("unreadCount"))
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
    fun digestReleaseBoundariesUseNumericTimestampComparisons() {
        val window = database.upsertWindow("com.example.chat", "Chat", "Work", 1000, 9000)
        database.recordEvent(event("boundary", 2000), window, 2000)
        val release = 69000L
        assertEquals(listOf(window), database.getOpenWindows(release - 1).map { it.id })
        assertTrue(database.getOpenWindows(release).isEmpty())
        assertEquals(release, database.nextPendingDueAfter(release - 1))
        assertNull(database.nextPendingDueAfter(release))
        assertTrue(database.getDueDigestWindows(release - 1).isEmpty())
        assertEquals(listOf(window), database.getDueDigestWindows(release).map { it.id })
        assertTrue(database.getUnreviewedEndedWindowsInRange(0, release, release - 1).isEmpty())
        assertTrue(database.getUnreviewedEndedWindowsInRange(0, release - 1, release).isEmpty())
        assertEquals(listOf(window), database.getUnreviewedEndedWindowsInRange(0, release, release).map { it.id })
        assertTrue(database.getUnreviewedEndedWindowsInRange(release, release + 1, release + 1).isEmpty())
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

    @Test
    fun deleteHistoryForAppRespectsProfileIdentity() {
        val now = 2_000L
        database.recordEvent(
            event("hist-p0", now, "Primary History").copy(userId = 0, isHistoryOnly = true),
            null,
            now
        )
        database.recordEvent(
            event("sched-p0", now + 100, "Primary Scheduled").copy(userId = 0, isHistoryOnly = false),
            null,
            now + 100
        )
        database.recordEvent(
            event("hist-p10", now + 200, "Dual History").copy(userId = 10, isHistoryOnly = true),
            null,
            now + 200
        )
        database.recordEvent(
            event("sched-p10", now + 300, "Dual Scheduled").copy(userId = 10, isHistoryOnly = false),
            null,
            now + 300
        )

        database.deleteHistoryForApp("com.example.chat", userId = 10)
        val after = JSONArray(database.getEventsJson(0))
        val titles = (0 until after.length()).map { after.getJSONObject(it).getString("title") }.toSet()
        assertEquals(setOf("Primary History", "Primary Scheduled", "Dual Scheduled"), titles)
    }

    @Test
    fun activityBackupRangesPreserveAndRespectProfileIdentity() {
        val now = System.currentTimeMillis()
        database.recordEvent(
            event("p0", now - 1_000, "Primary Allowed").copy(userId = 0, isBlocked = false),
            null,
            now - 1_000
        )
        database.recordEvent(
            event("p10", now - 500, "Dual Allowed").copy(userId = 10, isBlocked = false),
            null,
            now - 500
        )

        val snapshot = org.json.JSONObject(database.getBackupSnapshot(setOf("allowed"), false, now))
        val ranges = snapshot.getJSONObject("activity").getJSONArray("ranges")
        assertEquals(2, ranges.length())
        val rangeUsers = (0 until ranges.length()).map { ranges.getJSONObject(it).getInt("userId") }.toSet()
        assertEquals(setOf(0, 10), rangeUsers)

        // Replacing only primary profile (user 0) must keep overlapping clone (user 10) events intact.
        database.recordEvent(
            event("p0-extra", now - 1_000, "Primary Extra").copy(userId = 0, isBlocked = false),
            null,
            now - 1_000
        )
        database.restoreBackupSnapshot(
            snapshot.toString(),
            setOf("com.example.chat"),
            setOf("allowed"),
            true,
            emptySet(),
            false,
            now
        )
        val afterReplace = JSONArray(database.getEventsJson(0))
        val titlesAfterReplace = (0 until afterReplace.length())
            .map { afterReplace.getJSONObject(it).getString("title") }
            .toSet()
        assertTrue(titlesAfterReplace.contains("Dual Allowed"))
        assertTrue(titlesAfterReplace.contains("Primary Allowed"))
        assertFalse(titlesAfterReplace.contains("Primary Extra"))

        // Legacy ranges lacking userId must fail fast on Replace but remain valid for Merge.
        val legacySnapshot = org.json.JSONObject(snapshot.toString())
        val legacyRanges = legacySnapshot.getJSONObject("activity").getJSONArray("ranges")
        for (i in 0 until legacyRanges.length()) {
            legacyRanges.getJSONObject(i).remove("userId")
        }
        var threw = false
        try {
            database.restoreBackupSnapshot(
                legacySnapshot.toString(),
                setOf("com.example.chat"),
                setOf("allowed"),
                true,
                emptySet(),
                false,
                now
            )
        } catch (_: IllegalArgumentException) {
            threw = true
        }
        assertTrue(threw)

        // Merge still succeeds on legacy ranges without deleting existing records.
        database.restoreBackupSnapshot(
            legacySnapshot.toString(),
            setOf("com.example.chat"),
            setOf("allowed"),
            false,
            emptySet(),
            false,
            now
        )
    }

    @Test
    fun suppressedGroupSummaryExcludedFromPortableBackupUntilNewRevision() {
        val now = System.currentTimeMillis()
        database.recordEvent(
            event("sum-key", now - 2_000, "2 messages").copy(isGroupSummary = true),
            null,
            now - 2_000
        )
        database.recordEvent(
            event("msg-key", now - 1_500, "Hello").copy(isGroupSummary = false),
            null,
            now - 1_500
        )
        val rows = JSONArray(database.getEventsJson(0))
        val msgRow = (0 until rows.length()).map { rows.getJSONObject(it) }
            .single { it.getString("title") == "Hello" }
        val deletion = database.deleteActivityEventVersions(listOf(activityVersion(msgRow)))
        assertEquals(1, deletion.deletedIds.size)

        // Suppressed summary must be excluded from exported events and ranges.
        val snapshot = org.json.JSONObject(database.getBackupSnapshot(setOf("silenced"), false, now))
        val activity = snapshot.getJSONObject("activity")
        assertEquals(0, activity.getJSONArray("events").length())
        assertEquals(0, activity.getJSONArray("ranges").length())

        // Restoring into an empty DB must not resurrect the hidden summary.
        database.resetAllData()
        database.restoreBackupSnapshot(
            snapshot.toString(),
            setOf("com.example.chat"),
            setOf("silenced"),
            false,
            emptySet(),
            false,
            now
        )
        assertEquals(0, JSONArray(database.getEventsJson(0)).length())

        // A genuinely newer summary revision is exported normally.
        database.recordEvent(
            event("sum-key-2", now - 500, "3 messages").copy(isGroupSummary = true),
            null,
            now - 500
        )
        val newerSnapshot = org.json.JSONObject(database.getBackupSnapshot(setOf("silenced"), false, now))
        assertEquals(1, newerSnapshot.getJSONObject("activity").getJSONArray("events").length())
    }

    @Test
    fun secondMergeRestoresMissingDigestAssociationWithoutOverwritingLocalReview() {
        val now = System.currentTimeMillis()
        val window = database.upsertWindow("com.example.chat", "Chat", "Work", now - 180_000, now - 120_000)
        database.recordEvent(event("digest-msg", now - 150_000, "Silenced ping"), window, now - 150_000)

        val snapshot = database.getBackupSnapshot(setOf("silenced", "digest"), false, now)
        database.resetAllData()

        // First merge: Silenced only (no Digest window link yet).
        database.restoreBackupSnapshot(
            snapshot,
            setOf("com.example.chat"),
            setOf("silenced"),
            false,
            emptySet(),
            false,
            now
        )
        assertEquals(1, JSONArray(database.getEventsJson(0)).length())
        assertEquals(0, JSONArray(database.getDigestJson(now)).length())

        // Second merge: Digest from the same snapshot reconnects the existing event.
        database.restoreBackupSnapshot(
            snapshot,
            setOf("com.example.chat"),
            setOf("digest"),
            false,
            emptySet(),
            false,
            now
        )
        assertEquals(1, JSONArray(database.getEventsJson(0)).length())
        val digest = JSONArray(database.getDigestJson(now))
        assertEquals(1, digest.length())
        val digestEvents = digest.getJSONObject(0).getJSONArray("events")
        assertEquals(1, digestEvents.length())
        assertFalse(digestEvents.getJSONObject(0).getBoolean("digestRead"))

        // Mark read locally, then merge a third time — local read state must survive.
        val windowId = digest.getJSONObject(0).getLong("id")
        database.markWindowsReviewed(listOf(windowId), now)
        database.restoreBackupSnapshot(
            snapshot,
            setOf("com.example.chat"),
            setOf("digest"),
            false,
            emptySet(),
            false,
            now
        )
        val digestAfterThird = JSONArray(database.getDigestJson(now))
        assertEquals(1, digestAfterThird.length())
        assertTrue(digestAfterThird.getJSONObject(0).getJSONArray("events").getJSONObject(0).getBoolean("digestRead"))
    }

    @Test
    fun dashboardMetricsCountsVisibleSilencedAllowedAndUnreadDigest() {
        val now = System.currentTimeMillis()
        val window = database.upsertWindow("com.example.chat", "Chat", "Work", now - 60_000, now + 60_000)
        database.recordEvent(event("silenced-1", now - 40_000, "S1"), window, 0)
        database.recordEvent(event("silenced-summary", now - 39_000, "Summary").copy(isGroupSummary = true), window, 0)
        database.recordEvent(event("allowed-1", now - 30_000, "A1").copy(isBlocked = false), null, 0)
        database.recordEvent(
            event("history-allowed", now - 20_000, "H1").copy(isBlocked = false, isHistoryOnly = true),
            null,
            0
        )

        val metrics = database.getDashboardMetrics(now - 120_000)
        assertEquals(1, metrics.silencedCount)
        assertEquals(1, metrics.allowedCount)
        assertEquals(1, metrics.unreviewedDigestCount)

        database.markWindowsReviewed(listOf(window), now + 120_000)
        val afterReview = database.getDashboardMetrics(now - 120_000)
        assertEquals(1, afterReview.silencedCount)
        assertEquals(1, afterReview.allowedCount)
        assertEquals(0, afterReview.unreviewedDigestCount)
    }

    @Test
    fun getDigestJsonGroupsMultipleWindowsAndPreservesOrderAcrossProfiles() {
        val now = System.currentTimeMillis()
        val base = now - 600_000
        val windowIds = (0 until 5).map { idx ->
            val userId = if (idx % 2 == 1) 10 else 0
            val wId = database.upsertWindow(
                "com.example.chat",
                if (userId == 10) "Chat (Dual)" else "Chat",
                "Rule $idx",
                base + idx * 60_000,
                base + idx * 60_000 + 30_000,
                userId = userId
            )
            database.recordEvent(
                event("w${idx}-old", base + idx * 60_000 + 1_000, "Old $idx").copy(
                    userId = userId,
                    category = if (idx == 2) "msg" else "status"
                ),
                wId,
                0
            )
            database.recordEvent(
                event("w${idx}-new", base + idx * 60_000 + 2_000, "New $idx").copy(
                    userId = userId,
                    category = "status"
                ),
                wId,
                0
            )
            if (idx == 2) {
                database.recordEvent(
                    event("w2-summary", base + idx * 60_000 + 1_500, "Group summary").copy(
                        userId = userId,
                        isGroupSummary = true
                    ),
                    wId,
                    0
                )
            }
            wId
        }
        database.markWindowsReviewed(listOf(windowIds[0]), now)

        val digest = JSONArray(database.getDigestJson(now))
        assertEquals(5, digest.length())

        // Ordered by end_ms DESC (idx 4 down to idx 0).
        for (pos in 0 until 5) {
            val expectedIdx = 4 - pos
            val item = digest.getJSONObject(pos)
            assertEquals(windowIds[expectedIdx], item.getLong("id"))
            assertEquals(if (expectedIdx % 2 == 1) 10 else 0, item.getInt("userId"))
            assertEquals(if (expectedIdx == 0) 0 else 2, item.getInt("unreadCount"))
            assertEquals(expectedIdx == 0, item.getBoolean("reviewed"))
            assertEquals(expectedIdx == 2, item.getBoolean("isPriority"))
            val events = item.getJSONArray("events")
            assertEquals(2, events.length())
            assertEquals("New $expectedIdx", events.getJSONObject(0).getString("title"))
            assertEquals("Old $expectedIdx", events.getJSONObject(1).getString("title"))
            if (expectedIdx == 2) {
                assertTrue(events.getJSONObject(0).getJSONArray("hiddenSummaryVersions").length() >= 1)
            }
        }
    }

    @Test
    fun retentionCutoffAlignsActivityDigestAndWidgetCounts() {
        val now = System.currentTimeMillis()
        val expiredTime = now - NotiflowDatabase.RETENTION_MS - 60_000L
        val freshTime = now - 60_000L

        val oldWindow = database.upsertWindow("com.example.old", "Old App", "Work", expiredTime - 60_000L, expiredTime)
        val freshWindow = database.upsertWindow("com.example.fresh", "Fresh App", "Work", freshTime - 60_000L, freshTime)

        database.recordEvent(event("expired-1", expiredTime, "Expired").copy(packageName = "com.example.old"), oldWindow, 0)
        database.recordEvent(event("fresh-1", freshTime, "Fresh").copy(packageName = "com.example.fresh"), freshWindow, 0)

        val sinceMs = now - NotiflowDatabase.RETENTION_MS
        assertEquals(1, JSONArray(database.getEventsJson(sinceMs)).length())
        assertEquals(1, JSONArray(database.getDigestJson(now)).length())
        assertEquals(1, database.widgetUnreadCount(sinceMs))
        val metrics = database.getDashboardMetrics(sinceMs)
        assertEquals(1, metrics.silencedCount)
        assertEquals(1, metrics.unreviewedDigestCount)
    }
}
