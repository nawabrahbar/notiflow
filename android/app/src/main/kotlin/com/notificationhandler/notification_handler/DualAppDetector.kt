package com.notificationhandler.notification_handler

import android.content.Context
import android.content.pm.LauncherApps
import android.content.pm.PackageManager
import android.os.Build
import android.os.Process
import android.os.UserHandle
import android.os.UserManager
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject

/**
 * Detects and persists cloned / dual-profile applications (e.g., Xiaomi Dual Apps,
 * Samsung Dual Messenger, work/clone profiles) without reflection.
 */
object DualAppDetector {
    private const val TAG = "DualAppDetector"
    private const val PREFS_NAME = "notiflow_dual_apps"
    private const val KEY_DETECTED_CLONES = "detected_clones_json"
    private const val KEY_DISMISSED_PROMPTS = "dismissed_prompt_keys"
    private const val KEY_PROMPT_COUNTS = "prompt_counts_json"
    private const val MAX_PROMPT_COUNT = 3
    private const val FALLBACK_DISPLAY_NAME = "App name unavailable"

    private val USER_HANDLE_REGEX = Regex("""UserHandle\{(-?\d+)\}""")

    @Volatile
    var onDetectedClonesChanged: (() -> Unit)? = null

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
    private data class ProfileScan(
        val clones: List<DetectedClone>,
        val scannedProfiles: Map<Int, UserHandle>,
        val launcherApps: LauncherApps?,
    )

    private fun discoverProfileClones(context: Context): ProfileScan {
        return try {
            val launcherApps =
                context.getSystemService(Context.LAUNCHER_APPS_SERVICE) as? LauncherApps
                    ?: return ProfileScan(emptyList(), emptyMap(), null)
            val myProfile = Process.myUserHandle()
            val userManager = context.getSystemService(Context.USER_SERVICE) as? UserManager
            val profiles: List<UserHandle> = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                launcherApps.profiles.orEmpty()
            } else {
                userManager?.userProfiles.orEmpty()
            }

            val now = System.currentTimeMillis()
            val discovered = LinkedHashMap<String, DetectedClone>()
            val scannedProfiles = mutableMapOf<Int, UserHandle>()

            for (profile in profiles) {
                if (profile == myProfile) continue
                val userId = extractUserId(profile)
                if (userId == 0) continue

                val activities = try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N &&
                        userManager?.isUserUnlocked(profile) != true
                    ) continue
                    launcherApps.getActivityList(null, profile).orEmpty()
                } catch (error: Exception) {
                    Log.w(TAG, "Could not scan a secondary profile", error)
                    continue
                }
                scannedProfiles[userId] = profile

                for (activity in activities) {
                    val pkg = activity.applicationInfo?.packageName
                        ?: activity.componentName?.packageName
                        ?: continue
                    if (pkg.isBlank() || pkg == context.packageName) continue
                    if (!isInstalledInCurrentProfile(context, pkg)) continue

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

            ProfileScan(discovered.values.toList(), scannedProfiles, launcherApps)
        } catch (error: Exception) {
            Log.w(TAG, "Could not discover secondary profiles", error)
            ProfileScan(emptyList(), emptyMap(), null)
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
        if (previous == null && !isInstalledInCurrentProfile(context, packageName)) return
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
        if (previous == null || previous.displayName != updated.displayName) {
            onDetectedClonesChanged?.invoke()
        }
    }

