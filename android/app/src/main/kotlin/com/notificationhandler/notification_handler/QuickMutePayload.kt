package com.notificationhandler.notification_handler

import org.json.JSONArray
import org.json.JSONObject
import java.text.ParsePosition
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

/** Global overrides live in the existing native schedule payload, never a widget copy. */
internal object QuickMutePayload {
    val globalKeys = setOf("global", "global_mute", "global_allow")
    const val MINUTE_MS = 60_000L

    fun empty(): JSONObject = JSONObject()
        .put("managedApps", JSONArray()).put("schedules", JSONArray())
        .put("overrides", JSONArray()).put("unmanagedAppsUntouched", true)
        .put("vipEmergencyBypass", true)

    fun globals(root: JSONObject): JSONArray = JSONArray().apply {
        val overrides = root.getJSONArray("overrides")
        for (i in 0 until overrides.length()) {
            val item = overrides.getJSONObject(i)
            if (item.getString("appId") in globalKeys) put(item)
        }
    }

    fun merge(current: JSONObject?, incoming: JSONObject): JSONObject {
        incoming.getJSONArray("managedApps")
        incoming.getJSONArray("schedules")
        val overrides = incoming.getJSONArray("overrides")
        removePhoneSoundFields(incoming)
        current?.let(::removePhoneSoundFields)
        if (current == null) return incoming
        val merged = JSONArray()
        for (i in 0 until overrides.length()) {
            val item = overrides.getJSONObject(i)
            if (item.getString("appId") !in globalKeys) merged.put(item)
        }
        val global = globals(current)
        for (i in 0 until global.length()) merged.put(global.getJSONObject(i))
        return incoming.put("overrides", merged)
    }

    fun removePhoneSoundFields(root: JSONObject): Boolean {
        var changed = root.has("phoneSoundArmed")
        root.remove("phoneSoundArmed")
        for (key in listOf("schedules", "overrides")) {
            val entries = root.optJSONArray(key) ?: continue
            for (i in 0 until entries.length()) {
                val entry = entries.optJSONObject(i) ?: continue
                if (entry.has("silencePhone")) {
                    entry.remove("silencePhone")
                    changed = true
                }
            }
        }
        return changed
    }

    fun activeMute(root: JSONObject, nowMs: Long): JSONObject? {
        val entries = globals(root)
        val byKey = mutableMapOf<String, JSONObject>()
        for (i in 0 until entries.length()) {
            val item = entries.getJSONObject(i)
            byKey[item.getString("appId")] = item
        }
        val effective = byKey["global_mute"] ?: byKey["global_allow"] ?: byKey["global"]
            ?: return null
        return effective.takeIf {
            it.getString("mode") == "block" &&
                timestamp(it, "startMs", "startDateTime") <= nowMs &&
                timestamp(it, "endMs", "endDateTime") > nowMs
        }
    }

    fun change(
        root: JSONObject,
        action: String,
        nowMs: Long,
        durationMs: Long = 15 * MINUTE_MS,
        replacement: JSONObject? = null
    ): JSONObject {
        val value = when (action) {
            "end" -> null
            "replace" -> {
                require(replacement != null && replacement.getString("appId") in globalKeys)
                require(replacement.getString("mode") in setOf("allow", "block"))
                require(timestamp(replacement, "endMs", "endDateTime") >
                    timestamp(replacement, "startMs", "startDateTime"))
                replacement
            }
            "start", "extend" -> {
                require(durationMs > 0) { "A positive mute duration is required" }
                val current = if (action == "extend") activeMute(root, nowMs) else null
                val start = current?.let { timestamp(it, "startMs", "startDateTime") } ?: nowMs
                val end = Math.addExact(
                    current?.let { timestamp(it, "endMs", "endDateTime") } ?: nowMs, durationMs
                )
                JSONObject().put("id", current?.getString("id") ?: "override_$nowMs")
                    .put("appId", "global_mute").put("mode", "block")
                    .put("startMs", start).put("endMs", end)
                    .put("startDateTime", iso(start)).put("endDateTime", iso(end))
                    .put("createdAt", current?.optString("createdAt")?.takeIf { it.isNotBlank() }
                        ?: iso(nowMs))
            }
            else -> throw IllegalArgumentException("Unsupported Quick Mute action")
        }
        val overrides = root.getJSONArray("overrides")
        val updated = JSONArray()
        for (i in 0 until overrides.length()) {
            val item = overrides.getJSONObject(i)
            if (item.getString("appId") !in globalKeys) updated.put(item)
        }
        if (value != null) updated.put(value)
        removePhoneSoundFields(root)
        return root.put("overrides", updated)
    }

    fun timestamp(item: JSONObject, epochKey: String, isoKey: String): Long {
        if (item.has(epochKey)) return item.getLong(epochKey)
        val raw = item.getString(isoKey)
        val fractional = raw.contains('.')
        val zoned = Regex("(Z|[+-]\\d{2}:?\\d{2})$").containsMatchIn(raw)
        val normalized = raw.replace(Regex("\\.(\\d{1,9})")) {
            "." + it.groupValues[1].take(3).padEnd(3, '0')
        }.replace(Regex("Z$"), "+0000")
            .replace(Regex("([+-]\\d{2}):(\\d{2})$"), "$1$2")
        val pattern = "yyyy-MM-dd'T'HH:mm:ss" +
            (if (fractional) ".SSS" else "") + (if (zoned) "Z" else "")
        val position = ParsePosition(0)
        val parsed = SimpleDateFormat(pattern, Locale.US).apply {
            isLenient = false
        }.parse(normalized, position)
        require(parsed != null && position.index == normalized.length) {
            "Invalid override timestamp"
        }
        return parsed.time
    }

    private fun iso(timeMs: Long): String =
        SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US).apply {
            timeZone = TimeZone.getTimeZone("UTC")
        }.format(Date(timeMs))
}
