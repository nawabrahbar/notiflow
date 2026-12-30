package com.notificationhandler.notification_handler

import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar
import java.util.SortedSet
import java.util.TimeZone

internal data class WidgetScheduleSnapshot(
    val muted: List<WidgetScheduleApp>,
    val nextChange: WidgetChange?,
    val refreshAtMs: Long?
)

internal data class WidgetScheduleApp(val packageName: String, val name: String, val endMs: Long?)

internal data class WidgetChange(val name: String, val atMs: Long, val willMute: Boolean)

internal data class WidgetCachedEvaluation(
    val activeMuteEndMs: Long?,
    val schedule: WidgetScheduleSnapshot?
)

/**
 * Reuses overview widget schedule evaluations across routine count updates
 * until the next schedule/mute boundary or a payload, reset, access, clock, or
 * time-zone change.
 */
internal class WidgetScheduleCache {
    private data class Entry(
        val rawPayload: String?,
        val generation: Int,
        val access: Boolean,
        val zoneId: String,
        val zoneOffsetMs: Int,
        val evaluatedAtMs: Long,
        val validUntilMs: Long?,
        val evaluation: WidgetCachedEvaluation
    )

    private var cached: Entry? = null
    internal var evaluationCount: Int = 0
        private set

    @Synchronized
    fun getOrEvaluate(
        rawPayload: String?,
        generation: Int,
        access: Boolean,
        nowMs: Long,
        zone: TimeZone = TimeZone.getDefault(),
        evaluator: (JSONObject, Long) -> WidgetScheduleSnapshot = WidgetSchedule::evaluate
    ): WidgetCachedEvaluation {
        val offsetMs = zone.getOffset(nowMs)
        val entry = cached
        if (entry != null &&
            entry.rawPayload == rawPayload &&
            entry.generation == generation &&
            entry.access == access &&
            entry.zoneId == zone.id &&
            entry.zoneOffsetMs == offsetMs &&
            nowMs >= entry.evaluatedAtMs &&
            (entry.validUntilMs == null || nowMs < entry.validUntilMs)
        ) {
            return entry.evaluation
        }
        val root = rawPayload?.let(::JSONObject) ?: QuickMutePayload.empty()
        val activeMuteEndMs = QuickMutePayload.activeMute(root, nowMs)?.let {
            QuickMutePayload.timestamp(it, "endMs", "endDateTime")
        }
        val schedule = if (access) evaluator(root, nowMs) else null
        evaluationCount++
        val result = WidgetCachedEvaluation(activeMuteEndMs, schedule)
        val validUntilMs = listOfNotNull(schedule?.refreshAtMs, activeMuteEndMs).minOrNull()
        cached = Entry(
            rawPayload = rawPayload,
            generation = generation,
            access = access,
            zoneId = zone.id,
            zoneOffsetMs = offsetMs,
            evaluatedAtMs = nowMs,
            validUntilMs = validUntilMs,
            evaluation = result
        )
        return result
    }

    @Synchronized
    fun invalidate() {
        cached = null
    }
}

internal object WidgetSchedule {
    private const val DAY_MINUTES = 24 * 60
    private const val WEEK_MINUTES = 7 * DAY_MINUTES
    private const val WEEK_MS = WEEK_MINUTES * QuickMutePayload.MINUTE_MS

