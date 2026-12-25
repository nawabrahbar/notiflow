package com.notificationhandler.notification_handler

import android.app.Activity
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ActivityNotFoundException
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Drawable
import android.os.Build
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import android.provider.Settings
import android.util.Log
import androidx.core.app.NotificationManagerCompat
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors

class AndroidNotificationBridge(
    private val context: Context,
    channel: MethodChannel,
    private val activity: Activity? = null
) : MethodChannel.MethodCallHandler {

    companion object {
        private const val REQUEST_CODE_PICK_BACKUP = 9104
        private const val REQUEST_CODE_EXPORT_BACKUP = 9105
        private const val REQUEST_CODE_POST_NOTIFICATIONS = 9106
        private const val PERMISSION_PREFS = "notiflow_digest"
        private const val KEY_PERMISSION_ASKED_VERSION = "notification_permission_asked_version"
        private const val MAX_BACKUP_BYTES = 5 * 1024 * 1024L // 5 MB safety limit
    }

    private val scheduleStore = NativeScheduleStore(context)
    private val executor = Executors.newSingleThreadExecutor()
    // Icons and installed checks run separately so they never queue behind a full app scan.
    private val iconExecutor = Executors.newSingleThreadExecutor()
    // Activity log / digest reads stay off the main thread.
    private val dbExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var pendingPickResult: MethodChannel.Result? = null
    private var pendingExportResult: MethodChannel.Result? = null
    private var pendingExportContent: String? = null
    private var pendingExportFileName: String? = null
    private var permissionWatcherRunnable: Runnable? = null
    private var pendingPermissionResult: MethodChannel.Result? = null
    private val methodChannel = channel

    init {
        channel.setMethodCallHandler(this)
        NativeScheduleStore.onActivityUpdatedListener = {
            mainHandler.post {
                try {
                    channel.invokeMethod("onActivityUpdated", null)
                } catch (_: Exception) {
                }
            }
        }
        executor.execute { DigestNotifier.rescheduleAll(context) }
        NativeScheduleStore.onGlobalOverridesUpdatedListener = {
            mainHandler.post { channel.invokeMethod("onGlobalOverridesUpdated", null) }
        }
        DualAppDetector.onDetectedClonesChanged = {
            mainHandler.post { channel.invokeMethod("onDualAppsChanged", null) }
        }
    }

    private fun startPermissionGrantWatcher() {
        permissionWatcherRunnable?.let { mainHandler.removeCallbacks(it) }
        val alreadyGranted = NotificationManagerCompat.getEnabledListenerPackages(context).contains(context.packageName)
        if (alreadyGranted) return

        var attempts = 0
        val runnable = object : Runnable {
            override fun run() {
                attempts++
                val granted = NotificationManagerCompat.getEnabledListenerPackages(context).contains(context.packageName)
                if (granted) {
                    permissionWatcherRunnable = null
                    try {
                        val returnIntent = Intent(context, MainActivity::class.java).apply {
                            addFlags(
                                Intent.FLAG_ACTIVITY_NEW_TASK or
                                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                                    Intent.FLAG_ACTIVITY_CLEAR_TOP
                            )
                        }
                        context.startActivity(returnIntent)
                    } catch (_: Exception) {
                    }
                    return
                }
                if (attempts < 150) {
                    mainHandler.postDelayed(this, 400L)
                } else {
                    permissionWatcherRunnable = null
                }
            }
        }
        permissionWatcherRunnable = runnable
        mainHandler.postDelayed(runnable, 500L)
    }

    fun handleActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        when (requestCode) {
            REQUEST_CODE_PICK_BACKUP -> {
                val pending = pendingPickResult
                pendingPickResult = null
                if (pending == null) return true

                if (resultCode == Activity.RESULT_OK && data?.data != null) {
                    try {
                        val uri = data.data!!
                        var declaredSize = -1L
                        try {
                            context.contentResolver.query(uri, arrayOf(OpenableColumns.SIZE), null, null, null)
                                ?.use { cursor ->
                                    if (cursor.moveToFirst()) {
                                        val idx = cursor.getColumnIndex(OpenableColumns.SIZE)
                                        if (idx >= 0 && !cursor.isNull(idx)) {
                                            declaredSize = cursor.getLong(idx)
                                        }
                                    }
                                }
                        } catch (_: Exception) {
                        }
                        if (declaredSize > MAX_BACKUP_BYTES) {
                            pending.error("PICK_ERROR", "Selected backup file exceeds the 5 MB limit.", null)
                            return true
                        }

                        val content = context.contentResolver.openInputStream(uri)?.use { stream ->
                            val out = ByteArrayOutputStream()
                            val buffer = ByteArray(8192)
                            var totalRead = 0L
                            var read: Int
                            while (stream.read(buffer).also { read = it } != -1) {
                                totalRead += read
                                if (totalRead > MAX_BACKUP_BYTES) {
                                    throw IllegalArgumentException("Selected backup file exceeds the 5 MB limit.")
                                }
                                out.write(buffer, 0, read)
                            }
                            out.toString(Charsets.UTF_8.name())
                        }
                        pending.success(content)
                    } catch (e: Exception) {
                        pending.error("PICK_ERROR", "Failed to read selected backup file: ${e.message}", null)
                    }
                } else {
                    pending.success(null)
                }
                return true
            }
            REQUEST_CODE_EXPORT_BACKUP -> {
                val pending = pendingExportResult
                val contentToWrite = pendingExportContent
                val fallbackFileName = pendingExportFileName ?: "notiflow_backup.notiflow"
                pendingExportResult = null
                pendingExportContent = null
                pendingExportFileName = null
                if (pending == null) return true

                if (resultCode == Activity.RESULT_OK && data?.data != null && contentToWrite != null) {
                    try {
                        val uri = data.data!!
                        val outStream = try {
                            context.contentResolver.openOutputStream(uri, "wt")
                        } catch (_: Exception) {
                            context.contentResolver.openOutputStream(uri)
                        }
                        if (outStream == null) {
                            pending.error("EXPORT_ERROR", "Unable to open output stream for selected file", null)
                            return true
                        }
                        outStream.use { stream ->
                            stream.write(contentToWrite.toByteArray(Charsets.UTF_8))
                            stream.flush()
                        }

                        var displayName = fallbackFileName
                        try {
                            context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                                ?.use { cursor ->
                                    if (cursor.moveToFirst()) {
                                        val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                                        if (idx >= 0) {
                                            val resolved = cursor.getString(idx)
                                            if (!resolved.isNullOrBlank()) {
                                                displayName = resolved
                                            }
                                        }
                                    }
                                }
                        } catch (_: Exception) {
                        }
                        pending.success(displayName)
                    } catch (e: Exception) {
                        pending.error("EXPORT_ERROR", "Failed to save backup file: ${e.message}", null)
                    }
                } else {
                    pending.success(null)
                }
                return true
            }
            else -> return false
        }
    }

    /** Tells Flutter a digest notification was tapped; Flutter then consumes the pending open. */
    fun notifyOpenDigest() {
        mainHandler.post {
            try {
                methodChannel.invokeMethod("openDigest", null)
            } catch (_: Exception) {
            }
        }
    }

    /** Tells Flutter a weekly insights notification was tapped; Flutter then consumes the pending open. */
    fun notifyOpenInsights() {
        mainHandler.post {
            try {
                methodChannel.invokeMethod("openInsights", null)
            } catch (_: Exception) {
            }
        }
    }

    private fun currentVersionCode(): Long = try {
        val info = context.packageManager.getPackageInfo(context.packageName, 0)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) info.longVersionCode
        else @Suppress("DEPRECATION") info.versionCode.toLong()
    } catch (_: Exception) {
        -1L
    }

    /**
     * Startup: asks once per install/update on Android 13+ when not granted.
     * Settings toggle: asks again while Android still shows the prompt, otherwise opens
     * the app's notification settings. Resolves with whether notifications can be posted.
     */
    private fun requestNotificationPermission(result: MethodChannel.Result, startupOnly: Boolean) {
        if (DigestNotifier.canPostNotifications(context)) {
            result.success(true)
            return
        }
        val prefs = context.getSharedPreferences(PERMISSION_PREFS, Context.MODE_PRIVATE)
        val act = activity
        val runtimePermission = Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU
        val runtimeGranted = runtimePermission &&
            context.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) ==
            android.content.pm.PackageManager.PERMISSION_GRANTED

        if (startupOnly) {
            val version = currentVersionCode()
            if (!runtimePermission || runtimeGranted || act == null ||
                prefs.getLong(KEY_PERMISSION_ASKED_VERSION, Long.MIN_VALUE) == version
            ) {
                result.success(false)
                return
            }
            prefs.edit().putLong(KEY_PERMISSION_ASKED_VERSION, version).apply()
            launchPermissionPrompt(act, result)
            return
        }

        val canPrompt = runtimePermission && !runtimeGranted && act != null &&
            (!prefs.contains(KEY_PERMISSION_ASKED_VERSION) ||
                act.shouldShowRequestPermissionRationale(android.Manifest.permission.POST_NOTIFICATIONS))
        if (canPrompt && act != null) {
            prefs.edit().putLong(KEY_PERMISSION_ASKED_VERSION, currentVersionCode()).apply()
            launchPermissionPrompt(act, result)
            return
        }
        openAppNotificationSettings()
        result.success(false)
    }

    private fun launchPermissionPrompt(act: Activity, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU || pendingPermissionResult != null) {
            result.success(false)
            return
        }
        pendingPermissionResult = result
        act.requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), REQUEST_CODE_POST_NOTIFICATIONS)
    }

    fun handlePermissionResult(requestCode: Int): Boolean {
        if (requestCode != REQUEST_CODE_POST_NOTIFICATIONS) return false
        val pending = pendingPermissionResult
        pendingPermissionResult = null
        pending?.success(DigestNotifier.canPostNotifications(context))
        return true
    }

    private fun openAppNotificationSettings() {
        try {
            val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
            } else {
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                    .setData(android.net.Uri.fromParts("package", context.packageName, null))
            }
            context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch (_: Exception) {
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getAppVersion" -> {
                try {
                    val info = context.packageManager.getPackageInfo(context.packageName, 0)
                    val version = info.versionName
                    if (version.isNullOrBlank()) {
                        result.error("APP_VERSION_UNAVAILABLE", "Installed app version is unavailable", null)
                    } else {
                        val buildNumber = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                            info.longVersionCode
                        } else {
                            @Suppress("DEPRECATION")
                            info.versionCode.toLong()
                        }
                        result.success(mapOf("version" to version, "buildNumber" to buildNumber.toString()))
                    }
                } catch (e: PackageManager.NameNotFoundException) {
                    result.error("APP_VERSION_UNAVAILABLE", "Could not read the installed app version", e.message)
                }
            }
            "isPlatformSupported" -> {
                result.success(true)
            }
            "isNotificationAccessGranted" -> {
                val enabledListeners = NotificationManagerCompat.getEnabledListenerPackages(context)
                val granted = enabledListeners.contains(context.packageName)
                result.success(granted)
            }
            "openNotificationAccessSettings" -> {
                try {
                    startPermissionGrantWatcher()
                    var launchedDetail = false
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                        try {
                            val componentName = ComponentName(
                                context,
                                NotificationHandlerListenerService::class.java
                            )
                            val detailIntent = Intent(Settings.ACTION_NOTIFICATION_LISTENER_DETAIL_SETTINGS).apply {
                                putExtra(
                                    Settings.EXTRA_NOTIFICATION_LISTENER_COMPONENT_NAME,
                                    componentName.flattenToString()
                                )
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            }
                            context.startActivity(detailIntent)
                            launchedDetail = true
                        } catch (_: Exception) {
                            launchedDetail = false
                        }
                    }
                    if (!launchedDetail) {
                        val fallbackIntent = Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS).apply {
                            flags = Intent.FLAG_ACTIVITY_NEW_TASK
                        }
                        context.startActivity(fallbackIntent)
                    }
                    result.success(null)
                } catch (e: Exception) {
                    result.error("SETTINGS_ERROR", "Could not open notification listener settings", e.message)
                }
            }
            "openAppDetailsSettings" -> {
                try {
                    val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                        data = android.net.Uri.fromParts("package", context.packageName, null)
                        flags = Intent.FLAG_ACTIVITY_NEW_TASK
                    }
                    context.startActivity(intent)
                    result.success(null)
                } catch (e: Exception) {
                    result.error("SETTINGS_ERROR", "Could not open app details settings", e.message)
                }
            }
            "getInstalledAppsLite" -> {
                executor.execute {
                    try {
                        val apps = loadInstalledApplications(withIcons = false)
                        mainHandler.post { result.success(apps) }
                    } catch (e: Exception) {
                        mainHandler.post {
                            result.error("QUERY_ERROR", "Failed to retrieve installed apps", e.message)
                        }
                    }
                }
            }
            "getAppIcons" -> {
                val packages = call.argument<List<String>>("packageNames") ?: emptyList()
                iconExecutor.execute {
                    val icons = loadAppIcons(packages)
                    mainHandler.post { result.success(icons) }
                }
            }
            "getInstalledStatus" -> {
                val packages = call.argument<List<String>>("packageNames") ?: emptyList()
                iconExecutor.execute {
                    val status = packages.distinct().associateWith { isPackageInstalled(it) }
                    mainHandler.post { result.success(status) }
                }
            }
            "getChangedPackages" -> {
                val sequence = call.argument<Number>("sequenceNumber")?.toInt() ?: 0
                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
                    result.success(null)
                } else {
                    try {
                        val changes = context.packageManager.getChangedPackages(sequence)
                        result.success(
                            mapOf(
                                "sequenceNumber" to (changes?.sequenceNumber ?: sequence),
                                "packageNames" to (changes?.packageNames ?: emptyList<String>())
                            )
                        )
                    } catch (_: Exception) {
                        result.success(null)
                    }
                }
            }
            "getInstalledApplications" -> {
                executor.execute {
                    try {
                        val apps = loadInstalledApplications()
                        mainHandler.post {
                            result.success(apps)
                        }
                    } catch (e: Exception) {
                        mainHandler.post {
                            result.error("QUERY_ERROR", "Failed to retrieve installed apps", e.message)
                        }
                    }
                }
            }
            "syncSchedules" -> {
                val payload = call.argument<String>("payload")
                if (payload == null) {
                    result.error("INVALID_ARGUMENT", "Schedule payload is required", null)
                    return
                }
                executor.execute {
                    try {
                        scheduleStore.savePayload(payload)
                        scheduleStore.reconcileHeld(NotificationHandlerListenerService.controller, failOnError = true)
                        mainHandler.post { result.success(null) }
                    } catch (e: Exception) {
                        mainHandler.post { result.error("SCHEDULE_SYNC_ERROR", "Could not finish saving or applying notification rules", e.message) }
                    }
                }
            }
            "getGlobalOverrides", "changeGlobalOverride" -> {
                val action = call.argument<String>("action")
                val duration = call.argument<Number>("durationMs")?.toLong()
                val replacement = call.argument<String>("replacement")
                executor.execute {
                    try {
                        val state = if (call.method == "getGlobalOverrides") {
                            scheduleStore.getGlobalOverrides()
                        } else {
                            require(action != null) { "A Quick Mute action is required" }
                            scheduleStore.changeGlobalOverride(
                                action, duration ?: 15 * QuickMutePayload.MINUTE_MS,
                                replacement?.let { org.json.JSONObject(it) }
                            )
                        }
                        mainHandler.post { result.success(state.toString()) }
                    } catch (e: SecurityException) {
                        mainHandler.post { result.error("NOTIFICATION_ACCESS_REQUIRED", "Enable Notification Access to use Quick Mute", null) }
                    } catch (e: QuickMuteReconciliationException) {
                        mainHandler.post { result.error("QUICK_MUTE_RECONCILIATION_ERROR", e.message, null) }
                    } catch (e: Exception) {
                        mainHandler.post { result.error("QUICK_MUTE_ERROR", "Could not update Quick Mute", e.message) }
                    }
                }
            }
            "resetAllData" -> {
                dbExecutor.execute {
                    try {
                        scheduleStore.resetAllData(NotificationHandlerListenerService.controller)
                        mainHandler.post {
                            try {
                                AppThemePrefs.setMode(context, activity, AppThemePrefs.SYSTEM, synchronous = true)
                                result.success(null)
                            } catch (e: Exception) {
                                result.error("RESET_ERROR", "Could not reset theme settings", e.message)
                            }
                        }
                    } catch (e: Exception) {
                        mainHandler.post {
                            result.error("RESET_ERROR", "Could not reset local data", e.message)
                        }
                    } finally {
                        NativeScheduleStore.onActivityUpdatedListener?.invoke()
                    }
                }
            }
            "getDigestSettings" -> {
                result.success(
                    mapOf(
                        "enabled" to DigestNotifier.isEnabled(context),
                        "permissionGranted" to DigestNotifier.canPostNotifications(context),
                        "morningMinutes" to DigestNotifier.getMorningMinutes(context),
                        "eveningMinutes" to DigestNotifier.getEveningMinutes(context),
                        "weeklyInsightsEnabled" to DigestNotifier.isWeeklyInsightsEnabled(context),
                        "onlyIfImportant" to DigestNotifier.isOnlyIfImportant(context)
                    )
                )
            }
            "saveDigestSettings" -> {
                val enabled = call.argument<Boolean>("enabled")
                val morningMinutes = call.argument<Number>("morningMinutes")?.toInt()
                val eveningMinutes = call.argument<Number>("eveningMinutes")?.toInt()
                val weeklyInsightsEnabled = call.argument<Boolean>("weeklyInsightsEnabled")
                val onlyIfImportant = call.argument<Boolean>("onlyIfImportant")
                if (morningMinutes != null || eveningMinutes != null) {
                    val m = morningMinutes ?: DigestNotifier.getMorningMinutes(context)
                    val e = eveningMinutes ?: DigestNotifier.getEveningMinutes(context)
                    if (!DigestPlanner.areValidDailyTimes(m, e)) {
                        result.error(
                            "INVALID_ARGUMENT",
                            "Morning and evening times must be valid minutes of day at least 60 minutes apart.",
                            null
                        )
                        return
                    }
                    DigestNotifier.setDigestTimes(context, m, e)
                }
                if (enabled != null) DigestNotifier.setEnabled(context, enabled)
                if (weeklyInsightsEnabled != null) DigestNotifier.setWeeklyInsightsEnabled(context, weeklyInsightsEnabled)
                if (onlyIfImportant != null) DigestNotifier.setOnlyIfImportant(context, onlyIfImportant)
                result.success(null)
            }
            "setDigestEnabled" -> {
                DigestNotifier.setEnabled(context, call.argument<Boolean>("enabled") ?: true)
                result.success(null)
            }
            "setDigestTimes" -> {
                val morningMinutes = call.argument<Number>("morningMinutes")?.toInt()
                val eveningMinutes = call.argument<Number>("eveningMinutes")?.toInt()
                if (morningMinutes == null || eveningMinutes == null ||
                    !DigestPlanner.areValidDailyTimes(morningMinutes, eveningMinutes)
                ) {
                    result.error(
                        "INVALID_ARGUMENT",
                        "Morning and evening times must be valid minutes of day at least 60 minutes apart.",
                        null
                    )
                    return
                }
                DigestNotifier.setDigestTimes(context, morningMinutes, eveningMinutes)
                result.success(null)
            }
            "setWeeklyInsightsEnabled" -> {
                DigestNotifier.setWeeklyInsightsEnabled(context, call.argument<Boolean>("enabled") ?: true)
                result.success(null)
            }
            "getRecentSenders" -> {
                val pkg = call.argument<String>("packageName")
                val userId = call.argument<Number>("userId")?.toInt() ?: 0
                if (pkg.isNullOrBlank()) {
                    result.error("INVALID_ARGUMENT", "An app package is required", null)
                    return
                }
                dbExecutor.execute {
                    try {
                        val senders = NotiflowDatabase.getInstance(context).getRecentSenders(pkg, userId)
                        mainHandler.post { result.success(senders) }
                    } catch (e: Exception) {
                        mainHandler.post {
                            result.error("RECENT_SENDERS_ERROR", "Could not load recent senders", e.message)
                        }
                    }
                }
            }
            "setEventImportance" -> {
                val id = when (val raw = call.argument<Any>("id")) {
                    is Number -> raw.toLong()
                    is String -> raw.toLongOrNull()
                    else -> null
                }
                val isImportant = call.argument<Boolean>("isImportant")
                val reason = call.argument<String>("reason") ?: ""
                if (id == null || id <= 0 || isImportant == null) {
                    result.error("INVALID_ARGUMENT", "Event id and isImportant are required", null)
                    return
                }
                dbExecutor.execute {
                    try {
                        NotiflowDatabase.getInstance(context).updateEventImportance(id, isImportant, reason)
                        NativeScheduleStore.onActivityUpdatedListener?.invoke()
                        mainHandler.post { result.success(null) }
                    } catch (e: Exception) {
                        mainHandler.post {
                            result.error("EVENT_IMPORTANCE_ERROR", "Could not update event importance", e.message)
                        }
                    }
                }
            }
            "requestNotificationPermission" -> {
                requestNotificationPermission(result, startupOnly = false)
            }
            "requestNotificationPermissionOnStartup" -> {
                requestNotificationPermission(result, startupOnly = true)
            }
            "setAppThemeMode" -> {
                AppThemePrefs.setMode(context, activity, call.argument<String>("mode") ?: AppThemePrefs.SYSTEM)
                result.success(null)
            }
            "consumePendingDigestOpen" -> {
                result.success((activity as? MainActivity)?.consumePendingDigestOpen() ?: false)
            }
            "consumePendingInsightsOpen" -> {
                result.success((activity as? MainActivity)?.consumePendingInsightsOpen() ?: false)
            }
            "exportBackupFile" -> {
                val fileName = call.argument<String>("fileName") ?: "notiflow_backup.notiflow"
                val content = call.argument<String>("content") ?: ""
                val hostActivity = activity
                if (hostActivity != null) {
                    try {
                        pendingExportResult = result
                        pendingExportContent = content
                        pendingExportFileName = fileName
                        val createIntent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "application/octet-stream"
                            putExtra(Intent.EXTRA_TITLE, fileName)
                        }
                        hostActivity.startActivityForResult(createIntent, REQUEST_CODE_EXPORT_BACKUP)
                    } catch (e: Exception) {
                        pendingExportResult = null
                        pendingExportContent = null
                        pendingExportFileName = null
                        result.error("EXPORT_ERROR", "Failed to open file save dialog: ${e.message}", null)
                    }
                } else {
                    try {
                        val exportDir = context.getExternalFilesDir(null) ?: context.filesDir
                        if (!exportDir.exists()) {
                            exportDir.mkdirs()
                        }
                        val safeName = java.io.File(fileName).name.ifBlank { "notiflow_backup.notiflow" }
                        val file = java.io.File(exportDir, safeName)
                        file.writeText(content, Charsets.UTF_8)
                        result.success(file.absolutePath)
                    } catch (e: Exception) {
                        result.error("EXPORT_ERROR", "Failed to export rules backup: ${e.message}", null)
                    }
                }
            }
            "pickBackupFile" -> {
                val hostActivity = activity
                if (hostActivity != null) {
                    try {
                        pendingPickResult = result
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "*/*"
                        }
                        hostActivity.startActivityForResult(intent, REQUEST_CODE_PICK_BACKUP)
                    } catch (e: Exception) {
                        pendingPickResult = null
                        result.error("PICK_ERROR", "Could not open document picker: ${e.message}", null)
                    }
                } else {
                    result.success(null)
                }
            }
            "getActivityLog" -> {
                dbExecutor.execute {
                    try {
                        val json = scheduleStore.getActivityLogJson()
                        mainHandler.post { result.success(json) }
                    } catch (e: Exception) {
                        mainHandler.post { result.error("ACTIVITY_READ_ERROR", "Could not load Activity", e.message) }
                    }
                }
            }
            "getBackupSnapshot" -> {
                val categories = call.argument<List<String>>("categories")
                val includeInsights = call.argument<Boolean>("includeInsights")
                if (categories == null || includeInsights == null) {
                    result.error("INVALID_ARGUMENT", "Backup selections are required", null)
                    return
                }
                dbExecutor.execute {
                    try {
                        val snapshot = NotiflowDatabase.getInstance(context)
                            .getBackupSnapshot(categories.toSet(), includeInsights, System.currentTimeMillis())
                        mainHandler.post { result.success(snapshot) }
                    } catch (e: Exception) {
                        mainHandler.post { result.error("BACKUP_SNAPSHOT_ERROR", "Could not read selected backup data", e.message) }
                    }
                }
            }
            "restoreBackupSnapshot" -> {
                val snapshot = call.argument<String>("snapshot")
                val activityPackages = call.argument<List<String>>("activityPackages")
                val categories = call.argument<List<String>>("categories")
                val activityReplace = call.argument<Boolean>("activityReplace")
                val insightsPackages = call.argument<List<String>>("insightsPackages")
                val insightsReplace = call.argument<Boolean>("insightsReplace")
                if (snapshot == null || activityPackages == null || categories == null ||
                    activityReplace == null || insightsPackages == null || insightsReplace == null
                ) {
                    result.error("INVALID_ARGUMENT", "Restore selections are required", null)
                    return
                }
                dbExecutor.execute {
                    try {
                        val output = NotiflowDatabase.getInstance(context).restoreBackupSnapshot(
                            snapshot, activityPackages.toSet(), categories.toSet(), activityReplace,
                            insightsPackages.toSet(), insightsReplace, System.currentTimeMillis()
                        )
                        NativeScheduleStore.onActivityUpdatedListener?.invoke()
                        mainHandler.post { result.success(output.toString()) }
                    } catch (e: Exception) {
                        mainHandler.post { result.error("BACKUP_RESTORE_ERROR", "Could not restore selected local data", e.message) }
                    }
                }
            }
            "getInsights", "setInsightsEnabled", "clearInsights", "deleteActivityForApps", "deleteAllActivityDetails" -> {
                val enabled = call.argument<Boolean>("enabled")
                val packages = call.argument<List<String>>("packages")
                val scope = call.argument<String>("scope") ?: "all"
                if (call.method == "setInsightsEnabled" && enabled == null) {
                    result.error("INVALID_ARGUMENT", "An Insights collection state is required", null)
                    return
                }
                if (call.method == "deleteActivityForApps" && (packages.isNullOrEmpty() || packages.any { it.isBlank() })) {
                    result.error("INVALID_ARGUMENT", "Select at least one app", null)
                    return
                }
                if ((call.method == "deleteActivityForApps" || call.method == "deleteAllActivityDetails") &&
                    scope !in NotiflowDatabase.ACTIVITY_CLEAR_SCOPES
                ) {
                    result.error("INVALID_ARGUMENT", "Unsupported activity clear scope", null)
                    return
                }
                dbExecutor.execute {
                    try {
                        val db = NotiflowDatabase.getInstance(context)
                        val output = when (call.method) {
                            "getInsights" -> db.getInsightsJson()
                            "setInsightsEnabled" -> {
                                db.setInsightsEnabled(enabled!!)
                                if (!enabled) {
                                    NotificationManagerCompat.from(context).cancel(DigestNotifier.INSIGHTS_NOTIFICATION_ID)
                                }
                                DigestNotifier.rescheduleWeeklyInsights(context)
                                null
                            }
                            "clearInsights" -> { db.clearInsights(); null }
                            "deleteAllActivityDetails" -> {
                                val removedKeys = db.deleteAllActivityDetails(scope)
                                if (scope == "all") {
                                    PendingIntentCache.clear()
                                } else {
                                    PendingIntentCache.removeByKeys(removedKeys)
                                }
                                DigestNotifier.onReviewed(context)
                                null
                            }
                            else -> {
                                val removedKeys = db.deleteActivityForApps(packages!!, scope)
                                if (scope == "all") {
                                    packages.forEach(PendingIntentCache::removeByPackage)
                                }
                                PendingIntentCache.removeByKeys(removedKeys)
                                DigestNotifier.onReviewed(context)
                                null
                            }
                        }
                        if (call.method != "getInsights") NativeScheduleStore.onActivityUpdatedListener?.invoke()
                        mainHandler.post { result.success(output) }
                    } catch (e: Exception) {
                        mainHandler.post { result.error("INSIGHTS_ERROR", "Could not complete local activity operation", e.message) }
                    }
                }
            }
            "getSensitiveContentProtectionEnabled" -> {
                dbExecutor.execute {
                    try {
                        val enabled = NotiflowDatabase.getInstance(context).isSensitiveContentProtectionEnabled()
                        mainHandler.post { result.success(enabled) }
                    } catch (e: Exception) {
                        mainHandler.post {
                            result.error(
                                "PRIVACY_SETTINGS_ERROR",
                                "Could not read sensitive-content protection setting",
                                e.message
                            )
                        }
                    }
                }
            }
            "setSensitiveContentProtectionEnabled" -> {
                val enabled = call.argument<Boolean>("enabled")
                if (enabled == null) {
                    result.error("INVALID_ARGUMENT", "A sensitive-content protection state is required", null)
                    return
                }
                dbExecutor.execute {
                    try {
                        NotiflowDatabase.getInstance(context).setSensitiveContentProtectionEnabled(enabled)
                        mainHandler.post { result.success(null) }
                    } catch (e: Exception) {
                        mainHandler.post {
                            result.error(
                                "PRIVACY_SETTINGS_ERROR",
                                "Could not update sensitive-content protection setting",
                                e.message
                            )
                        }
                    }
                }
            }
            "getDigest" -> {
                dbExecutor.execute {
                    try {
                        val json = scheduleStore.getDigestJson()
                        mainHandler.post { result.success(json) }
                    } catch (e: Exception) {
                        mainHandler.post { result.error("DIGEST_READ_ERROR", "Could not load Digest", e.message) }
                    }
                }
            }
            "markDigestReviewed" -> {
                val windowId = call.argument<Number>("windowId")?.toLong()
                val items = call.argument<List<Map<String, Number>>>("events")
                if (windowId == null || items == null || items.any { it["id"] == null || it["revision"] == null }) {
                    result.error("INVALID_ARGUMENT", "Digest event versions are required", null)
                    return
                }
                val events = items.map { NotiflowDatabase.DigestEventVersion(it.getValue("id").toLong(), it.getValue("revision").toLong()) }
                dbExecutor.execute {
                    try {
                        scheduleStore.markDigestReviewed(windowId, events)
                        mainHandler.post { result.success(null) }
                    } catch (e: Exception) {
                        mainHandler.post { result.error("DIGEST_REVIEW_ERROR", "Could not mark Digest as read", e.message) }
                    }
                }
            }
            "deleteActivityEventVersions" -> {
                val items = call.argument<List<*>>("events")
                fun version(item: Any?): Pair<Long, Long>? {
                    val map = item as? Map<*, *> ?: return null
                    val id = when (val value = map["id"]) {
                        is Int -> value.toLong()
                        is Long -> value
                        is String -> value.toLongOrNull()
                        else -> null
                    }
                    val revision = when (val value = map["revision"]) {
                        is Int -> value.toLong()
                        is Long -> value
                        else -> null
                    }
                    return if (id == null || revision == null || id <= 0 || revision <= 0) null else id to revision
                }
                val events = items?.mapNotNull { item ->
                    val pair = version(item) ?: return@mapNotNull null
                    val summaries = (item as Map<*, *>)["hiddenSummaries"] as? List<*> ?: return@mapNotNull null
                    val parsed = summaries.mapNotNull { version(it) }
                    if (parsed.size != summaries.size) return@mapNotNull null
                    NotiflowDatabase.ActivityEventVersion(
                        pair.first, pair.second,
                        parsed.map { NotiflowDatabase.ActivitySummaryVersion(it.first, it.second) }
                    )
                }
                if (items == null || events == null || events.size != items.size || events.map { it.id }.distinct().size != events.size) {
                    result.error("INVALID_ARGUMENT", "Unique Activity event versions are required", null)
                    return
                }
                fun output(deletion: NotiflowDatabase.ActivityDeletionResult): Map<String, List<String>> =
                    mapOf("deletedIds" to deletion.deletedIds.map(Long::toString), "staleIds" to deletion.staleIds.map(Long::toString))
                dbExecutor.execute {
                    try {
                        val deletion = scheduleStore.deleteActivityEventVersions(events)
                        mainHandler.post { result.success(output(deletion)) }
                    } catch (e: NativeScheduleStore.ActivityReconciliationException) {
                        mainHandler.post { result.error("ACTIVITY_RECONCILIATION_ERROR", e.message, output(e.deletion)) }
                    } catch (e: Exception) {
                        mainHandler.post { result.error("ACTIVITY_DELETE_ERROR", "Could not delete Activity", e.message) }
                    }
                }
            }
            "deleteActivityEvents", "deleteDigestWindows" -> {
                val ids = call.argument<List<Any>>("ids")
                    ?.mapNotNull { (it as? Number)?.toLong() ?: it.toString().toLongOrNull() }
                    ?: emptyList()
                dbExecutor.execute {
                    if (call.method == "deleteActivityEvents") {
                        scheduleStore.deleteActivityEvents(ids)
                    } else {
                        scheduleStore.deleteDigestWindows(ids)
                    }
                    mainHandler.post { result.success(null) }
                }
            }
            "deleteHistoryForApp" -> {
                val pkg = call.argument<String>("packageName")
                if (pkg.isNullOrBlank()) {
                    result.error("INVALID_PACKAGE", "An app package is required", null)
                    return
                }
                dbExecutor.execute {
                    try {
                        scheduleStore.deleteHistoryForApp(pkg)
                        mainHandler.post { result.success(null) }
                    } catch (e: Exception) {
                        mainHandler.post {
                            result.error("HISTORY_DELETE_ERROR", "Could not delete this app's history", e.message)
                        }
                    }
                }
            }
            "clearActivityLog" -> {
                scheduleStore.clearActivityLog()
                result.success(null)
            }
            "openPlayStore" -> {
                try {
                    val intent = Intent(
                        Intent.ACTION_VIEW,
                        Uri.parse("market://details?id=${context.packageName}")
                    ).apply {
                        setPackage("com.android.vending")
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    context.startActivity(intent)
                    result.success(null)
                } catch (error: ActivityNotFoundException) {
                    result.error("PLAY_STORE_UNAVAILABLE", "Google Play is not available.", null)
                } catch (error: SecurityException) {
                    result.error("PLAY_STORE_UNAVAILABLE", "Google Play could not be opened.", null)
                }
            }
            "openSocialProfile" -> {
                val profileUri = when (call.argument<String>("profile")) {
                    "instagram" -> Uri.parse("https://www.instagram.com/notificationflow")
                    "threads" -> Uri.parse("https://www.threads.net/@notificationflow")
                    else -> {
                        result.error("INVALID_SOCIAL_PROFILE", "Unsupported social profile.", null)
                        return
                    }
                }
                try {
                    context.startActivity(
                        Intent(Intent.ACTION_VIEW, profileUri)
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    )
                    result.success(null)
                } catch (error: ActivityNotFoundException) {
                    result.error("SOCIAL_PROFILE_UNAVAILABLE", "No app can open this profile.", null)
                } catch (error: SecurityException) {
                    result.error("SOCIAL_PROFILE_UNAVAILABLE", "This profile could not be opened.", null)
                }
            }
            "openPrivacyPolicy" -> {
                try {
                    context.startActivity(
                        Intent(Intent.ACTION_VIEW, Uri.parse("https://nawabrahbar.github.io/notiflow/"))
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    )
                    result.success(null)
                } catch (error: ActivityNotFoundException) {
                    result.error("PRIVACY_POLICY_UNAVAILABLE", "No app can open the privacy policy.", null)
                } catch (error: SecurityException) {
                    result.error("PRIVACY_POLICY_UNAVAILABLE", "The privacy policy could not be opened.", null)
                }
            }
            "getDetectedDualApps" -> {
                val includeDismissed = call.argument<Boolean>("includeDismissed") == true
                executor.execute {
                    try {
                        val json = DualAppDetector.getDetectedClonesJson(context, includeDismissed)
                        mainHandler.post { result.success(json) }
                    } catch (e: Exception) {
                        mainHandler.post {
                            result.error("DUAL_APPS_ERROR", "Could not read detected dual apps", e.message)
                        }
                    }
                }
            }
            "claimDualAppPrompt", "releaseDualAppPrompt" -> {
                val appKey = call.argument<String>("appKey")
                val generation = call.argument<Number>("resetGeneration")?.toLong()
                if (appKey.isNullOrBlank() || generation == null) {
                    result.error("INVALID_ARGUMENT", "A dual app key and reset generation are required", null)
                    return
                }
                executor.execute {
                    try {
                        val claimed = if (call.method == "claimDualAppPrompt") {
                            DualAppDetector.claimClonePrompt(context, appKey, generation)
                        } else {
                            DualAppDetector.releaseClonePrompt(context, appKey, generation)
                            false
                        }
                        mainHandler.post { result.success(claimed) }
                    } catch (e: Exception) {
                        mainHandler.post {
                            result.error("DUAL_APPS_ERROR", "Could not save dual app prompt state", e.message)
                        }
                    }
                }
            }
            "dismissDualAppPrompt" -> {
                val appKey = call.argument<String>("appKey")
                if (appKey.isNullOrBlank()) {
                    result.error("INVALID_ARGUMENT", "A dual app key is required", null)
                    return
                }
                executor.execute {
                    try {
                        DualAppDetector.dismissClonePrompt(context, appKey)
                        mainHandler.post { result.success(null) }
                    } catch (e: Exception) {
                        mainHandler.post {
                            result.error("DUAL_APPS_ERROR", "Could not dismiss dual app prompt", e.message)
                        }
                    }
                }
            }
            "openNotification" -> {
                val notificationKey = call.argument<String>("notificationKey")
                val pkg = call.argument<String>("packageName")
                if (PendingIntentCache.tryOpen(notificationKey)) {
                    result.success(true)
                    return
                }
                result.success(launchPackage(pkg))
            }
            "openApp" -> {
                val pkg = call.argument<String>("packageName")
                result.success(launchPackage(pkg))
            }
            else -> {
                result.notImplemented()
            }
        }
    }

    private fun launchPackage(pkg: String?): Boolean {
        if (pkg.isNullOrBlank()) return false
        return try {
            val launchIntent = context.packageManager.getLaunchIntentForPackage(pkg)
            if (launchIntent != null) {
                launchIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                context.startActivity(launchIntent)
                true
            } else {
                false
            }
        } catch (_: Exception) {
            false
        }
    }

    private fun loadInstalledApplications(withIcons: Boolean = true): List<Map<String, Any?>> {
        val pm = context.packageManager
        val mainIntent = Intent(Intent.ACTION_MAIN, null).apply {
            addCategory(Intent.CATEGORY_LAUNCHER)
        }
        val resolveInfos = pm.queryIntentActivities(mainIntent, 0)
        val list = mutableListOf<Map<String, Any?>>()
        val seenPackages = mutableSetOf<String>()

        for (info in resolveInfos) {
            val pkg = info.activityInfo?.packageName ?: continue
            if (pkg == context.packageName || seenPackages.contains(pkg)) continue
            seenPackages.add(pkg)

            val appName = info.loadLabel(pm).toString()
            val iconBytes = if (withIcons) drawableToByteArray(info.loadIcon(pm)) else null
            val appInfo = info.activityInfo.applicationInfo
            val isSystem = (appInfo.flags and ApplicationInfo.FLAG_SYSTEM) != 0
            val category = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                appInfo.category
            } else {
                -1
            }

            list.add(
                mapOf(
                    "packageName" to pkg,
                    "displayName" to appName,
                    "iconBytes" to iconBytes,
                    "isSystemApp" to isSystem,
                    "category" to category
                )
            )
        }

        // Sort alphabetically by app name
        return list.sortedBy { (it["displayName"] as? String)?.lowercase() ?: "" }
    }

    /** Launcher icons for just the given packages; packages without an icon are left out. */
    private fun loadAppIcons(packages: List<String>): Map<String, ByteArray> {
        val pm = context.packageManager
        val icons = mutableMapOf<String, ByteArray>()
        for (pkg in packages.distinct()) {
            try {
                val component = pm.getLaunchIntentForPackage(pkg)?.component
                val drawable = if (component != null) pm.getActivityIcon(component) else pm.getApplicationIcon(pkg)
                drawableToByteArray(drawable)?.let { icons[pkg] = it }
            } catch (_: Exception) {
            }
        }
        return icons
    }

    private fun isPackageInstalled(pkg: String): Boolean = try {
        context.packageManager.getPackageInfo(pkg, 0)
        true
    } catch (_: Exception) {
        false
    }

    private fun drawableToByteArray(drawable: Drawable?): ByteArray? {
        if (drawable == null) return null
        return try {
            val bitmap = when (drawable) {
                is BitmapDrawable -> drawable.bitmap
                else -> {
                    val width = if (drawable.intrinsicWidth > 0) drawable.intrinsicWidth else 96
                    val height = if (drawable.intrinsicHeight > 0) drawable.intrinsicHeight else 96
                    val bmp = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
                    val canvas = Canvas(bmp)
                    drawable.setBounds(0, 0, canvas.width, canvas.height)
                    drawable.draw(canvas)
                    bmp
                }
            }
            val stream = ByteArrayOutputStream()
            // Compress down to 96x96 if too large to avoid method channel buffer overhead
            val scaledBitmap = if (bitmap.width > 128 || bitmap.height > 128) {
                Bitmap.createScaledBitmap(bitmap, 96, 96, true)
            } else {
                bitmap
            }
            scaledBitmap.compress(Bitmap.CompressFormat.PNG, 90, stream)
            stream.toByteArray()
        } catch (e: Exception) {
            null
        }
    }
}
