package com.notificationhandler.notification_handler

import android.content.Context
import android.content.ComponentName
import android.content.Intent
import android.content.SharedPreferences
import android.app.AlarmManager
import android.app.PendingIntent
import androidx.core.app.NotificationManagerCompat
import org.json.JSONObject
import java.util.Calendar

internal fun appKeyFor(packageName: String, userId: Int = 0): String =
    if (userId == 0) packageName else "$packageName#$userId"

data class NativeManagedApp(
    val id: String,
    val packageName: String,
    val enabled: Boolean,
    val isHistoryOnly: Boolean = false,
    val userId: Int = 0
) {
    val appKey: String get() = appKeyFor(packageName, userId)
}

data class NativeTimeOfDay(
    val hour: Int,
    val minute: Int
) : Comparable<NativeTimeOfDay> {
    val totalMinutes: Int get() = hour * 60 + minute

    override fun compareTo(other: NativeTimeOfDay): Int =
        totalMinutes.compareTo(other.totalMinutes)
}

data class NativeScheduleRule(
    val id: String,
    val appId: String,
    val name: String? = null,
    val enabled: Boolean,
    val mode: String, // allowDuring, blockDuring, allDayAllow, allDayBlock
    val startTime: NativeTimeOfDay,
    val endTime: NativeTimeOfDay,
    val daysOfWeek: Set<Int>, // 1 = Monday ... 7 = Sunday
    val isOvernight: Boolean,
    val allowVipContacts: Boolean = true
)

data class NativeOverride(
    val id: String,
    val appId: String,
    val mode: String, // allow, block
    val startMs: Long,
    val endMs: Long
)

data class NativeGlobalVip(
    val id: String,
    val name: String,
    val aliases: List<String> = emptyList(),
    val enabled: Boolean = true
) {
    fun matches(title: String, conversationTitle: String, subText: String): Boolean {
        if (!enabled) return false
        val names = (listOf(name) + aliases).map { it.trim() }.filter { it.isNotEmpty() }
        return listOf(title, conversationTitle, subText).any { candidate ->
            names.any { it.equals(candidate.trim(), ignoreCase = true) }
        }
    }
}

data class NativeEvaluationDecision(
    val shouldBlock: Boolean,
    val isManagedOrOverridden: Boolean,
    val reason: String,
    val ruleName: String? = null,
    val timeWindow: String? = null,
    /** Set when the notification should be snoozed (not cancelled) for this long. */
    val snoozeDurationMs: Long? = null,
    /** True when this post is a notification Notiflow had snoozed coming back. */
    val isReturningOriginal: Boolean = false
)

/** Lets the store re-snooze or cancel held notifications through the connected listener. */
interface HeldNotificationController {
    fun snooze(key: String, durationMs: Long): Boolean
    fun cancel(key: String): Boolean
}

/**
 * Pure Kotlin evaluator for background schedule decisions.
 * Completely testable on JVM without Android Context.
 */
class NativeScheduleEvaluator {
    @Volatile
    var cachedApps: Map<String, NativeManagedApp> = emptyMap()
        private set

    @Volatile
    var cachedRules: List<NativeScheduleRule> = emptyList()
        private set

    @Volatile
    var cachedOverrides: Map<String, NativeOverride> = emptyMap()
        private set

    @Volatile
    var cachedGlobalVips: List<NativeGlobalVip> = emptyList()
        private set

    @Volatile
    var unmanagedAppsUntouched: Boolean = true
        private set

    @Volatile
    var vipEmergencyBypass: Boolean = true
        private set

    @Synchronized
    fun parsePayload(payload: String?) {
        if (payload.isNullOrBlank()) {
            cachedApps = emptyMap()
            cachedRules = emptyList()
            cachedOverrides = emptyMap()
            cachedGlobalVips = emptyList()
            unmanagedAppsUntouched = true
            vipEmergencyBypass = true
            return
        }

        try {
            val root = JSONObject(payload)

            unmanagedAppsUntouched = root.optBoolean("unmanagedAppsUntouched", true)
            vipEmergencyBypass = root.optBoolean("vipEmergencyBypass", true)

            // 1. Managed Apps
            val appsArray = root.optJSONArray("managedApps") ?: org.json.JSONArray()
            val appsMap = mutableMapOf<String, NativeManagedApp>()
            for (i in 0 until appsArray.length()) {
                val obj = appsArray.getJSONObject(i)
                val app = NativeManagedApp(
                    id = obj.getString("id"),
                    packageName = obj.getString("packageName"),
                    enabled = obj.optBoolean("enabled", true),
                    isHistoryOnly = obj.optBoolean("isHistoryOnly", false),
                    userId = obj.optInt("userId", 0)
                )
                appsMap[app.appKey] = app
            }
            cachedApps = appsMap

            // 2. Schedule Rules
            val rulesArray = root.optJSONArray("schedules") ?: org.json.JSONArray()
            val rulesList = mutableListOf<NativeScheduleRule>()
            for (i in 0 until rulesArray.length()) {
                val obj = rulesArray.getJSONObject(i)
                val startObj = obj.getJSONObject("startTime")
                val endObj = obj.getJSONObject("endTime")

                val daysArray = obj.getJSONArray("daysOfWeek")
                val daysSet = mutableSetOf<Int>()
                for (d in 0 until daysArray.length()) {
                    daysSet.add(daysArray.getInt(d))
                }

                val startTime = NativeTimeOfDay(startObj.getInt("hour"), startObj.getInt("minute"))
                val endTime = NativeTimeOfDay(endObj.getInt("hour"), endObj.getInt("minute"))
                val rawName = obj.optString("name", "").trim()

                val allowVipContacts = obj.optBoolean("allowVipContacts", true)

                val rule = NativeScheduleRule(
                    id = obj.getString("id"),
                    appId = obj.getString("appId"),
                    name = if (rawName.isNotEmpty()) rawName else null,
                    enabled = obj.optBoolean("enabled", true),
                    mode = obj.getString("mode"),
                    startTime = startTime,
                    endTime = endTime,
                    daysOfWeek = daysSet,
                    isOvernight = obj.optBoolean("isOvernight", startTime > endTime),
                    allowVipContacts = allowVipContacts
                )
                rulesList.add(rule)
            }
            cachedRules = rulesList

            // 3. Overrides
            val overridesArray = root.optJSONArray("overrides") ?: org.json.JSONArray()
            val overridesMap = mutableMapOf<String, NativeOverride>()
            for (i in 0 until overridesArray.length()) {
                val obj = overridesArray.getJSONObject(i)
                val startMs = parseTimestampMs(obj, "startDateTime", "startMs")
                val endMs = parseTimestampMs(obj, "endDateTime", "endMs")

                val ov = NativeOverride(
                    id = obj.getString("id"),
                    appId = obj.getString("appId"),
                    mode = obj.getString("mode"),
                    startMs = startMs,
                    endMs = endMs
                )
                overridesMap[ov.appId] = ov

                // Also map appKey <-> appId for per-app overrides so lookups succeed either way
                val matchingApp = appsMap.values.firstOrNull {
                    it.id.equals(ov.appId, ignoreCase = true) ||
                        it.appKey.equals(ov.appId, ignoreCase = true) ||
                        (it.userId == 0 && it.packageName.equals(ov.appId, ignoreCase = true))
                }
                if (matchingApp != null) {
                    overridesMap[matchingApp.appKey] = ov
                    overridesMap[matchingApp.id] = ov
                }
            }
            cachedOverrides = overridesMap

            val vipArray = root.optJSONArray("globalVips") ?: org.json.JSONArray()
            cachedGlobalVips = (0 until vipArray.length()).mapNotNull { index ->
                val obj = vipArray.optJSONObject(index) ?: return@mapNotNull null
                val id = obj.optString("id", "").trim()
                val name = obj.optString("name", "").trim()
                if (id.isEmpty() || name.isEmpty()) return@mapNotNull null
                NativeGlobalVip(
                    id = id,
                    name = name,
                    aliases = parseStringList(obj.optJSONArray("aliases")),
                    enabled = obj.optBoolean("enabled", true)
                )
            }

        } catch (e: Exception) {
            // Gracefully ignore parse error in background
        }
    }

    private fun parseStringList(arr: org.json.JSONArray?): List<String> {
        if (arr == null) return emptyList()
        val list = mutableListOf<String>()
        for (i in 0 until arr.length()) {
            val s = arr.optString(i, "").trim()
            if (s.isNotEmpty()) list.add(s)
        }
        return list
    }

