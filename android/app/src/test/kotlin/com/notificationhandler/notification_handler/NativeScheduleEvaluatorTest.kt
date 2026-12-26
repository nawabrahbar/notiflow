package com.notificationhandler.notification_handler

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Calendar

class NativeScheduleEvaluatorTest {

    private fun globalVipEvaluator(): NativeScheduleEvaluator = NativeScheduleEvaluator().apply {
        parsePayload("""
            {"managedApps":[
              {"id":"primary","packageName":"com.example.chat","enabled":true},
              {"id":"dual","packageName":"com.example.chat","userId":999,"enabled":true},
              {"id":"history","packageName":"com.example.history","enabled":true,"isHistoryOnly":true},
              {"id":"paused","packageName":"com.example.paused","enabled":false}],
             "schedules":[{"id":"block","appId":"primary","enabled":true,"mode":"allDayBlock",
               "startTime":{"hour":0,"minute":0},"endTime":{"hour":23,"minute":59},
               "daysOfWeek":[1,2,3,4,5,6,7]}],
             "overrides":[
               {"id":"global","appId":"global_mute","mode":"block","startMs":1,"endMs":2000000000000},
               {"id":"app","appId":"primary","mode":"block","startMs":1,"endMs":2000000000000}],
             "globalVips":[
               {"id":"vip","name":" Alice ","aliases":[" Mom ",""],"enabled":true},
               {"id":"disabled","name":"Bob","aliases":[],"enabled":false}],
             "signalImportance":{"ignoredSenders":{"com.example.chat":["Alice"]},"ignoredKeywords":["Alice"]}}
        """.trimIndent())
    }

    @Test
    fun globalVipMatchesExactNamesAndAliasesAcrossConfiguredProfilesOnly() {
        val evaluator = globalVipEvaluator()
        val now = 1795000000000L
        for (userId in listOf(0, 999)) {
            for (fields in listOf(
                Triple(" aLiCe ", "", ""),
                Triple("", "MOM", ""),
                Triple("", "", "Alice")
            )) {
                assertTrue(evaluator.isVipSender("com.example.chat", userId, fields.first, fields.second, fields.third))
                val decision = evaluator.evaluateNotification(
                    "com.example.chat", now, title = fields.first, userId = userId,
                    conversationTitle = fields.second, subText = fields.third
                )
                assertFalse(decision.shouldBlock)
                assertEquals("VIP", decision.ruleName)
            }
        }
        for (name in listOf("Alice Smith", "Alice: hello", "Bob", "")) {
            assertFalse(evaluator.isVipSender("com.example.chat", title = name))
            assertTrue(evaluator.evaluateNotification("com.example.chat", now, title = name).shouldBlock)
        }
        for ((pkg, uid) in listOf(
            "com.example.history" to 0, "com.unknown" to 0,
            "com.example.chat" to 10, "com.example.paused" to 0
        )) {
            assertFalse(evaluator.isVipSender(pkg, uid, title = "Alice"))
            assertFalse(evaluator.evaluateNotification(pkg, now, title = "Alice", userId = uid).ruleName == "VIP")
        }
        assertEquals("Call notification left untouched", evaluator.evaluateNotification(
            "com.example.chat", now, category = "call", title = "Alice"
        ).reason)
    }

    @Test
    fun globalVipCacheIgnoresLegacySenderRulesAndClearsAfterReset() {
        val evaluator = globalVipEvaluator()
        evaluator.parsePayload("""
            {"managedApps":[],"schedules":[],"overrides":[],
             "senderRules":[{"id":"legacy","appKey":"com.legacy","packageName":"com.legacy",
              "senderPattern":"Alice","isVip":true,"enabled":true,"mode":"allDayAllow",
              "startTime":{"hour":0,"minute":0},"endTime":{"hour":0,"minute":1},"daysOfWeek":[1]}]}
        """.trimIndent())
        assertTrue(evaluator.cachedGlobalVips.isEmpty())
        assertFalse(evaluator.isVipSender("com.legacy", title = "Alice"))
        assertFalse(evaluator.evaluateNotification(
            "com.legacy", System.currentTimeMillis(), title = "Alice"
        ).ruleName == "VIP")
        evaluator.parsePayload(null)
        assertTrue(evaluator.cachedGlobalVips.isEmpty())
        assertFalse(evaluator.isVipSender("com.legacy", title = "Alice Smith"))
    }