    /**
     * Merges profile-discovered clones with persisted clones and returns a JSON array.
     */
    fun getDetectedClonesJson(context: Context, includeDismissed: Boolean = false): String {
        val generation = synchronized(NativeScheduleStore.resetLock) {
            NativeScheduleStore.resetGeneration
        }
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val scan = discoverProfileClones(context)
        val persistedAtScan = readPersistedClones(prefs)
        val visiblePrimaryPackages = (scan.clones + persistedAtScan.values)
            .map { it.packageName }
            .toSet()
            .filter { isInstalledInCurrentProfile(context, it) }
            .toSet()
        val discoveredKeys = scan.clones.map { it.appKey }.toSet()
        val confirmedUnavailable = mutableSetOf<String>()
        for ((key, clone) in persistedAtScan) {
            val profile = scan.scannedProfiles[clone.userId] ?: continue
            if (key in discoveredKeys) continue
            try {
                if (scan.launcherApps?.isPackageEnabled(clone.packageName, profile) == false) {
                    confirmedUnavailable.add(key)
                }
            } catch (error: Exception) {
                Log.w(TAG, "Could not verify an app in a secondary profile", error)
            }
        }
        return synchronized(NativeScheduleStore.resetLock) resetLock@{
            if (generation != NativeScheduleStore.resetGeneration) return@resetLock "[]"
            synchronized(this) {
                val merged = readPersistedClones(prefs)
                val oldKeys = merged.keys.toSet()
                for (key in confirmedUnavailable) merged.remove(key)
                for (clone in scan.clones) {
                    val previous = merged[clone.appKey]
                    merged[clone.appKey] = if (previous == null) clone else clone.copy(
                        displayName = if (clone.displayName != FALLBACK_DISPLAY_NAME) {
                            clone.displayName
                        } else {
                            previous.displayName
                        },
                        detectedAtMs = previous.detectedAtMs,
                    )
                }
                val dismissed = prefs.getStringSet(KEY_DISMISSED_PROMPTS, emptySet()).orEmpty().toMutableSet()
                val counts = JSONObject(prefs.getString(KEY_PROMPT_COUNTS, "{}"))
                val hadLegacyDismissals = dismissed.isNotEmpty()
                for (key in dismissed) {
                    if (!counts.has(key)) counts.put(key, 1)
                }
                dismissed.clear()
                for (key in confirmedUnavailable) {
                    counts.remove(key)
                }
                if (merged.keys != oldKeys || confirmedUnavailable.isNotEmpty() || hadLegacyDismissals) {
                    check(prefs.edit()
                        .putString(KEY_DETECTED_CLONES, encodeClonesJson(merged.values))
                        .putStringSet(KEY_DISMISSED_PROMPTS, dismissed)
                        .putString(KEY_PROMPT_COUNTS, counts.toString())
                        .commit()) { "Could not update detected dual apps" }
                    onDetectedClonesChanged?.invoke()
                }
                val visibleClones = merged.values.filter {
                    it.packageName in visiblePrimaryPackages
                }
                val clones = if (includeDismissed) visibleClones else visibleClones.filter {
                    it.appKey !in dismissed && counts.optInt(it.appKey, 0) < MAX_PROMPT_COUNT
                }
                val result = JSONArray(encodeClonesJson(clones))
                for (index in 0 until result.length()) {
                    result.getJSONObject(index).put("resetGeneration", generation)
                }
                result.toString()
            }
        }
    }

    fun claimClonePrompt(context: Context, appKey: String, generation: Long): Boolean =
        synchronized(NativeScheduleStore.resetLock) resetLock@{
            if (generation != NativeScheduleStore.resetGeneration) return@resetLock false
            synchronized(this) detectorLock@{
                val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                val dismissed = prefs.getStringSet(KEY_DISMISSED_PROMPTS, emptySet()).orEmpty()
                val counts = JSONObject(prefs.getString(KEY_PROMPT_COUNTS, "{}"))
                val count = counts.optInt(appKey, 0)
                if (appKey in dismissed || count >= MAX_PROMPT_COUNT) return@detectorLock false
                counts.put(appKey, count + 1)
                check(prefs.edit().putString(KEY_PROMPT_COUNTS, counts.toString()).commit()) {
                    "Could not save clone prompt count"
                }
                true
            }
        }

    fun releaseClonePrompt(context: Context, appKey: String, generation: Long) =
        synchronized(NativeScheduleStore.resetLock) {
            if (generation == NativeScheduleStore.resetGeneration) {
                synchronized(this) {
                    val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                    val counts = JSONObject(prefs.getString(KEY_PROMPT_COUNTS, "{}"))
                    val count = counts.optInt(appKey, 0)
                    if (count > 0) {
                        counts.put(appKey, count - 1)
                        check(prefs.edit().putString(KEY_PROMPT_COUNTS, counts.toString()).commit()) {
                            "Could not release clone prompt count"
                        }
                    }
                }
            }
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
        check(prefs.edit().clear().commit()) { "Could not clear dual app data" }
        onDetectedClonesChanged?.invoke()
    }

    /**
     * Attempts to launch [packageName] specifically inside secondary profile [userId]
     * using [LauncherApps]. Never falls back to the primary profile.
     */
    fun launchPackageInProfile(context: Context, packageName: String, userId: Int): Boolean {
        if (packageName.isBlank() || userId <= 0) return false
        return try {
            val launcherApps =
                context.getSystemService(Context.LAUNCHER_APPS_SERVICE) as? LauncherApps
                    ?: return false
            val myProfile = Process.myUserHandle()
            val userManager = context.getSystemService(Context.USER_SERVICE) as? UserManager
            val profiles: List<UserHandle> = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                launcherApps.profiles.orEmpty()
            } else {
                userManager?.userProfiles.orEmpty()
            }
            val targetProfile = profiles.firstOrNull {
                it != myProfile && extractUserId(it) == userId
            } ?: return false
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N &&
                userManager?.isUserUnlocked(targetProfile) != true
            ) {
                return false
            }
            val activity = launcherApps.getActivityList(packageName, targetProfile)
                .orEmpty()
                .firstOrNull() ?: return false
            launcherApps.startMainActivity(activity.componentName, targetProfile, null, null)
            true
        } catch (error: Exception) {
            Log.w(TAG, "Could not launch dual app in profile $userId", error)
            false
        }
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

    @Suppress("DEPRECATION")
    private fun isInstalledInCurrentProfile(context: Context, packageName: String): Boolean =
        try {
            context.packageManager.getApplicationInfo(packageName, 0)
            true
        } catch (_: PackageManager.NameNotFoundException) {
            false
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