    private fun parseTimestampMs(obj: JSONObject, keyIso: String, keyMs: String): Long {
        val ms = obj.optLong(keyMs, -1L)
        if (ms > 0) return ms

        val iso = obj.optString(keyIso, "").trim()
        if (iso.isEmpty()) return 0L

        // 1. Standard ISO Instant (UTC with 'Z')
        try {
            return java.time.Instant.parse(iso).toEpochMilli()
        } catch (_: Exception) {}

        // 2. OffsetDateTime (e.g. 2026-11-14T10:30:00+02:00)
        try {
            return java.time.OffsetDateTime.parse(iso).toInstant().toEpochMilli()
        } catch (_: Exception) {}

        // 3. LocalDateTime (local ISO without zone: 2026-11-14T10:30:00.123456)
        try {
            return java.time.LocalDateTime.parse(iso)
                .atZone(java.time.ZoneId.systemDefault())
                .toInstant()
                .toEpochMilli()
        } catch (_: Exception) {}

        // 4. Numeric string epoch
        try {
            val num = iso.toLongOrNull()
            if (num != null && num > 0) return num
        } catch (_: Exception) {}

        return 0L
    }

    // Tracks caller timestamps for the 3-minute urgent repeated call bypass:
    // Key is "$packageName:$callerIdentity", Value is timestampMs of the last call
    private val callerHistory = java.util.concurrent.ConcurrentHashMap<String, Long>()

    /**
     * Urgent repeated-call check (3-minute window). Returns true when this is the
     * 2nd call from the same caller within 3 minutes; otherwise records the call.
     */
    private fun isRepeatCallBypass(packageName: String, title: String, postTimeMs: Long): Boolean {
        val callerKey = "$packageName:${if (title.isNotBlank()) title.trim() else "unknown"}"
        val lastCallMs = callerHistory[callerKey]
        val threeMinutesMs = 3 * 60 * 1000L

        if (callerHistory.size > 200) {
            callerHistory.entries.removeIf { postTimeMs - it.value > threeMinutesMs * 3 }
        }

        if (lastCallMs != null && (postTimeMs - lastCallMs) in 1..threeMinutesMs) {
            callerHistory.remove(callerKey)
            return true
        }
        callerHistory[callerKey] = postTimeMs
        return false
    }

    private fun findManagedApp(packageName: String, userId: Int = 0): NativeManagedApp? {
        val key = appKeyFor(packageName, userId)
        return cachedApps[key]
            ?: cachedApps.entries.firstOrNull { it.key.equals(key, ignoreCase = true) }?.value
    }

    fun isVipSender(
        packageName: String,
        userId: Int = 0,
        title: String = "",
        conversationTitle: String = "",
        subText: String = ""
    ): Boolean {
        return matchesGlobalVip(packageName, userId, title, conversationTitle, subText)
    }

    private fun matchesGlobalVip(
        packageName: String,
        userId: Int,
        title: String,
        conversationTitle: String,
        subText: String
    ): Boolean {
        val app = findManagedApp(packageName, userId) ?: return false
        if (!app.enabled || app.isHistoryOnly) return false
        return cachedGlobalVips.any { it.matches(title, conversationTitle, subText) }
    }

    fun evaluateNotification(
        packageName: String,
        postTimeMs: Long,
        category: String = "",
        title: String = "",
        userId: Int = 0,
        conversationTitle: String = "",
        subText: String = ""
    ): NativeEvaluationDecision {
        // Keep the legacy repeat-caller implementation below dormant for future research.
        if (isCallNotification(category, false)) {
            return NativeEvaluationDecision(
                shouldBlock = false,
                isManagedOrOverridden = false,
                reason = "Call notification left untouched"
            )
        }
        val appKey = appKeyFor(packageName, userId)
        val app = findManagedApp(packageName, userId)
        val appOverride = (if (app != null) cachedOverrides[app.id] ?: cachedOverrides[app.appKey] else null)
            ?: cachedOverrides[appKey]

        // 0. A paused (disabled) app always lets notifications through, even while a temporary mute is running
        if (app != null && !app.enabled) {
            return NativeEvaluationDecision(
                shouldBlock = false,
                isManagedOrOverridden = true,
                reason = "Unmanaged or paused app"
            )
        }

        val cal = Calendar.getInstance().apply { timeInMillis = postTimeMs }
        val dayOfWeek = cal.get(Calendar.DAY_OF_WEEK)
        val todayIso = if (dayOfWeek == Calendar.SUNDAY) 7 else dayOfWeek - 1
        val yesterdayIso = if (todayIso == 1) 7 else todayIso - 1
        val currentTime = NativeTimeOfDay(cal.get(Calendar.HOUR_OF_DAY), cal.get(Calendar.MINUTE))

        // Priority 1: Global VIP breakthrough (breaks through schedules and Quick Mute).
        if (matchesGlobalVip(packageName, userId, title, conversationTitle, subText)) {
            return NativeEvaluationDecision(
                shouldBlock = false,
                isManagedOrOverridden = true,
                reason = "Allowed: VIP breakthrough",
                ruleName = "VIP"
            )
        }

        // 1. Check active per-app override (takes priority over recurring schedules)
        if (appOverride != null && postTimeMs >= appOverride.startMs && postTimeMs < appOverride.endMs) {
            val blocked = appOverride.mode == "block"
            return NativeEvaluationDecision(
                shouldBlock = blocked,
                isManagedOrOverridden = true,
                reason = if (blocked) "Muted by temporary app override" else "Allowed by temporary app override",
                ruleName = "Temporary Override"
            )
        }

        val isCall = category.equals("call", ignoreCase = true) ||
                     category.equals("android.category.call", ignoreCase = true)

        // 2. Check active global override (applies to enabled managed apps, and global_mute applies if active)
        val globalOverride = cachedOverrides["global_mute"]
            ?: cachedOverrides["global_allow"]
            ?: cachedOverrides["global"]
        if (globalOverride != null && postTimeMs >= globalOverride.startMs && postTimeMs < globalOverride.endMs) {
            val blocked = globalOverride.mode == "block"
            if (blocked && (app == null || app.enabled)) {
                // Repeat callers ring through during Quick Mute when the toggle is on
                if (vipEmergencyBypass && isCall && isRepeatCallBypass(packageName, title, postTimeMs)) {
                    return NativeEvaluationDecision(
                        shouldBlock = false,
                        isManagedOrOverridden = true,
                        reason = "Allowed by urgent repeated call bypass (< 3 mins)",
                        ruleName = "Urgent Call Bypass"
                    )
                }
                return NativeEvaluationDecision(
                    shouldBlock = true,
                    isManagedOrOverridden = true,
                    reason = "Silenced by Global Mute override",
                    ruleName = "Global Mute"
                )
            } else if (!blocked && app != null && app.enabled) {
                return NativeEvaluationDecision(
                    shouldBlock = false,
                    isManagedOrOverridden = true,
                    reason = "Allowed by Global Allow override",
                    ruleName = "Global Allow"
                )
            }
        }

        if (app == null) {
            if (!unmanagedAppsUntouched) {
                return NativeEvaluationDecision(
                    shouldBlock = true,
                    isManagedOrOverridden = true,
                    reason = "Blocked (unmanaged apps pass-through disabled)",
                    ruleName = "Strict Mode"
                )
            }
            return NativeEvaluationDecision(
                shouldBlock = false,
                isManagedOrOverridden = false,
                reason = "Unmanaged or paused app"
            )
        }

        if (app.isHistoryOnly) {
            return NativeEvaluationDecision(
                shouldBlock = false,
                isManagedOrOverridden = true,
                reason = "Recorded for history, no app-specific rules"
            )
        }

        // Priority 2: App-level rules
        val activeRules = cachedRules.filter { it.appId == app.id && it.enabled }
        if (activeRules.isEmpty()) {
            return NativeEvaluationDecision(
                shouldBlock = false,
                isManagedOrOverridden = true,
                reason = "Allowed (no active schedule rules)"
            )
        }

        val allowRules = activeRules.filter { it.mode == "allowDuring" || it.mode == "allDayAllow" }
        val blockRules = activeRules.filter { it.mode == "blockDuring" || it.mode == "allDayBlock" }

        // Explicit block rules take priority
        for (rule in blockRules) {
            if (isRuleMatching(rule, todayIso, yesterdayIso, currentTime)) {
                val label = rule.name ?: "Block Schedule"
                val window = formatRuleWindow(rule)

                // Urgent repeated call escalation check (3-minute window)
                if (vipEmergencyBypass && isCall && rule.allowVipContacts) {
                    if (isRepeatCallBypass(packageName, title, postTimeMs)) {
                        return NativeEvaluationDecision(
                            shouldBlock = false,
                            isManagedOrOverridden = true,
                            reason = "Allowed by urgent repeated call bypass (< 3 mins)",
                            ruleName = "Urgent Call Bypass",
                            timeWindow = window
                        )
                    }
                }

                return NativeEvaluationDecision(
                    shouldBlock = true,
                    isManagedOrOverridden = true,
                    reason = "Blocked by ‘$label’ rule ($window)",
                    ruleName = label,
                    timeWindow = window
                )
            }
        }

        // Allow rules
        if (allowRules.isNotEmpty()) {
            for (rule in allowRules) {
                if (isRuleMatching(rule, todayIso, yesterdayIso, currentTime)) {
                    val label = rule.name ?: "Allow Schedule"
                    val window = formatRuleWindow(rule)
                    return NativeEvaluationDecision(
                        shouldBlock = false,
                        isManagedOrOverridden = true,
                        reason = "Allowed by ‘$label’ rule ($window)",
                        ruleName = label,
                        timeWindow = window
                    )
                }
            }
            val firstAllow = allowRules.first()
            val label = firstAllow.name ?: "Allow Schedule"
            val window = formatRuleWindow(firstAllow)

            // Urgent repeated call escalation check outside allow window
            if (vipEmergencyBypass && isCall && firstAllow.allowVipContacts) {
                if (isRepeatCallBypass(packageName, title, postTimeMs)) {
                    return NativeEvaluationDecision(
                        shouldBlock = false,
                        isManagedOrOverridden = true,
                        reason = "Allowed by urgent repeated call bypass (< 3 mins)",
                        ruleName = "Urgent Call Bypass",
                        timeWindow = window
                    )
                }
            }

            return NativeEvaluationDecision(
                shouldBlock = true,
                isManagedOrOverridden = true,
                reason = "Blocked outside ‘$label’ allow window ($window)",
                ruleName = label,
                timeWindow = window
            )
        }

        return NativeEvaluationDecision(
            shouldBlock = false,
            isManagedOrOverridden = true,
            reason = "Outside active block schedule"
        )
    }