    @Test
    fun vipDisableAndReenableChangesDecisionsForNewMatchingPosts() {
        fun payload(enabled: Boolean, quickMute: Boolean) = """
            {"managedApps":[{"id":"chat","packageName":"com.example.chat","enabled":true}],
             "schedules":[{"id":"permanent","appId":"chat","enabled":true,"mode":"allDayBlock",
               "startTime":{"hour":0,"minute":0},"endTime":{"hour":23,"minute":59},
               "daysOfWeek":[1,2,3,4,5,6,7]}],
             "overrides":${if (quickMute) """[{"id":"global","appId":"global_mute","mode":"block",
               "startMs":1,"endMs":2000000000000}]""" else "[]"},
             "globalVips":[{"id":"vip","name":"Alice","aliases":["Mom"],"enabled":$enabled}]}
        """.trimIndent()

        for (quickMute in listOf(false, true)) {
            val evaluator = NativeScheduleEvaluator()
            for (enabled in listOf(true, false, true)) {
                evaluator.parsePayload(payload(enabled, quickMute))
                val decision = evaluator.evaluateNotification(
                    "com.example.chat", 1795000000000L, title = "Alice"
                )
                assertEquals(!enabled, decision.shouldBlock)
                if (enabled) assertEquals("VIP", decision.ruleName)
            }
        }
    }

    @Test
    fun historyOnlyAllowsAndRemainsEligibleForRecording() {
        val evaluator = NativeScheduleEvaluator()
        evaluator.parsePayload("""
            {"managedApps":[{"id":"history","packageName":"com.example.chat","enabled":true,"isHistoryOnly":true}],
             "schedules":[],"overrides":[],"unmanagedAppsUntouched":false}
        """.trimIndent())
        val decision = evaluator.evaluateNotification("com.example.chat", System.currentTimeMillis())
        assertFalse(decision.shouldBlock)
        assertTrue(decision.isManagedOrOverridden)
        assertTrue(evaluator.isHistoryOnlyPackage("com.example.chat"))
        assertFalse(evaluator.isHistoryOnlyPackage("com.unknown"))
    }

    @Test
    fun globalQuickMuteStillSilencesHistoryOnly() {
        val evaluator = NativeScheduleEvaluator()
        evaluator.parsePayload("""
            {"managedApps":[{"id":"history","packageName":"com.example.chat","enabled":true,"isHistoryOnly":true}],
             "schedules":[],"overrides":[
               {"id":"mute","appId":"global_mute","mode":"block",
                "startDateTime":"2026-01-01T00:00:00Z","endDateTime":"2030-01-01T00:00:00Z"}]}
        """.trimIndent())
        val decision = evaluator.evaluateNotification("com.example.chat", 1795000000000L)
        assertTrue(decision.shouldBlock)
        assertTrue(decision.isManagedOrOverridden)
        assertEquals("Global Mute", decision.ruleName)
        assertTrue(evaluator.isHistoryOnlyPackage("com.example.chat"))
    }

    @Test
    fun testUnmanagedAppReturnsFalse() {
        val evaluator = NativeScheduleEvaluator()
        evaluator.parsePayload("""
            {
                "managedApps": [],
                "schedules": [],
                "overrides": []
            }
        """.trimIndent())

        val shouldBlock = evaluator.shouldBlockNotification("com.unknown.app", System.currentTimeMillis())
        assertFalse("Unmanaged app must never be blocked", shouldBlock)
    }

