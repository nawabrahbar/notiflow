package com.notificationhandler.notification_handler

import android.content.Context
import android.content.pm.LauncherApps
import android.os.Build
import android.os.Process
import android.os.UserHandle
import android.os.UserManager
import org.json.JSONArray
import org.json.JSONObject

/**
 * Detects and persists cloned / dual-profile applications (e.g., Xiaomi Dual Apps,
 * Samsung Dual Messenger, work/clone profiles) without reflection.
 */
object DualAppDetector {
    private const val PREFS_NAME = "notiflow_dual_apps"
    private const val KEY_DETECTED_CLONES = "detected_clones_json"
    private const val KEY_DISMISSED_PROMPTS = "dismissed_prompt_keys"
    private const val FALLBACK_DISPLAY_NAME = "App name unavailable"

    private val USER_HANDLE_REGEX = Regex("""UserHandle\{(-?\d+)\}""")

    data class DetectedClone(
        val packageName: String,
        val userId: Int,
        val displayName: String,
        val detectedAtMs: Long,
    ) {
        val appKey: String get() = "$packageName#$userId"
    }

    /**
     * Extracts the integer Android user ID from [user] without reflection.
     *
     * Returns `0` when [user] is null or matches the current process user handle.
     * Otherwise parses `UserHandle{N}` from [UserHandle.toString] with a safe
     * fallback to [UserHandle.hashCode].
     */
    fun extractUserId(user: UserHandle?): Int {
        if (user == null || user == Process.myUserHandle()) {
            return 0
        }
        val parsed = USER_HANDLE_REGEX.find(user.toString())
            ?.groupValues
            ?.getOrNull(1)
            ?.toIntOrNull()
        return parsed ?: user.hashCode()
    }