    fun shouldBlockNotification(
        packageName: String,
        postTimeMs: Long,
        category: String = "",
        title: String = "",
        userId: Int = 0
    ): Boolean {
        return evaluateNotification(
            packageName = packageName,
            postTimeMs = postTimeMs,
            category = category,
            title = title,
            userId = userId
        ).shouldBlock
    }

    @Volatile
    internal var lastWindowProbeCount: Int = 0
        private set

    private fun ruleIntervalsForDay(
        rules: List<NativeScheduleRule>,
        todayIso: Int,
        yesterdayIso: Int
    ): List<Pair<Int, Int>> {
        val intervals = mutableListOf<Pair<Int, Int>>()
        for (rule in rules) {
            if (rule.mode == "allDayAllow" || rule.mode == "allDayBlock") {
                if (rule.daysOfWeek.contains(todayIso)) intervals.add(0 to 1440)
                continue
            }
            if (!rule.isOvernight) {
                if (rule.daysOfWeek.contains(todayIso)) {
                    val startMin = rule.startTime.hour * 60 + rule.startTime.minute
                    val endMin = rule.endTime.hour * 60 + rule.endTime.minute
                    if (startMin <= endMin) {
                        intervals.add(startMin to (endMin + 1).coerceAtMost(1440))
                    }
                }
            } else {
                if (rule.daysOfWeek.contains(todayIso)) {
                    val startMin = rule.startTime.hour * 60 + rule.startTime.minute
                    intervals.add(startMin to 1440)
                }
                if (rule.daysOfWeek.contains(yesterdayIso)) {
                    val endMin = rule.endTime.hour * 60 + rule.endTime.minute
                    intervals.add(0 to (endMin + 1).coerceAtMost(1440))
                }
            }
        }
        return intervals
    }

    private fun mergeMinuteIntervals(intervals: List<Pair<Int, Int>>): List<Pair<Int, Int>> {
        val valid = intervals.filter { it.first < it.second }.sortedBy { it.first }
        if (valid.isEmpty()) return emptyList()
        val merged = mutableListOf<Pair<Int, Int>>()
        var curStart = valid[0].first
        var curEnd = valid[0].second
        for (i in 1 until valid.size) {
            val (nextStart, nextEnd) = valid[i]
            if (nextStart <= curEnd) {
                curEnd = maxOf(curEnd, nextEnd)
            } else {
                merged.add(curStart to curEnd)
                curStart = nextStart
                curEnd = nextEnd
            }
        }
        merged.add(curStart to curEnd)
        return merged
    }

    private fun coversFullDay(merged: List<Pair<Int, Int>>): Boolean =
        merged.size == 1 && merged[0].first <= 0 && merged[0].second >= 1440

    private fun hasUncoveredMinute(
        allowedIntervals: List<Pair<Int, Int>>,
        mergedBlocked: List<Pair<Int, Int>>
    ): Boolean {
        for ((aStart, aEnd) in allowedIntervals) {
            if (aStart >= aEnd) continue
            if (mergedBlocked.none { (bStart, bEnd) -> bStart <= aStart && bEnd >= aEnd }) {
                return true
            }
        }
        return false
    }

    internal fun isScheduleBlocked24x7(packageName: String, userId: Int = 0): Boolean {
        val app = findManagedApp(packageName, userId)
        if (app == null) return !unmanagedAppsUntouched
        if (!app.enabled || app.isHistoryOnly) return false
        val activeRules = cachedRules.filter { it.appId == app.id && it.enabled }
        if (activeRules.isEmpty()) return false
        val blockRules = activeRules.filter { it.mode == "blockDuring" || it.mode == "allDayBlock" }
        val allowRules = activeRules.filter { it.mode == "allowDuring" || it.mode == "allDayAllow" }
        for (day in 1..7) {
            val prevDay = if (day == 1) 7 else day - 1
            val mergedBlocked = mergeMinuteIntervals(ruleIntervalsForDay(blockRules, day, prevDay))
            if (coversFullDay(mergedBlocked)) continue
            if (allowRules.isEmpty()) return false
            val allowedIntervals = ruleIntervalsForDay(allowRules, day, prevDay)
            if (hasUncoveredMinute(allowedIntervals, mergedBlocked)) return false
        }
        return true
    }

    private fun resolveOverridesFor(
        packageName: String,
        userId: Int
    ): Triple<NativeManagedApp?, NativeOverride?, NativeOverride?> {
        val appKey = appKeyFor(packageName, userId)
        val app = findManagedApp(packageName, userId)
        val appOverride = (if (app != null) cachedOverrides[app.id] ?: cachedOverrides[app.appKey] else null)
            ?: cachedOverrides[appKey]
        val globalOverride = cachedOverrides["global_mute"]
            ?: cachedOverrides["global_allow"]
            ?: cachedOverrides["global"]
        return Triple(app, appOverride, globalOverride)
    }

    internal fun hasAnyAllowOverrideFor(packageName: String, userId: Int = 0): Boolean {
        val (app, appOverride, globalOverride) = resolveOverridesFor(packageName, userId)
        if (appOverride != null && appOverride.mode != "block" && appOverride.startMs < appOverride.endMs) {
            return true
        }
        if (globalOverride != null &&
            globalOverride.mode != "block" &&
            app != null &&
            app.enabled &&
            globalOverride.startMs < globalOverride.endMs
        ) {
            return true
        }
        return false
    }

    private fun hasAllowOverrideOverlapping(
        packageName: String,
        userId: Int,
        rangeStartMs: Long,
        rangeEndMs: Long
    ): Boolean {
        val (app, appOverride, globalOverride) = resolveOverridesFor(packageName, userId)
        if (appOverride != null &&
            appOverride.mode != "block" &&
            appOverride.startMs < appOverride.endMs &&
            appOverride.startMs <= rangeEndMs &&
            appOverride.endMs > rangeStartMs
        ) {
            return true
        }
        if (globalOverride != null &&
            globalOverride.mode != "block" &&
            app != null &&
            app.enabled &&
            globalOverride.startMs < globalOverride.endMs &&
            globalOverride.startMs <= rangeEndMs &&
            globalOverride.endMs > rangeStartMs
        ) {
            return true
        }
        return false
    }