    fun evaluate(payload: JSONObject, nowMs: Long): WidgetScheduleSnapshot {
        val apps = payload.optJSONArray("managedApps") ?: JSONArray()
        val names = mutableMapOf<String, String>()
        val profiles = JSONArray()
        // Keep icon data and sender-specific exceptions out of this app-level evaluation.
        val fields = arrayOf("id", "packageName", "userId", "enabled", "isHistoryOnly")
        for (i in 0 until apps.length()) {
            val app = apps.getJSONObject(i)
            profiles.put(JSONObject(app, fields))
            val label = (app.opt("displayName") as? String)?.trim()
            names[app.getString("id")] = label?.takeIf {
                it.isNotEmpty() && !it.contains(app.getString("packageName"), ignoreCase = true)
            } ?: "App name unavailable"
        }
        val schedule = JSONObject(payload, arrayOf("schedules", "overrides")).put("managedApps", profiles)
        val evaluator = NativeScheduleEvaluator().apply { parsePayload(schedule.toString()) }
        check(evaluator.cachedApps.size == profiles.length() &&
            evaluator.cachedRules.size == (schedule.optJSONArray("schedules")?.length() ?: 0)) {
            "Incomplete widget schedule"
        }
        val rules = evaluator.cachedRules.filter { it.enabled }.groupBy { it.appId }
        val overrides = evaluator.cachedOverrides
        val global = overrides["global_mute"] ?: overrides["global_allow"] ?: overrides["global"]
        val zone = TimeZone.getDefault()
        val muted = mutableListOf<WidgetScheduleApp>()
        var next: WidgetChange? = null
        val ordered = evaluator.cachedApps.values.filter { it.enabled }.sortedWith(
            compareBy<NativeManagedApp> { names.getValue(it.id).lowercase() }.thenBy { it.appKey }
        )
        for (app in ordered) {
            val name = names.getValue(app.id)
            fun blocked(atMs: Long) = evaluator.shouldBlockNotification(
                app.packageName, atMs, userId = app.userId
            )

            val blockedNow = blocked(nowMs)
            val candidates = boundaries(
                nowMs, zone, if (app.isHistoryOnly) emptyList() else rules[app.id].orEmpty(),
                listOfNotNull(global, overrides[app.id] ?: overrides[app.appKey])
            )
            val change = candidates.firstOrNull { blocked(it) != blockedNow }
            if (blockedNow) muted.add(WidgetScheduleApp(app.packageName, name, change))
            if (change != null && (next == null || change < next.atMs)) {
                next = WidgetChange(name, change, !blockedNow)
            }
        }
        // A scheduled Quick Mute can start even if it doesn't change any managed app's state.
        val start = global?.startMs?.takeIf { it > nowMs && global.mode == "block" }
        val refresh = listOfNotNull(next?.atMs, start).minOrNull()
        return WidgetScheduleSnapshot(muted.sortedBy { it.endMs ?: Long.MAX_VALUE }, next, refresh)
    }

    private fun boundaries(
        nowMs: Long,
        zone: TimeZone,
        rules: List<NativeScheduleRule>,
        overrides: List<NativeOverride>
    ): SortedSet<Long> {
        val times = sortedSetOf<Long>()
        for (override in overrides) {
            if (override.startMs > nowMs) times.add(override.startMs)
            if (override.endMs > nowMs) times.add(override.endMs)
        }
        if (rules.isEmpty()) return times

        // One weekly cycle suffices between overrides. Restart after even a very long override.
        for (anchor in listOf(nowMs) + overrides.map { it.endMs }.filter { it > nowMs }) {
            if (overrides.none { anchor >= it.startMs && anchor < it.endMs }) {
                addWeek(times, anchor, zone, rules)
            }
        }
        return times
    }

    private fun addWeek(
        times: MutableSet<Long>,
        fromMs: Long,
        zone: TimeZone,
        rules: List<NativeScheduleRule>
    ) {
        val local = Calendar.getInstance(zone).apply { timeInMillis = fromMs }
        val daysSinceMonday = (local.get(Calendar.DAY_OF_WEEK) + 5) % 7
        val elapsedMinutes = daysSinceMonday * DAY_MINUTES +
            local.get(Calendar.HOUR_OF_DAY) * 60 + local.get(Calendar.MINUTE)
        val monday = fromMs - elapsedMinutes * QuickMutePayload.MINUTE_MS -
            local.get(Calendar.SECOND) * 1000L - local.get(Calendar.MILLISECOND)
        val shift = offsetChange(zone, fromMs)
        fun add(minute: Int) {
            val at = monday + (minute % WEEK_MINUTES) * QuickMutePayload.MINUTE_MS
            val upcoming = if (at > fromMs) at else at + WEEK_MS
            if (shift == null || upcoming < shift) times.add(upcoming)
        }
        for (rule in rules) {
            val allDay = rule.mode == "allDayAllow" || rule.mode == "allDayBlock"
            if (allDay && rule.daysOfWeek.size == 7) continue
            for (day in rule.daysOfWeek) {
                val start = (day - 1) * DAY_MINUTES
                if (allDay) {
                    add(start)
                    add(start + DAY_MINUTES)
                } else {
                    add(start + rule.startTime.totalMinutes)
                    // The evaluator includes the entire final minute, unlike override endMs.
                    val endDay = if (rule.isOvernight) start + DAY_MINUTES else start
                    add(endDay + rule.endTime.totalMinutes + 1)
                }
            }
        }
        // A clock jump can itself change the decision or skip a whole weekly window.
        if (shift != null) {
            times.add(shift)
            addWeek(times, shift, zone, rules)
        }
    }

    private fun offsetChange(zone: TimeZone, fromMs: Long): Long? {
        val offset = zone.getOffset(fromMs)
        var low = fromMs
        var high = fromMs + WEEK_MS
        if (zone.getOffset(high) == offset) return null
        while (high - low > 1) {
            val mid = low + (high - low) / 2
            if (zone.getOffset(mid) == offset) low = mid else high = mid
        }
        return high
    }
}