    /**
     * Discovers installed apps in secondary profiles using [LauncherApps].
     * Wrapped in try/catch so OEM restrictions never crash the app.
     */
    fun discoverProfileClones(context: Context): List<DetectedClone> {
        return try {
            val launcherApps =
                context.getSystemService(Context.LAUNCHER_APPS_SERVICE) as? LauncherApps
                    ?: return emptyList()
            val myProfile = Process.myUserHandle()
            val profiles: List<UserHandle> = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                launcherApps.profiles.orEmpty()
            } else {
                val userManager =
                    context.getSystemService(Context.USER_SERVICE) as? UserManager
                userManager?.userProfiles.orEmpty()
            }

            val now = System.currentTimeMillis()
            val discovered = LinkedHashMap<String, DetectedClone>()

            for (profile in profiles) {
                if (profile == myProfile) continue
                val userId = extractUserId(profile)
                if (userId == 0) continue

                val activities = try {
                    launcherApps.getActivityList(null, profile).orEmpty()
                } catch (_: Throwable) {
                    emptyList()
                }

                for (activity in activities) {
                    val pkg = activity.applicationInfo?.packageName
                        ?: activity.componentName?.packageName
                        ?: continue
                    if (pkg.isBlank() || pkg == context.packageName) continue

                    val rawLabel = activity.label?.toString()?.trim().orEmpty()
                    val displayName = formatDualDisplayName(rawLabel)
                    val clone = DetectedClone(
                        packageName = pkg,
                        userId = userId,
                        displayName = displayName,
                        detectedAtMs = now,
                    )
                    if (!discovered.containsKey(clone.appKey)) {
                        discovered[clone.appKey] = clone
                    }
                }
            }

            discovered.values.toList()
        } catch (_: Throwable) {
            emptyList()
        }
    }

    /**
     * Persists a detected non-zero profile clone in SharedPreferences.
     */
    @Synchronized
    fun recordDetectedClone(
        context: Context,
        packageName: String,
        userId: Int,
        displayName: String,
    ) {
        if (userId == 0 || packageName.isBlank()) return
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val existing = readPersistedClones(prefs)
        val key = "$packageName#$userId"
        val normalizedName = formatDualDisplayName(displayName)
        val previous = existing[key]
        val updated = DetectedClone(
            packageName = packageName,
            userId = userId,
            displayName = if (normalizedName != FALLBACK_DISPLAY_NAME || previous == null) {
                normalizedName
            } else {
                previous.displayName
            },
            detectedAtMs = previous?.detectedAtMs ?: System.currentTimeMillis(),
        )
        existing[key] = updated
        prefs.edit()
            .putString(KEY_DETECTED_CLONES, encodeClonesJson(existing.values))
            .apply()
    }

    /**
     * Merges profile-discovered clones with persisted clones and returns a JSON array.
     */
    @Synchronized
    fun getDetectedClonesJson(context: Context): String {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val merged = LinkedHashMap<String, DetectedClone>()

        for (clone in discoverProfileClones(context)) {
            merged[clone.appKey] = clone
        }
        for ((key, persisted) in readPersistedClones(prefs)) {
            val current = merged[key]
            if (current == null) {
                merged[key] = persisted
            } else {
                merged[key] = current.copy(
                    displayName = if (current.displayName != FALLBACK_DISPLAY_NAME) {
                        current.displayName
                    } else {
                        persisted.displayName
                    },
                    detectedAtMs = persisted.detectedAtMs,
                )
            }
        }

        val dismissed = prefs.getStringSet(KEY_DISMISSED_PROMPTS, emptySet()).orEmpty()
        return encodeClonesJson(merged.values.filter { it.appKey !in dismissed })
    }

    /**
     * Marks a clone prompt (`<packageName>#<userId>`) as dismissed so the user
     * is not repeatedly prompted for the same cloned app.
     */
    @Synchronized
    fun dismissClonePrompt(context: Context, appKey: String) {
        if (appKey.isBlank()) return
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val dismissed = HashSet(prefs.getStringSet(KEY_DISMISSED_PROMPTS, emptySet()).orEmpty())
        dismissed.add(appKey)
        prefs.edit().putStringSet(KEY_DISMISSED_PROMPTS, dismissed).apply()
    }

    /**
     * Returns whether the clone prompt for [appKey] was previously dismissed.
     */
    @Synchronized
    fun isClonePromptDismissed(context: Context, appKey: String): Boolean {
        if (appKey.isBlank()) return false
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return prefs.getStringSet(KEY_DISMISSED_PROMPTS, emptySet())
            ?.contains(appKey) == true
    }

    /**
     * Clears all persisted dual-app detection and prompt-dismissal state.
     * Uses synchronous [android.content.SharedPreferences.Editor.commit] for Reset All.
     */
    @Synchronized
    fun reset(context: Context) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().clear().commit()
    }

    private fun formatDualDisplayName(rawName: String): String {
        val trimmed = rawName.trim()
        if (trimmed.isEmpty()) return FALLBACK_DISPLAY_NAME
        return if (trimmed.endsWith("(Dual)", ignoreCase = true)) {
            trimmed
        } else {
            "$trimmed (Dual)"
        }
    }

    private fun readPersistedClones(
        prefs: android.content.SharedPreferences,
    ): LinkedHashMap<String, DetectedClone> {
        val result = LinkedHashMap<String, DetectedClone>()
        val raw = prefs.getString(KEY_DETECTED_CLONES, null) ?: return result
        try {
            val array = JSONArray(raw)
            for (i in 0 until array.length()) {
                val obj = array.optJSONObject(i) ?: continue
                val pkg = obj.optString("packageName", "").trim()
                val userId = obj.optInt("userId", 0)
                if (pkg.isEmpty() || userId == 0) continue
                val displayName = obj.optString("displayName", "").trim()
                    .ifEmpty { FALLBACK_DISPLAY_NAME }
                val detectedAtMs = obj.optLong("detectedAt", 0L)
                    .takeIf { it > 0L } ?: System.currentTimeMillis()
                val clone = DetectedClone(
                    packageName = pkg,
                    userId = userId,
                    displayName = displayName,
                    detectedAtMs = detectedAtMs,
                )
                result[clone.appKey] = clone
            }
        } catch (_: Throwable) {
            // Ignore malformed persisted entries.
        }
        return result
    }

    private fun encodeClonesJson(clones: Collection<DetectedClone>): String {
        val array = JSONArray()
        for (clone in clones) {
            val obj = JSONObject()
            obj.put("packageName", clone.packageName)
            obj.put("userId", clone.userId)
            obj.put("displayName", clone.displayName)
            obj.put("detectedAt", clone.detectedAtMs)
            obj.put("appKey", clone.appKey)
            array.put(obj)
        }
        return array.toString()
    }
}