    /**
     * Finds the continuous silenced period around [timeMs] for [packageName] with the
     * current rules and overrides, so overlapping rules, overnight rules and temporary
     * mutes merge into one window. Scans minute by minute without side effects.
     *
     * Returns `startMs` (first silenced minute) and `endMs` (last silenced minute), or
     * null when the app is not silenced at [timeMs] or stays silenced beyond
     * [maxScanDays] in either direction (treated as a permanent mute: no digest).
     */
    fun findSilencedWindow(
        packageName: String,
        timeMs: Long,
        maxScanDays: Int = 8,
        userId: Int = 0
    ): Pair<Long, Long>? {
        lastWindowProbeCount = 0
        if (!evaluateNotification(packageName, timeMs, userId = userId).shouldBlock) return null
        val minuteMs = 60_000L
        val maxSteps = maxScanDays * 24 * 60
        val baseMinute = timeMs - Math.floorMod(timeMs, minuteMs)
        val minProbeMs = baseMinute - maxSteps * minuteMs
        val maxProbeMs = baseMinute + maxSteps * minuteMs

        if (isScheduleBlocked24x7(packageName, userId)) {
            val futureAllow = hasAllowOverrideOverlapping(
                packageName,
                userId,
                baseMinute + minuteMs,
                maxProbeMs
            )
            val pastAllow = hasAllowOverrideOverlapping(
                packageName,
                userId,
                minProbeMs,
                baseMinute - minuteMs
            )
            if (!futureAllow || !pastAllow) return null
        }

        var end: Long? = null
        var probe = baseMinute
        for (i in 0 until maxSteps) {
            val next = probe + minuteMs
            lastWindowProbeCount++
            if (!evaluateNotification(packageName, next, userId = userId).shouldBlock) {
                end = probe
                break
            }
            probe = next
        }
        if (end == null) return null

        var start: Long? = null
        probe = baseMinute
        for (i in 0 until maxSteps) {
            val prev = probe - minuteMs
            lastWindowProbeCount++
            if (!evaluateNotification(packageName, prev, userId = userId).shouldBlock) {
                start = probe
                break
            }
            probe = prev
        }
        if (start == null) return null
        return Pair(start, end)
    }

    fun isManagedPackage(packageName: String, userId: Int = 0): Boolean {
        val app = findManagedApp(packageName, userId) ?: return false
        return app.enabled
    }

    fun isHistoryOnlyPackage(packageName: String, userId: Int = 0): Boolean =
        findManagedApp(packageName, userId)?.isHistoryOnly == true

    private fun formatRuleWindow(rule: NativeScheduleRule): String {
        if (rule.mode == "allDayAllow" || rule.mode == "allDayBlock") {
            return "All Day"
        }
        return String.format(
            "%02d:%02d - %02d:%02d",
            rule.startTime.hour,
            rule.startTime.minute,
            rule.endTime.hour,
            rule.endTime.minute
        )
    }

    private fun isRuleMatching(
        rule: NativeScheduleRule,
        todayIso: Int,
        yesterdayIso: Int,
        currentTime: NativeTimeOfDay
    ): Boolean {
        if (rule.mode == "allDayAllow" || rule.mode == "allDayBlock") {
            return rule.daysOfWeek.contains(todayIso)
        }

        if (!rule.isOvernight) {
            if (!rule.daysOfWeek.contains(todayIso)) return false
            return currentTime >= rule.startTime && currentTime <= rule.endTime
        } else {
            if (rule.daysOfWeek.contains(todayIso) && currentTime >= rule.startTime) {
                return true
            }
            if (rule.daysOfWeek.contains(yesterdayIso) && currentTime <= rule.endTime) {
                return true
            }
            return false
        }
    }
}

class NativeScheduleStore(context: Context) {
    companion object {
        const val PREF_NAME = "notification_handler_schedules"
        const val KEY_PAYLOAD = "payload"
        const val KEY_ACTIVITY_LOG = "activity_log"
        private const val KEY_LAST_PRUNE_MS = "activity_last_prune_ms"
        private const val DEDUP_WINDOW_MS = 2000L
        private const val PRUNE_INTERVAL_MS = 24L * 60 * 60 * 1000
        private const val LEGACY_PHONE_SOUND_PREFS = "notiflow_phone_silence"
        private const val LEGACY_PHONE_SOUND_ACTION =
            "com.notificationhandler.PHONE_SILENCE_BOUNDARY"
        private const val LEGACY_PHONE_SOUND_RECEIVER =
            "com.notificationhandler.notification_handler.PhoneSilenceReceiver"
        val resetLock = Any()

        // Shared across listener and bridge NativeScheduleStore instances so rule edits
        // and resets keep the listener's fast-path held index consistent.
        internal val heldKeys = java.util.concurrent.ConcurrentHashMap<String, Long>()
        internal val pendingHeldKeys = mutableMapOf<String, Long>()
        internal var resetGeneration = 0L

        @Volatile
        var isHeldKeysLoaded: Boolean = false
            internal set

        @Volatile
        var onActivityUpdatedListener: (() -> Unit)? = null
        @Volatile
        var onGlobalOverridesUpdatedListener: (() -> Unit)? = null

        @Volatile
        internal var clockGeneration: Long = 0L
            private set

        internal fun invalidateWindowCaches() {
            clockGeneration++
        }

        internal fun notifyActivityUpdated(context: Context) {
            // The notification listener can run without a Flutter engine.
            OverviewWidgets.request(context)
            onActivityUpdatedListener?.invoke()
        }
    }

    private val appContext: Context = context.applicationContext