    @Test
    fun testNormalIntervalAllowWindow() {
        val evaluator = NativeScheduleEvaluator()
        evaluator.parsePayload("""
            {
                "managedApps": [
                    {"id": "app_whatsapp", "packageName": "com.whatsapp", "enabled": true}
                ],
                "schedules": [
                    {
                        "id": "rule_1",
                        "appId": "app_whatsapp",
                        "enabled": true,
                        "mode": "allowDuring",
                        "startTime": {"hour": 9, "minute": 0},
                        "endTime": {"hour": 18, "minute": 0},
                        "daysOfWeek": [1, 2, 3, 4, 5, 6, 7],
                        "isOvernight": false
                    }
                ],
                "overrides": []
            }
        """.trimIndent())

        // 08:30 (outside 09:00-18:00) -> should BLOCK
        val morningBlocked = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, 8)
            set(Calendar.MINUTE, 30)
        }.timeInMillis
        assertTrue("8:30 AM should be blocked outside 9-18 allow window",
            evaluator.shouldBlockNotification("com.whatsapp", morningBlocked))

        // 12:00 (inside 09:00-18:00) -> should ALLOW (shouldBlock == false)
        val middayAllowed = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, 12)
            set(Calendar.MINUTE, 0)
        }.timeInMillis
        assertFalse("12:00 PM should be allowed inside 9-18 allow window",
            evaluator.shouldBlockNotification("com.whatsapp", middayAllowed))

        // 19:00 (outside 09:00-18:00) -> should BLOCK
        val eveningBlocked = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, 19)
            set(Calendar.MINUTE, 0)
        }.timeInMillis
        assertTrue("7:00 PM should be blocked outside 9-18 allow window",
            evaluator.shouldBlockNotification("com.whatsapp", eveningBlocked))
    }

    @Test
    fun testOvernightIntervalAllowWindow() {
        val evaluator = NativeScheduleEvaluator()
        evaluator.parsePayload("""
            {
                "managedApps": [
                    {"id": "app_whatsapp", "packageName": "com.whatsapp", "enabled": true}
                ],
                "schedules": [
                    {
                        "id": "rule_overnight",
                        "appId": "app_whatsapp",
                        "enabled": true,
                        "mode": "allowDuring",
                        "startTime": {"hour": 18, "minute": 0},
                        "endTime": {"hour": 6, "minute": 0},
                        "daysOfWeek": [1, 2, 3, 4, 5, 6, 7],
                        "isOvernight": true
                    }
                ],
                "overrides": []
            }
        """.trimIndent())

        // 17:30 (before 18:00) -> should BLOCK
        val afternoon = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, 17)
            set(Calendar.MINUTE, 30)
        }.timeInMillis
        assertTrue("5:30 PM should be blocked outside 18:00-06:00 allow window",
            evaluator.shouldBlockNotification("com.whatsapp", afternoon))

        // 20:00 (evening) -> should ALLOW
        val evening = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, 20)
            set(Calendar.MINUTE, 0)
        }.timeInMillis
        assertFalse("8:00 PM should be allowed in 18:00-06:00 window",
            evaluator.shouldBlockNotification("com.whatsapp", evening))

        // 03:00 (early morning) -> should ALLOW
        val night = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, 3)
            set(Calendar.MINUTE, 0)
        }.timeInMillis
        assertFalse("3:00 AM should be allowed in 18:00-06:00 window",
            evaluator.shouldBlockNotification("com.whatsapp", night))

        // 07:00 (after 06:00) -> should BLOCK
        val morning = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, 7)
            set(Calendar.MINUTE, 0)
        }.timeInMillis
        assertTrue("7:00 AM should be blocked outside 18:00-06:00 window",
            evaluator.shouldBlockNotification("com.whatsapp", morning))
    }

    @Test
    fun testGlobalMuteOverrideBlocksManagedApp() {
        val evaluator = NativeScheduleEvaluator()
        evaluator.parsePayload("""
            {
                "managedApps": [
                    {"id": "app_whatsapp", "packageName": "com.whatsapp", "enabled": true}
                ],
                "schedules": [],
                "overrides": [
                    {
                        "id": "ov_global",
                        "appId": "global_mute",
                        "mode": "block",
                        "startDateTime": "2026-01-01T00:00:00Z",
                        "endDateTime": "2030-01-01T00:00:00Z"
                    }
                ]
            }
        """.trimIndent())

        val testTime = java.time.Instant.parse("2026-06-01T12:00:00Z").toEpochMilli()
        assertTrue(
            "Global mute override must block managed app even without rules",
            evaluator.shouldBlockNotification("com.whatsapp", testTime)
        )
        assertTrue(
            "Global mute override must also block unmanaged app when Mute All is active",
            evaluator.shouldBlockNotification("com.other.app", testTime)
        )
    }

    @Test
    fun testEvaluateNotificationReturnsRuleNameAndTimeWindow() {
        val evaluator = NativeScheduleEvaluator()
        evaluator.parsePayload("""
            {
                "managedApps": [
                    {"id": "app_slack", "packageName": "com.Slack", "enabled": true}
                ],
                "schedules": [
                    {
                        "id": "rule_work",
                        "appId": "app_slack",
                        "name": "Deep Work Shield",
                        "enabled": true,
                        "mode": "blockDuring",
                        "startTime": {"hour": 9, "minute": 0},
                        "endTime": {"hour": 17, "minute": 0},
                        "daysOfWeek": [1, 2, 3, 4, 5, 6, 7],
                        "isOvernight": false
                    }
                ],
                "overrides": []
            }
        """.trimIndent())

        val blockTime = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, 11)
            set(Calendar.MINUTE, 15)
        }.timeInMillis

        val decision = evaluator.evaluateNotification("com.Slack", blockTime)
        assertTrue(decision.shouldBlock)
        assertTrue(decision.isManagedOrOverridden)
        org.junit.Assert.assertEquals("Deep Work Shield", decision.ruleName)
        org.junit.Assert.assertEquals("09:00 - 17:00", decision.timeWindow)
        assertTrue(decision.reason.contains("Deep Work Shield"))
        assertTrue(decision.reason.contains("09:00 - 17:00"))
    }

    @Test
    fun testPerAppTemporaryMuteOverrideWithLocalIsoAndEpochMs() {
        val evaluator = NativeScheduleEvaluator()
        val now = System.currentTimeMillis()
        val future = now + 15 * 60 * 1000L

        // Test with local ISO format WITHOUT trailing Z (the exact bug from 1.5.4) and epoch ms fallback
        evaluator.parsePayload("""
            {
                "managedApps": [
                    {"id": "app_slack_123", "packageName": "com.Slack", "enabled": true}
                ],
                "schedules": [],
                "overrides": [
                    {
                        "id": "ov_quick_15m",
                        "appId": "app_slack_123",
                        "mode": "block",
                        "startDateTime": "2026-11-14T10:30:00.123456",
                        "endDateTime": "2026-11-14T10:45:00.123456",
                        "startMs": $now,
                        "endMs": $future
                    }
                ]
            }
        """.trimIndent())

        val testTime = now + 5 * 60 * 1000L
        val decision = evaluator.evaluateNotification("com.Slack", testTime)
        assertTrue("Quick temporary mute override must block notifications during active window", decision.shouldBlock)
        assertTrue(decision.isManagedOrOverridden)
        assertTrue(decision.reason.contains("Muted by temporary app override"))

        // After the window expires -> should ALLOW
        val afterExpiryTime = future + 1000L
        val afterDecision = evaluator.evaluateNotification("com.Slack", afterExpiryTime)
        assertFalse("Notification must be allowed after override expires", afterDecision.shouldBlock)
    }

    @Test
    fun testPausedAppAllowsAndRemainsEligibleForActivityLogDuringMute() {
        val evaluator = NativeScheduleEvaluator()
        val now = System.currentTimeMillis()
        val future = now + 30 * 60 * 1000L

        evaluator.parsePayload("""
            {
                "managedApps": [
                    {"id": "app_discord_456", "packageName": "com.discord", "enabled": false}
                ],
                "schedules": [],
                "overrides": [
                    {
                        "id": "ov_discord_30m",
                        "appId": "app_discord_456",
                        "mode": "block",
                        "startDateTime": "2026-11-14T12:00:00Z",
                        "endDateTime": "2026-11-14T12:30:00Z",
                        "startMs": $now,
                        "endMs": $future
                    }
                ]
            }
        """.trimIndent())

        val testTime = now + 10 * 60 * 1000L
        val decision = evaluator.evaluateNotification("com.discord", testTime)
        assertFalse("A paused app must let notifications through even while a temporary mute is active", decision.shouldBlock)
        assertTrue("Paused home-page apps must still be included in the activity log", decision.isManagedOrOverridden)
    }

    @Test
    fun testHomePageAppsRemainEligibleForActivityLogRegardlessOfSchedule() {
        for (enabled in listOf(true, false)) {
            for (mode in listOf("allDayAllow", "allDayBlock")) {
                val evaluator = NativeScheduleEvaluator()
                evaluator.parsePayload("""
                    {
                        "managedApps": [
                            {"id": "app", "packageName": "com.example", "enabled": $enabled}
                        ],
                        "schedules": [
                            {
                                "id": "rule",
                                "appId": "app",
                                "enabled": true,
                                "mode": "$mode",
                                "startTime": {"hour": 0, "minute": 0},
                                "endTime": {"hour": 23, "minute": 59},
                                "daysOfWeek": [1, 2, 3, 4, 5, 6, 7]
                            }
                        ],
                        "overrides": []
                    }
                """.trimIndent())

                val decision = evaluator.evaluateNotification("com.example", System.currentTimeMillis())
                assertTrue("Managed app must be logged (enabled=$enabled, mode=$mode)", decision.isManagedOrOverridden)
                if (enabled && mode == "allDayBlock") {
                    assertTrue(decision.shouldBlock)
                } else {
                    assertFalse(decision.shouldBlock)
                }
            }
        }
    }

    @Test
    fun testUnmanagedAppsUntouchedFalseBlocksUnmanagedApps() {
        val evaluator = NativeScheduleEvaluator()
        evaluator.parsePayload("""
            {
                "managedApps": [],
                "schedules": [],
                "overrides": [],
                "unmanagedAppsUntouched": false
            }
        """.trimIndent())

        val decision = evaluator.evaluateNotification("com.unknown.app", System.currentTimeMillis())
        assertTrue("Unmanaged app must be blocked when unmanagedAppsUntouched is false", decision.shouldBlock)
        assertTrue(decision.isManagedOrOverridden)
        org.junit.Assert.assertEquals("Strict Mode", decision.ruleName)
    }

    @Test
    fun callNotificationsBypassScheduledRulesRegardlessOfLegacySetting() {
        val evaluator = NativeScheduleEvaluator()
        evaluator.parsePayload("""
            {
                "managedApps": [
                    {"id": "app_slack", "packageName": "com.Slack", "enabled": true}
                ],
                "schedules": [
                    {
                        "id": "rule_work",
                        "appId": "app_slack",
                        "name": "Deep Work Shield",
                        "enabled": true,
                        "mode": "blockDuring",
                        "startTime": {"hour": 9, "minute": 0},
                        "endTime": {"hour": 17, "minute": 0},
                        "daysOfWeek": [1, 2, 3, 4, 5, 6, 7],
                        "isOvernight": false,
                        "allowVipContacts": true
                    }
                ],
                "overrides": [],
                "vipEmergencyBypass": false
            }
        """.trimIndent())

        val callTime1 = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, 11)
            set(Calendar.MINUTE, 10)
            set(Calendar.SECOND, 0)
        }.timeInMillis
        val callTime2 = callTime1 + 60_000L

        val firstCall = evaluator.evaluateNotification("com.slack", callTime1, category = "call", title = "Alice")
        val secondCall = evaluator.evaluateNotification("com.slack", callTime2, category = "CALL", title = "Alice")
        assertFalse(firstCall.shouldBlock)
        assertFalse(firstCall.isManagedOrOverridden)
        assertFalse(secondCall.shouldBlock)
        assertTrue(evaluator.evaluateNotification("com.slack", callTime1, category = "msg").shouldBlock)
    }

    private fun globalMutePayload(bypass: Boolean) = """
        {
            "managedApps": [],
            "schedules": [],
            "overrides": [
                {
                    "id": "ov_global",
                    "appId": "global_mute",
                    "mode": "block",
                    "startDateTime": "2026-01-01T00:00:00Z",
                    "endDateTime": "2030-01-01T00:00:00Z"
                }
            ],
            "vipEmergencyBypass": $bypass
        }
    """.trimIndent()

    @Test
    fun callNotificationsBypassGlobalMuteRegardlessOfLegacySetting() {
        val t1 = java.time.Instant.parse("2026-06-01T12:00:00Z").toEpochMilli()
        for (bypass in listOf(true, false)) {
            val evaluator = NativeScheduleEvaluator()
            evaluator.parsePayload(globalMutePayload(bypass))
            val first = evaluator.evaluateNotification("com.google.android.dialer", t1, category = "call", title = "Mom")
            val second = evaluator.evaluateNotification("com.google.android.dialer", t1 + 90_000L, category = "call", title = "Mom")
            assertFalse(first.shouldBlock)
            assertFalse(second.shouldBlock)
            assertFalse(first.isManagedOrOverridden)
            assertTrue(evaluator.evaluateNotification("com.whatsapp", t1, category = "msg").shouldBlock)
        }
    }

    @Test
    fun callNotificationsBypassPerAppTemporaryMute() {
        val evaluator = NativeScheduleEvaluator()
        evaluator.parsePayload("""
            {
                "managedApps": [{"id": "app_chat", "packageName": "com.chat", "enabled": true}],
                "schedules": [],
                "overrides": [{
                    "id": "ov_chat", "appId": "app_chat", "mode": "block",
                    "startDateTime": "2026-01-01T00:00:00Z",
                    "endDateTime": "2030-01-01T00:00:00Z"
                }]
            }
        """.trimIndent())
        val t1 = java.time.Instant.parse("2026-06-01T12:00:00Z").toEpochMilli()
        assertFalse(evaluator.evaluateNotification("com.chat", t1, category = "android.category.call").shouldBlock)
        assertTrue(evaluator.evaluateNotification("com.chat", t1, category = "msg").shouldBlock)
    }

    @Test
    fun recognizesCallMetadataWithoutTreatingMessagesAsCalls() {
        assertTrue(isCallNotification("call", false))
        assertTrue(isCallNotification("CALL", false))
        assertTrue(isCallNotification("android.category.call", false))
        assertTrue(isCallNotification("", true))
        assertFalse(isCallNotification("msg", false))
        assertFalse(isCallNotification("", false))
    }
}
