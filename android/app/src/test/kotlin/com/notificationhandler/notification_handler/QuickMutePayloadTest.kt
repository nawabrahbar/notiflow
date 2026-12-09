package com.notificationhandler.notification_handler

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class QuickMutePayloadTest {
    private val now = 1_700_000_000_000L

    private fun override(key: String, start: Long, end: Long, mode: String = "block") =
        JSONObject().put("id", "test_$key").put("appId", key).put("mode", mode)
            .put("startMs", start).put("endMs", end)

    private fun payload(vararg entries: JSONObject) =
        QuickMutePayload.empty().put("overrides", JSONArray(entries.toList()))

    @Test
    fun firstSyncSeedsLegacyGlobalsButLaterSyncPreservesNativeChanges() {
        val old = payload(override("global_mute", now, now + 60_000))
        val seeded = QuickMutePayload.merge(null, old)
        assertEquals(now + 60_000, QuickMutePayload.activeMute(seeded, now)!!.getLong("endMs"))
        val widget = QuickMutePayload.change(seeded, "start", now, 30 * 60_000L)
        val merged = QuickMutePayload.merge(widget, payload(override("global_mute", now, now + 60_000)))
        assertEquals(now + 30 * 60_000, QuickMutePayload.activeMute(merged, now)!!.getLong("endMs"))
    }

    @Test
    fun canonicalEmptyPayloadPreventsStaleCacheResurrectionAfterReset() {
        val stale = payload(override("global_mute", now, now + 60_000))
        val merged = QuickMutePayload.merge(QuickMutePayload.empty(), stale)
        assertEquals(0, QuickMutePayload.globals(merged).length())
        assertNull(QuickMutePayload.activeMute(merged, now))
    }

    @Test
    fun extendUsesLatestNativeEndAndEndLeavesPerAppRulesUntouched() {
        val perApp = override("chat_app", now, now + 90_000, "allow")
        val root = payload(perApp, override("global", now - 60_000, now + 30 * 60_000))
            .put("schedules", JSONArray().put(JSONObject().put("id", "rule_1")))
        val extended = QuickMutePayload.change(root, "extend", now, 15 * 60_000L)
        val mute = QuickMutePayload.activeMute(extended, now)!!
        assertEquals(now - 60_000, mute.getLong("startMs"))
        assertEquals(now + 45 * 60_000, mute.getLong("endMs"))
        assertEquals("global_mute", mute.getString("appId"))
        QuickMutePayload.change(extended, "end", now)
        assertEquals(perApp.toString(), extended.getJSONArray("overrides").getJSONObject(0).toString())
        assertEquals(1, extended.getJSONArray("overrides").length())
        assertEquals("rule_1", extended.getJSONArray("schedules").getJSONObject(0).getString("id"))
    }

    @Test
    fun legacyStateAndPrecedenceAgreeWithEvaluatorIncludingInactiveHigherPriority() {
        val legacy = payload(override("global", now - 1, now + 60_000))
        assertNotNull(QuickMutePayload.activeMute(legacy, now))
        val highAllow = override("global_allow", now - 1, now + 60_000, "allow")
        val lowerBlock = override("global", now - 1, now + 60_000)
        for (root in listOf(
            payload(lowerBlock, highAllow),
            payload(lowerBlock, override("global_mute", now - 60_000, now))
        )) {
            val evaluator = NativeScheduleEvaluator().apply { parsePayload(root.toString()) }
            assertNull(QuickMutePayload.activeMute(root, now))
            assertFalse(evaluator.evaluateNotification("example.chat", now).shouldBlock)
        }
    }

    @Test
    fun exactExpiryIsInactiveAndExtendAfterExpiryStartsFresh() {
        val root = payload(override("global_mute", now - 60_000, now))
        assertNotNull(QuickMutePayload.activeMute(root, now - 1))
        assertNull(QuickMutePayload.activeMute(root, now))
        val fresh = QuickMutePayload.change(root, "extend", now, 15 * 60_000L)
        assertEquals(now, QuickMutePayload.activeMute(fresh, now)!!.getLong("startMs"))
        assertEquals(now + 15 * 60_000, QuickMutePayload.activeMute(fresh, now)!!.getLong("endMs"))
    }

    @Test
    fun nativeSerializationAndLegacyIsoAreApi24Compatible() {
        val root = QuickMutePayload.change(QuickMutePayload.empty(), "start", now, 15 * 60_000L)
        val mute = QuickMutePayload.activeMute(root, now)!!
        val end = mute.getLong("endMs")
        mute.remove("endMs")
        assertEquals(end, QuickMutePayload.timestamp(mute, "endMs", "endDateTime"))
        val legacy = JSONObject().put("endDateTime", "2023-11-14T22:13:20.123456Z")
        val offset = JSONObject().put("endDateTime", "2023-11-14T23:13:20.123+01:00")
        assertEquals(now + 123, QuickMutePayload.timestamp(legacy, "endMs", "endDateTime"))
        assertEquals(now + 123, QuickMutePayload.timestamp(offset, "endMs", "endDateTime"))
        assertThrows(IllegalArgumentException::class.java) {
            QuickMutePayload.timestamp(JSONObject().put("endDateTime", "not a date"), "endMs", "endDateTime")
        }
    }

    @Test
    fun widgetMutePreservesPausedCallAndPerAppAllowExceptions() {
        val root = payload(override("allowed_app", now, now + 60_000, "allow"))
            .put("managedApps", JSONArray()
                .put(JSONObject().put("id", "paused_app").put("packageName", "example.paused").put("enabled", false))
                .put(JSONObject().put("id", "allowed_app").put("packageName", "example.allowed").put("enabled", true)))
        QuickMutePayload.change(root, "start", now, 15 * 60_000L)
        val evaluator = NativeScheduleEvaluator().apply { parsePayload(root.toString()) }
        assertTrue(evaluator.evaluateNotification("example.chat", now).shouldBlock)
        assertFalse(evaluator.evaluateNotification("example.paused", now).shouldBlock)
        assertFalse(evaluator.evaluateNotification("example.allowed", now).shouldBlock)
        assertFalse(evaluator.evaluateNotification("example.chat", now, "call").shouldBlock)
    }

    @Test
    fun invalidActionDurationAndReplacementAreRejectedWithoutClearingRules() {
        val root = payload(override("chat_app", now, now + 60_000))
        val original = root.toString()
        for (action in listOf("unsupported", "start")) {
            assertThrows(IllegalArgumentException::class.java) {
                QuickMutePayload.change(root, action, now, 0)
            }
            assertEquals(original, root.toString())
        }
        assertThrows(IllegalArgumentException::class.java) {
            QuickMutePayload.change(root, "replace", now, replacement = override("chat_app", now, now + 60_000))
        }
        assertEquals(original, root.toString())
    }

    @Test
    fun legacyPhoneSoundFieldsAreRemovedWithoutChangingNotificationData() {
        val root = payload(override("global_mute", now, now + 60_000))
            .put("phoneSoundArmed", true)
            .put("unmanagedAppsUntouched", false)
        root.getJSONArray("schedules").put(
            JSONObject().put("id", "legacy-rule").put("silencePhone", true)
        )
        root.getJSONArray("overrides").getJSONObject(0).put("silencePhone", true)

        assertTrue(QuickMutePayload.removePhoneSoundFields(root))
        assertFalse(root.has("phoneSoundArmed"))
        assertEquals(false, root.getBoolean("unmanagedAppsUntouched"))
        assertFalse(root.getJSONArray("schedules").getJSONObject(0).has("silencePhone"))
        assertFalse(root.getJSONArray("overrides").getJSONObject(0).has("silencePhone"))
        assertEquals("legacy-rule", root.getJSONArray("schedules").getJSONObject(0).getString("id"))
    }
}