    private val prefs: SharedPreferences =
        context.applicationContext.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE)

    private val database by lazy { NotiflowDatabase.getInstance(appContext) }

    private val evaluator = NativeScheduleEvaluator()

    @Volatile
    private var lastLoadedPayload: String? = null

    private data class CachedWindow(
        val startMs: Long?,
        val endMs: Long?,
        val validFromMs: Long,
        val validUntilMs: Long,
        val timeZoneId: String,
        val offsetMs: Int,
        val clockGen: Long
    )

    // Last computed silenced window per package, valid while payload, time zone, offset, and clock are unchanged.
    private val windowCache = java.util.concurrent.ConcurrentHashMap<String, CachedWindow>()

    enum class FastHideOutcome { NONE, SNOOZED, CANCELLED }

    data class FastPathDecision(
        val decision: NativeEvaluationDecision,
        val snoozeDurationMs: Long? = null,
        val releaseAtMs: Long? = null,
        val isKnownHeld: Boolean = false,
        val payloadSnapshot: String? = null,
        val resetGeneration: Long = NativeScheduleStore.resetGeneration
    )

    init {
        cleanupLegacyPhoneSound()
        loadFromPreferences()
        migrateLegacyActivityLog()
        pruneIfDue(force = true)
    }

    fun savePayload(jsonPayload: String) = synchronized(resetLock) {
        val current = prefs.getString(KEY_PAYLOAD, null)?.let(::JSONObject)
        commitPayload(QuickMutePayload.merge(current, JSONObject(jsonPayload)))
    }

    fun getGlobalOverrides(): JSONObject = synchronized(resetLock) {
        val root = prefs.getString(KEY_PAYLOAD, null)?.let(::JSONObject)
        JSONObject().put("initialized", root != null)
            .put("overrides", root?.let(QuickMutePayload::globals) ?: org.json.JSONArray())
    }

    fun changeGlobalOverride(
        action: String,
        durationMs: Long = 15 * QuickMutePayload.MINUTE_MS,
        replacement: JSONObject? = null
    ): JSONObject = synchronized(resetLock) {
        val needsAccess = action in setOf("start", "extend") ||
            (action == "replace" && replacement?.optString("mode") == "block")
        if (needsAccess && !androidx.core.app.NotificationManagerCompat
                .getEnabledListenerPackages(appContext).contains(appContext.packageName)) {
            throw SecurityException("Notification Access is required for Quick Mute")
        }
        val root = prefs.getString(KEY_PAYLOAD, null)?.let(::JSONObject) ?: QuickMutePayload.empty()
        commitPayload(QuickMutePayload.change(root, action, System.currentTimeMillis(), durationMs, replacement))
        try {
            reconcileHeld(NotificationHandlerListenerService.controller, failOnError = true)
        } catch (e: Exception) {
            throw QuickMuteReconciliationException(e)
        }
        getGlobalOverrides()
    }

    private fun cleanupLegacyPhoneSound() = synchronized(resetLock) {
        val alarm = appContext.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val legacyIntent = Intent().setComponent(
            ComponentName(appContext.packageName, LEGACY_PHONE_SOUND_RECEIVER)
        ).setAction(LEGACY_PHONE_SOUND_ACTION)
        val pending = PendingIntent.getBroadcast(
            appContext,
            0,
            legacyIntent,
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
        )
        if (pending != null) {
            alarm.cancel(pending)
            pending.cancel()
        }

        val soundPrefs = appContext.getSharedPreferences(
            LEGACY_PHONE_SOUND_PREFS, Context.MODE_PRIVATE
        )
        if (soundPrefs.all.isNotEmpty()) {
            check(soundPrefs.edit().clear().commit()) {
                "Could not remove obsolete phone sound settings"
            }
        }

        val payload = prefs.getString(KEY_PAYLOAD, null) ?: return@synchronized
        val root = try {
            JSONObject(payload)
        } catch (e: Exception) {
            android.util.Log.e(
                "NativeScheduleStore",
                "Could not inspect legacy phone sound fields; existing payload was preserved",
                e
            )
            return@synchronized
        }
        if (QuickMutePayload.removePhoneSoundFields(root)) {
            check(prefs.edit().putString(KEY_PAYLOAD, root.toString()).commit()) {
                "Could not remove obsolete phone sound fields"
            }
        }
    }

    private fun commitPayload(root: JSONObject) {
        val payload = root.toString()
        check(prefs.edit().putString(KEY_PAYLOAD, payload).commit()) {
            "Could not save notification rules"
        }
        evaluator.parsePayload(payload)
        lastLoadedPayload = payload
        windowCache.clear()
        onGlobalOverridesUpdatedListener?.invoke()
        QuickMuteWidgetProvider.refreshAll(appContext)
    }

    fun reloadIfChanged() {
        val currentPayload = prefs.getString(KEY_PAYLOAD, null)
        if (currentPayload != lastLoadedPayload) {
            evaluator.parsePayload(currentPayload)
            lastLoadedPayload = currentPayload
            windowCache.clear()
        }
    }

    private fun loadFromPreferences() {
        val payload = prefs.getString(KEY_PAYLOAD, null)
        evaluator.parsePayload(payload)
        lastLoadedPayload = payload
    }

    @Synchronized
    private fun migrateLegacyActivityLog() {
        try {
            val raw = prefs.getString(KEY_ACTIVITY_LOG, null) ?: return
            if (raw.isNotBlank()) database.importLegacyEvents(raw)
            prefs.edit().remove(KEY_ACTIVITY_LOG).apply()
        } catch (e: Exception) {
            android.util.Log.e("NativeScheduleStore", "Activity history migration failed; legacy history was retained", e)
        }
    }

    private fun pruneIfDue(force: Boolean = false) {
        try {
            val now = System.currentTimeMillis()
            val last = prefs.getLong(KEY_LAST_PRUNE_MS, 0L)
            if (!force && now - last < PRUNE_INTERVAL_MS) return
            database.pruneOlderThan(now - NotiflowDatabase.RETENTION_MS)
            OverviewWidgets.request(appContext)
            prefs.edit().putLong(KEY_LAST_PRUNE_MS, now).apply()
        } catch (e: Exception) {
            android.util.Log.e("NativeScheduleStore", "Could not prune local activity data", e)
        }
    }

    fun shouldBlockNotification(packageName: String, postTimeMs: Long): Boolean {
        return evaluateAndRecordNotification(
            packageName = packageName,
            postTimeMs = postTimeMs
        ).shouldBlock
    }

    /**
     * Pure in-memory evaluation for the heads-up pop-up fast-path.
     * Performs no SQLite I/O, no PackageManager lookups, and no DigestNotifier scheduling.
     */
    fun evaluateFast(
        packageName: String,
        evaluationTimeMs: Long,
        category: String = "",
        notificationKey: String = "",
        canSnooze: Boolean = false,
        userId: Int = 0,
        title: String = "",
        conversationTitle: String = "",
        subText: String = ""
    ): FastPathDecision {
        reloadIfChanged()
        val snapshot = lastLoadedPayload
        val decision = evaluator.evaluateNotification(
            packageName = packageName,
            postTimeMs = evaluationTimeMs,
            category = category,
            title = title,
            userId = userId,
            conversationTitle = conversationTitle,
            subText = subText
        )
        val heldRelease = if (notificationKey.isNotBlank()) heldKeys[notificationKey] else null
        val isKnownHeld = heldRelease != null &&
            heldRelease + 2 * DigestPlanner.MINUTE_MS >= evaluationTimeMs
        if (!decision.shouldBlock) {
            return FastPathDecision(
                decision = decision,
                isKnownHeld = isKnownHeld,
                payloadSnapshot = snapshot
            )
        }
        val window = silencedWindowFor(packageName, evaluationTimeMs, userId = userId)
        val action = DigestPlanner.holdAction(
            shouldBlock = true,
            canSnooze = canSnooze && notificationKey.isNotBlank(),
            window = window,
            nowMs = evaluationTimeMs
        )
        return if (action is DigestPlanner.HoldAction.Snooze) {
            FastPathDecision(
                decision = decision.copy(snoozeDurationMs = action.durationMs),
                snoozeDurationMs = action.durationMs,
                releaseAtMs = action.releaseAtMs,
                isKnownHeld = isKnownHeld,
                payloadSnapshot = snapshot
            )
        } else {
            FastPathDecision(
                decision = decision,
                isKnownHeld = isKnownHeld,
                payloadSnapshot = snapshot
            )
        }
    }

    /**
     * Persists triage activity, held-notification tracking, snooze-pile eviction, and digest
     * scheduling off the listener binder thread after [evaluateFast] has already hidden the popup.
     */
    fun recordFastPathNotification(
        packageName: String,
        postTimeMs: Long,
        appName: String = "",
        title: String = "",
        message: String = "",
        subText: String = "",
        category: String = "",
        isGroupSummary: Boolean = false,
        notificationKey: String = "",
        conversationKey: String = "",
        evaluationTimeMs: Long = postTimeMs,
        isSelfMessage: Boolean = false,
        fast: FastPathDecision,
        hiddenAction: FastHideOutcome,
        controller: HeldNotificationController? = null,
        userId: Int = 0,
        conversationTitle: String = "",
        senderName: String = "",
        excludeFromActivity: Boolean = false
    ) = synchronized(resetLock) {
        if (fast.resetGeneration != resetGeneration) return@synchronized
        reloadIfChanged()
        var effectiveDecision = fast.decision
        var effectiveHiddenAction = hiddenAction
        var effectiveReleaseAtMs = fast.releaseAtMs
        val payloadChanged = lastLoadedPayload != fast.payloadSnapshot

        // If rules changed while this worker task was queued, re-evaluate an in-flight snooze
        // for both returning originals (held != null) and new posts (held == null) so this
        // notification stays aligned with the latest rules even if reconcileHeld already ran.
        if (payloadChanged &&
            hiddenAction == FastHideOutcome.SNOOZED &&
            notificationKey.isNotBlank()
        ) {
            val nowMs = System.currentTimeMillis()
            val latestDecision = evaluator.evaluateNotification(
                packageName = packageName,
                postTimeMs = nowMs,
                category = category,
                title = title,
                userId = userId,
                conversationTitle = conversationTitle,
                subText = subText
            )
            if (!latestDecision.shouldBlock) {
                controller?.snooze(notificationKey, DigestPlanner.RELEASE_NOW_MS)
                effectiveDecision = latestDecision
                effectiveHiddenAction = FastHideOutcome.NONE
                effectiveReleaseAtMs = null
            } else {
                val latestWindow = silencedWindowFor(packageName, nowMs, userId = userId)
                val latestAction = DigestPlanner.holdAction(
                    shouldBlock = true,
                    canSnooze = true,
                    window = latestWindow,
                    nowMs = nowMs
                )
                when (latestAction) {
                    is DigestPlanner.HoldAction.Snooze -> {
                        if (latestAction.releaseAtMs != fast.releaseAtMs) {
                            if (controller?.snooze(notificationKey, latestAction.durationMs) == true) {
                                effectiveReleaseAtMs = latestAction.releaseAtMs
                            } else {
                                controller?.cancel(notificationKey)
                                effectiveHiddenAction = FastHideOutcome.CANCELLED
                                effectiveReleaseAtMs = null
                            }
                        }
                        effectiveDecision = latestDecision.copy(snoozeDurationMs = latestAction.durationMs)
                    }
                    else -> {
                        controller?.cancel(notificationKey)
                        effectiveDecision = latestDecision
                        effectiveHiddenAction = FastHideOutcome.CANCELLED
                        effectiveReleaseAtMs = null
                    }
                }
            }
        }

        val held = if (notificationKey.isNotBlank()) heldOrNull(notificationKey, evaluationTimeMs) else null
        if (held != null) {
            try {
                if (!effectiveDecision.shouldBlock) {
                    database.finishHeld(held.key, NotiflowDatabase.DELIVERY_RELEASED)
                    heldKeys.remove(held.key)
                    onActivityUpdatedListener?.invoke()
                } else if (effectiveHiddenAction == FastHideOutcome.SNOOZED && effectiveReleaseAtMs != null) {
                    database.updateHeldRelease(held.key, effectiveReleaseAtMs)
                    heldKeys[held.key] = effectiveReleaseAtMs
                } else {
                    database.finishHeld(held.key, NotiflowDatabase.DELIVERY_REMOVED)
                    heldKeys.remove(held.key)
                }
            } catch (_: Exception) {
            }
            return@synchronized
        }

        // If an in-flight snooze was just released because rules unblocked it, let Android's
        // returning post be evaluated and recorded normally rather than double-logging it here.
        if (payloadChanged &&
            hiddenAction == FastHideOutcome.SNOOZED &&
            !effectiveDecision.shouldBlock
        ) {
            return@synchronized
        }

        val hasContent = title.isNotBlank() || message.isNotBlank()
        val eligible = (effectiveDecision.shouldBlock || effectiveDecision.isManagedOrOverridden) &&
            (!isGroupSummary || hasContent) && !isSelfMessage

        var windowId: Long? = null
        if (eligible && !excludeFromActivity) {
            windowId = recordTriageEvent(
                packageName = packageName,
                appName = appName,
                title = title,
                message = message,
                subText = subText,
                category = category,
                postTimeMs = postTimeMs,
                isBlocked = effectiveDecision.shouldBlock,
                reason = effectiveDecision.reason,
                ruleName = effectiveDecision.ruleName,
                timeWindow = effectiveDecision.timeWindow,
                isGroupSummary = isGroupSummary,
                notificationKey = notificationKey,
                conversationKey = conversationKey,
                isHistoryOnly = evaluator.isHistoryOnlyPackage(packageName, userId),
                userId = userId,
                senderName = senderName
            )
        } else if (eligible && excludeFromActivity) {
            recordStatusInsight(packageName, appName, postTimeMs, notificationKey, effectiveDecision.shouldBlock, userId)
        }

        if (effectiveDecision.shouldBlock && effectiveHiddenAction == FastHideOutcome.SNOOZED &&
            notificationKey.isNotBlank() && effectiveReleaseAtMs != null
        ) {
            try {
                val evicted = database.holdNotification(notificationKey, packageName, windowId, effectiveReleaseAtMs, userId)
                heldKeys[notificationKey] = effectiveReleaseAtMs
                cancelEvictedHeld(evicted, controller)
            } catch (_: Exception) {
                // Fall back to cancelling when the hold cannot be stored.
                controller?.cancel(notificationKey)
            }
        }
    }

    /**
     * Adopts a snoozed notification found on reconnect that is not yet in `held_notifications`
     * (e.g., if the process died between fast-path `snooze()` and the async DB write) when its
     * package is currently inside a finite blocked window.
     */
    fun adoptOrphanedSnoozedNotification(
        packageName: String,
        postTimeMs: Long,
        appName: String,
        title: String,
        message: String,
        subText: String,
        category: String,
        isGroupSummary: Boolean,
        notificationKey: String,
        conversationKey: String,
        isSelfMessage: Boolean,
        controller: HeldNotificationController?,
        userId: Int = 0,
        excludeFromActivity: Boolean = false
    ) = synchronized(resetLock) {
        if (notificationKey.isBlank()) return@synchronized
        if (database.getHeld(notificationKey) != null) return@synchronized
        reloadIfChanged()
        val nowMs = System.currentTimeMillis()
        val decision = evaluator.evaluateNotification(
            packageName = packageName,
            postTimeMs = nowMs,
            category = category,
            title = title,
            userId = userId
        )
        if (!decision.shouldBlock) return@synchronized
        val window = silencedWindowFor(packageName, nowMs, userId = userId) ?: return@synchronized
        val action = DigestPlanner.holdAction(
            shouldBlock = true,
            canSnooze = true,
            window = window,
            nowMs = nowMs
        )
        if (action !is DigestPlanner.HoldAction.Snooze) return@synchronized

        val hasContent = title.isNotBlank() || message.isNotBlank()
        val eligible = (!isGroupSummary || hasContent) && !isSelfMessage
        var windowId: Long? = null
        if (eligible && !excludeFromActivity) {
            windowId = recordTriageEvent(
                packageName = packageName,
                appName = appName,
                title = title,
                message = message,
                subText = subText,
                category = category,
                postTimeMs = postTimeMs,
                isBlocked = true,
                reason = decision.reason,
                ruleName = decision.ruleName,
                timeWindow = decision.timeWindow,
                isGroupSummary = isGroupSummary,
                notificationKey = notificationKey,
                conversationKey = conversationKey,
                isHistoryOnly = evaluator.isHistoryOnlyPackage(packageName, userId),
                userId = userId
            )
        } else if (eligible && excludeFromActivity) {
            recordStatusInsight(packageName, appName, postTimeMs, notificationKey, true, userId)
        }
        try {
            val evicted = database.holdNotification(notificationKey, packageName, windowId, action.releaseAtMs, userId)
            heldKeys[notificationKey] = action.releaseAtMs
            cancelEvictedHeld(evicted, controller)
        } catch (_: Exception) {
        }
    }

    fun syncHeldKeysFromDb() = synchronized(resetLock) {
        try {
            val allHeld = database.getAllHeld()
            val fresh = HashMap<String, Long>(allHeld.size)
            for (h in allHeld) fresh[h.key] = h.releaseAtMs
            heldKeys.clear()
            heldKeys.putAll(fresh)
            isHeldKeysLoaded = true
        } catch (_: Exception) {
        }
    }

    fun isKeyHeldInDb(key: String): Boolean {
        return try {
            database.getHeld(key) != null
        } catch (_: Exception) {
            false
        }
    }

    private fun cancelEvictedHeld(evictedKeys: List<String>, controller: HeldNotificationController?) {
        if (evictedKeys.isEmpty()) return
        for (evictedKey in evictedKeys) {
            heldKeys.remove(evictedKey)
            controller?.cancel(evictedKey)
        }
    }

    fun evaluateAndRecordNotification(
        packageName: String,
        postTimeMs: Long,
        appName: String = "",
        title: String = "",
        message: String = "",
        subText: String = "",
        category: String = "",
        isGroupSummary: Boolean = false,
        notificationKey: String = "",
        conversationKey: String = "",
        evaluationTimeMs: Long = postTimeMs,
        canSnooze: Boolean = false,
        isSelfMessage: Boolean = false
    ): NativeEvaluationDecision {
        reloadIfChanged()
        val decision = evaluator.evaluateNotification(
            packageName = packageName,
            postTimeMs = evaluationTimeMs,
            category = category,
            title = title
        )

        val held = if (notificationKey.isNotBlank()) heldOrNull(notificationKey, evaluationTimeMs) else null
        if (held != null) return handleHeldRepost(held, decision, canSnooze, evaluationTimeMs)

        // Record blocked notifications and all managed apps, including paused apps.
        // Skip empty group summary container notifications so we don't duplicate real messages.
        val hasContent = title.isNotBlank() || message.isNotBlank()
        // The user's own replies are re-posted by chat apps; keep blocking them but don't log them.
        val shouldRecord = (decision.shouldBlock || decision.isManagedOrOverridden) &&
            (!isGroupSummary || hasContent) && !isSelfMessage

        var windowId: Long? = null
        if (shouldRecord) {
            windowId = recordTriageEvent(
                packageName = packageName,
                appName = appName,
                title = title,
                message = message,
                subText = subText,
                category = category,
                postTimeMs = postTimeMs,
                isBlocked = decision.shouldBlock,
                reason = decision.reason,
                ruleName = decision.ruleName,
                timeWindow = decision.timeWindow,
                isGroupSummary = isGroupSummary,
                notificationKey = notificationKey,
                conversationKey = conversationKey,
                isHistoryOnly = evaluator.isHistoryOnlyPackage(packageName)
            )
        }

        if (!decision.shouldBlock) return decision
        val window = silencedWindowFor(packageName, evaluationTimeMs)
        val action = DigestPlanner.holdAction(
            shouldBlock = true,
            canSnooze = canSnooze && notificationKey.isNotBlank(),
            window = window,
            nowMs = evaluationTimeMs
        )
        if (action is DigestPlanner.HoldAction.Snooze) {
            try {
                val evicted = database.holdNotification(notificationKey, packageName, windowId, action.releaseAtMs)
                heldKeys[notificationKey] = action.releaseAtMs
                cancelEvictedHeld(evicted, NotificationHandlerListenerService.controller)
                return decision.copy(snoozeDurationMs = action.durationMs)
            } catch (_: Exception) {
                // Fall back to cancelling when the hold cannot be stored.
            }
        }
        return decision
    }

    /** The held row for [key], dropping it when it is long past its release (it never came back). */
    private fun heldOrNull(key: String, nowMs: Long): NotiflowDatabase.HeldNotification? {
        return try {
            val held = database.getHeld(key) ?: return null
            if (held.releaseAtMs + 2 * DigestPlanner.MINUTE_MS < nowMs) {
                database.finishHeld(key, NotiflowDatabase.DELIVERY_REMOVED)
                heldKeys.remove(key)
                null
            } else held
        } catch (_: Exception) {
            null
        }
    }

    /**
     * A snoozed notification came back. If its app is no longer silenced it is let
     * through and not logged again; otherwise it is snoozed to the current window end.
     */
    private fun handleHeldRepost(
        held: NotiflowDatabase.HeldNotification,
        decision: NativeEvaluationDecision,
        canSnooze: Boolean,
        nowMs: Long
    ): NativeEvaluationDecision {
        try {
            if (!decision.shouldBlock) {
                database.finishHeld(held.key, NotiflowDatabase.DELIVERY_RELEASED)
                heldKeys.remove(held.key)
                onActivityUpdatedListener?.invoke()
                return decision.copy(isReturningOriginal = true)
            }
            val window = silencedWindowFor(held.packageName, nowMs, userId = held.userId)
            val action = DigestPlanner.holdAction(true, canSnooze, window, nowMs)
            if (action is DigestPlanner.HoldAction.Snooze) {
                database.updateHeldRelease(held.key, action.releaseAtMs)
                heldKeys[held.key] = action.releaseAtMs
                return decision.copy(snoozeDurationMs = action.durationMs, isReturningOriginal = true)
            }
            database.finishHeld(held.key, NotiflowDatabase.DELIVERY_REMOVED)
            heldKeys.remove(held.key)
        } catch (_: Exception) {
        }
        return decision.copy(isReturningOriginal = true)
    }

    /** Marks a held notification removed by its source app during the window. */
    fun onHeldNotificationRemoved(key: String) {
        try {
            heldKeys.remove(key)
            if (database.getHeld(key) != null) {
                database.finishHeld(key, NotiflowDatabase.DELIVERY_REMOVED)
                onActivityUpdatedListener?.invoke()
            }

        } catch (_: Exception) {
        }
    }

    /** A previously held notification returned with call metadata; leave it visible. */
    fun onHeldNotificationReleased(key: String) {
        try {
            heldKeys.remove(key)
            if (database.getHeld(key) != null) {
                database.finishHeld(key, NotiflowDatabase.DELIVERY_RELEASED)
                onActivityUpdatedListener?.invoke()
            }
        } catch (e: Exception) {
            android.util.Log.w("NativeScheduleStore", "Could not release held call notification", e)
        }
    }

    /**
     * After a restart or listener reconnect: held notifications that Android no longer has
     * (neither snoozed nor showing) are marked removed.
     */
    fun dropLostHeld(presentKeys: Set<String>) {
        try {
            for (held in database.getAllHeld()) {
                if (held.key !in presentKeys) {
                    database.finishHeld(held.key, NotiflowDatabase.DELIVERY_REMOVED)
                    heldKeys.remove(held.key)
                }
            }
        } catch (_: Exception) {
        }
    }

    /**
     * Applies the saved rules to running windows and snoozed notifications (spec 3.4):
     * a changed end time re-snoozes, a finished/deleted/disabled rule releases now, and a
     * switch to permanent mute cancels. Uses its own evaluator so it can run off the main thread.
     */
    fun reconcileHeld(controller: HeldNotificationController?, failOnError: Boolean = false) = synchronized(resetLock) {
        try {
            val now = System.currentTimeMillis()
            val eval = NativeScheduleEvaluator().apply { parsePayload(prefs.getString(KEY_PAYLOAD, null)) }
            val windows = HashMap<Pair<String, Int>, Pair<Long, Long>?>()
            val blocked = HashMap<Pair<String, Int>, Boolean>()
            fun windowFor(pkg: String, userId: Int) = windows.getOrPut(pkg to userId) {
                eval.findSilencedWindow(pkg, now, userId = userId)
            }
            fun blockedFor(pkg: String, userId: Int) = blocked.getOrPut(pkg to userId) {
                eval.evaluateNotification(pkg, now, userId = userId).shouldBlock
            }

            var changed = false
            val currentMinute = now - Math.floorMod(now, DigestPlanner.MINUTE_MS)
            for (w in database.getOpenWindows(now)) {
                val current = windowFor(w.packageName, w.userId)
                if (current == null) {
                    database.updateWindowEnd(w.id, maxOf(w.startMs, currentMinute - DigestPlanner.MINUTE_MS))
                    changed = true
                } else if (current.second != w.endMs && current.first <= w.endMs + DigestPlanner.MINUTE_MS) {
                    database.updateWindowEnd(w.id, current.second)
                    changed = true
                }
            }

            for (held in database.getAllHeld()) {
                val action = DigestPlanner.reconcileHeld(
                    held.releaseAtMs, blockedFor(held.packageName, held.userId),
                    windowFor(held.packageName, held.userId), now
                )
                when (action) {
                    is DigestPlanner.HeldAction.Resnooze ->
                        if (controller?.snooze(held.key, action.durationMs) == true) {
                            database.updateHeldRelease(held.key, action.releaseAtMs)
                            heldKeys[held.key] = action.releaseAtMs
                        } else if (failOnError) {
                            error("Could not extend a held notification")
                        }
                    DigestPlanner.HeldAction.Release -> {
                        val released = controller?.snooze(held.key, DigestPlanner.RELEASE_NOW_MS) == true
                        if (failOnError) check(released) { "Could not release a held notification" }
                    }
                    DigestPlanner.HeldAction.Cancel ->
                        if (controller?.cancel(held.key) == true) {
                            database.finishHeld(held.key, NotiflowDatabase.DELIVERY_REMOVED)
                            heldKeys.remove(held.key)
                        } else if (failOnError) {
                            error("Could not cancel a held notification")
                        }
                    DigestPlanner.HeldAction.Keep -> Unit
                }
            }
            windowCache.clear()
            invalidateWindowCaches()
            DigestNotifier.reschedule(appContext)
            if (changed) onActivityUpdatedListener?.invoke()
        } catch (e: Exception) {
            android.util.Log.w("NativeScheduleStore", "Could not apply rule changes to held notifications", e)
            if (failOnError) throw e
        }
    }

    private fun silencedWindowFor(packageName: String, timeMs: Long, userId: Int = 0): Pair<Long, Long>? {
        val cacheKey = appKeyFor(packageName, userId)
        val tz = java.util.TimeZone.getDefault()
        val timeZoneId = tz.id
        val offsetMs = tz.getOffset(timeMs)
        val currentClockGen = clockGeneration
        windowCache[cacheKey]?.let { cached ->
            if (cached.clockGen == currentClockGen &&
                cached.timeZoneId == timeZoneId &&
                cached.offsetMs == offsetMs &&
                timeMs >= cached.validFromMs &&
                timeMs < cached.validUntilMs
            ) {
                return if (cached.startMs != null && cached.endMs != null) {
                    cached.startMs to cached.endMs
                } else {
                    null
                }
            }
        }
        val window = evaluator.findSilencedWindow(packageName, timeMs, userId = userId)
        if (window != null) {
            windowCache[cacheKey] = CachedWindow(
                startMs = window.first,
                endMs = window.second,
                validFromMs = window.first,
                validUntilMs = window.second + 60_000L,
                timeZoneId = timeZoneId,
                offsetMs = offsetMs,
                clockGen = currentClockGen
            )
        } else if (evaluator.isScheduleBlocked24x7(packageName, userId) &&
            !evaluator.hasAnyAllowOverrideFor(packageName, userId)
        ) {
            windowCache[cacheKey] = CachedWindow(
                startMs = null,
                endMs = null,
                validFromMs = Long.MIN_VALUE,
                validUntilMs = Long.MAX_VALUE,
                timeZoneId = timeZoneId,
                offsetMs = offsetMs,
                clockGen = currentClockGen
            )
        }
        return window
    }

    @Synchronized
    private fun recordStatusInsight(
        packageName: String,
        appName: String,
        postTimeMs: Long,
        notificationKey: String,
        isBlocked: Boolean,
        userId: Int
    ) {
        val displayName = if (userId != 0 && appName.isNotBlank() && appName != packageName &&
            !appName.endsWith("(Dual)", ignoreCase = true)) "$appName (Dual)" else appName
        try {
            database.recordInsightOnly(
                NotiflowDatabase.EventInput(
                    packageName, displayName, "", "", "", "", postTimeMs,
                    notificationKey, "", isBlocked, "", null, null, false, userId = userId
                )
            )
        } catch (e: Exception) {
            android.util.Log.e("NativeScheduleStore", "Could not record notification Insights", e)
        }
    }

    @Synchronized
    fun recordTriageEvent(
        packageName: String,
        postTimeMs: Long,
        isBlocked: Boolean,
        appName: String = "",
        title: String = "",
        message: String = "",
        subText: String = "",
        category: String = "",
        reason: String? = null,
        ruleName: String? = null,
        timeWindow: String? = null,
        isGroupSummary: Boolean = false,
        notificationKey: String = "",
        conversationKey: String = "",
        isHistoryOnly: Boolean = false,
        userId: Int = 0,
        senderName: String = ""
    ): Long? {
        return try {
            val displayName = if (userId != 0 && appName.isNotBlank() && appName != packageName &&
                !appName.endsWith("(Dual)", ignoreCase = true)) "$appName (Dual)" else appName
            val effectiveReason = reason ?: if (isBlocked) "Silenced by schedule rule" else "Allowed by schedule window"
            val windowId = if (isBlocked) {
                silencedWindowFor(packageName, postTimeMs, userId = userId)?.let { (start, end) ->
                    database.upsertWindow(packageName, displayName, ruleName, start, end, userId)
                }
            } else null

            val recorded = database.recordEvent(
                NotiflowDatabase.EventInput(
                    packageName = packageName,
                    appName = displayName,
                    title = title,
                    message = message,
                    subText = subText,
                    category = category,
                    postTimeMs = postTimeMs,
                    notificationKey = notificationKey,
                    conversationKey = conversationKey,
                    isBlocked = isBlocked,
                    reason = effectiveReason,
                    ruleName = ruleName,
                    timeWindow = timeWindow,
                    isGroupSummary = isGroupSummary,
                    isHistoryOnly = isHistoryOnly,
                    userId = userId,
                    senderName = senderName
                ),
                windowId,
                DEDUP_WINDOW_MS
            )
            pruneIfDue()
            if (recorded) notifyActivityUpdated(appContext)
            windowId
        } catch (e: Exception) {
            android.util.Log.e("NativeScheduleStore", "Could not record notification activity and Insights", e)
            null
        }
    }

    fun getActivityLogJson(): String =
        database.getEventsJson(System.currentTimeMillis() - NotiflowDatabase.RETENTION_MS)

    fun getDashboardMetrics(): NotiflowDatabase.DashboardMetrics =
        database.getDashboardMetrics(System.currentTimeMillis() - NotiflowDatabase.RETENTION_MS)

    fun getDigestJson(): String {
        return database.getDigestJson(System.currentTimeMillis())
    }

    fun markDigestReviewed(windowId: Long, events: List<NotiflowDatabase.DigestEventVersion>) {
        database.markDigestEventsReviewed(windowId, events)
        notifyActivityUpdated(appContext)
        DigestNotifier.onReviewed(appContext)
    }

    fun deleteActivityEvents(ids: List<Long>) = afterDelete {
        PendingIntentCache.removeByKeys(database.deleteEvents(ids))
    }

    class ActivityReconciliationException(
        val deletion: NotiflowDatabase.ActivityDeletionResult,
        cause: Exception
    ) : Exception("Activity was deleted but notification reconciliation failed", cause)

    fun deleteActivityEventVersions(
        events: List<NotiflowDatabase.ActivityEventVersion>
    ): NotiflowDatabase.ActivityDeletionResult {
        val deletion = database.deleteActivityEventVersions(events)
        try {
            PendingIntentCache.removeByKeys(deletion.removedKeys)
            if (deletion.deletedIds.isNotEmpty()) notifyActivityUpdated(appContext)
            if (database.getShownUnreviewedWindows().isEmpty()) {
                NotificationManagerCompat.from(appContext).cancel(DigestNotifier.NOTIFICATION_ID)
            }
        } catch (e: Exception) {
            throw ActivityReconciliationException(deletion, e)
        }
        return deletion
    }

    fun deleteHistoryForApp(packageName: String, userId: Int = 0) {
        val removedKeys = database.deleteHistoryForApp(packageName, userId)
        PendingIntentCache.removeByKeys(removedKeys)
        DigestNotifier.onReviewed(appContext)
        notifyActivityUpdated(appContext)
    }

    fun deleteDigestWindows(ids: List<Long>) = afterDelete {
        PendingIntentCache.removeByKeys(database.deleteWindowEvents(ids))
    }

    private fun afterDelete(delete: () -> Unit) {
        try {
            delete()
            // Drops the end-of-rule notification if nothing it listed is left.
            DigestNotifier.onReviewed(appContext)
        } catch (_: Exception) {
        }
        notifyActivityUpdated(appContext)
    }

    fun clearActivityLog() {
        try {
            database.clearAll()
        } catch (_: Exception) {
        }
        PendingIntentCache.clear()
        prefs.edit().remove(KEY_ACTIVITY_LOG).apply()
        windowCache.clear()
        notifyActivityUpdated(appContext)
    }

    fun resetAllData(controller: HeldNotificationController?) = synchronized(resetLock) {
        resetGeneration++
        cleanupLegacyPhoneSound()
        val held = database.getAllHeld()
        val heldKeysToRelease = held.map { it.key }.toSet() + pendingHeldKeys.keys
        check(heldKeysToRelease.isEmpty() || controller != null) {
            "Notification access is needed to release held notifications"
        }
        val emptyPayload = """{"managedApps":[],"schedules":[],"overrides":[],"globalVips":[],"unmanagedAppsUntouched":true,"vipEmergencyBypass":true}"""
        check(prefs.edit().putString(KEY_PAYLOAD, emptyPayload)
            .remove(KEY_ACTIVITY_LOG).remove(KEY_LAST_PRUNE_MS).commit()) {
            "Could not reset native schedule settings"
        }
        evaluator.parsePayload(emptyPayload)
        lastLoadedPayload = emptyPayload
        onGlobalOverridesUpdatedListener?.invoke()
        QuickMuteWidgetProvider.refreshAll(appContext)

        for (key in heldKeysToRelease) {
            check(controller!!.snooze(key, DigestPlanner.RELEASE_NOW_MS)) {
                "Could not release a held notification"
            }
        }
        database.resetAllData()
        heldKeys.clear()
        pendingHeldKeys.clear()
        PendingIntentCache.clear()
        DualAppDetector.reset(appContext)
        windowCache.clear()
        invalidateWindowCaches()
        DigestNotifier.reset(appContext)
    }
}

internal class QuickMuteReconciliationException(cause: Throwable) :
    IllegalStateException(
        "Quick Mute was saved, but held notifications could not be updated. Open Notiflow and retry.",
        cause
    )
