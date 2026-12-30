package com.notificationhandler.notification_handler

import android.app.Notification
import android.os.Build
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.util.Log
import java.util.concurrent.Executors

/**
 * System-bound service that listens for posted notifications, records triaged
 * and muted notification details locally on-device for the Activity Log, and applies
 * suppression schedules. Notifications silenced inside a rule window are snoozed until
 * the window ends so Android brings the originals back; permanent mutes and eligible
 * ongoing notifications are cancelled. Recognized call notifications are left alone.
 *
 * Runs as an independent Android background service managed by Android system_server.
 * All recorded activity stays strictly in an on-device SQLite database (zero network transmission).
 */
class NotificationHandlerListenerService : NotificationListenerService(), HeldNotificationController {
    companion object {
        private const val TAG = "NotificationHandlerNLS"
        var isConnected: Boolean = false
            private set

        /** The connected listener, used to re-snooze or release held notifications after rule edits. */
        @Volatile
        var controller: HeldNotificationController? = null
            private set
    }

    private lateinit var scheduleStore: NativeScheduleStore
    private val worker = Executors.newSingleThreadExecutor()

    override fun onCreate() {
        super.onCreate()
        scheduleStore = NativeScheduleStore(this)
    }

    override fun onListenerConnected() {
        super.onListenerConnected()
        isConnected = true
        controller = this
        Log.i(TAG, "Notification listener connected successfully.")
        checkHeldAfterConnect()
        QuickMuteWidgetProvider.refreshAll(this)
    }

    override fun onListenerDisconnected() {
        super.onListenerDisconnected()
        isConnected = false
        controller = null
        Log.i(TAG, "Notification listener disconnected.")
        QuickMuteWidgetProvider.refreshAll(this)
    }

    /** True when a chat notification was re-posted because the user sent the latest message. */
    private fun isOwnMessage(extras: android.os.Bundle?, title: String): Boolean {
        if (extras == null) return false
        val selfName = extras.getCharSequence(Notification.EXTRA_SELF_DISPLAY_NAME)?.toString()?.trim()
            ?: if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                (extras.getParcelable(Notification.EXTRA_MESSAGING_PERSON) as? android.app.Person)
                    ?.name?.toString()?.trim()
            } else null
        @Suppress("DEPRECATION")
        val messages = extras.getParcelableArray(Notification.EXTRA_MESSAGES)
        val last = messages?.lastOrNull() as? android.os.Bundle
        if (last != null) {
            // MessagingStyle stores a null sender for messages sent by the user.
            val sender = last.getCharSequence("sender")?.toString()?.trim()
            val senderPerson = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                @Suppress("DEPRECATION")
                (last.getParcelable("sender_person") as? android.app.Person)?.name?.toString()?.trim()
            } else null
            val name = sender?.takeIf { it.isNotEmpty() } ?: senderPerson?.takeIf { it.isNotEmpty() }
            if (name == null) return true
            return !selfName.isNullOrEmpty() && name == selfName
        }
        return !selfName.isNullOrEmpty() && title == selfName
    }

    private fun enqueueWorker(task: () -> Unit) {
        try {
            worker.execute(task)
        } catch (_: java.util.concurrent.RejectedExecutionException) {
            // Service is tearing down; ignore late listener callbacks.
        }
    }

    private data class SenderFields(
        val title: String,
        val conversationTitle: String,
        val subText: String,
        val senderName: String
    )

    private fun extractSenderFields(extras: android.os.Bundle?): SenderFields {
        val rawTitle = extras?.getCharSequence(Notification.EXTRA_TITLE)?.toString()?.trim()
            ?: extras?.getCharSequence(Notification.EXTRA_TITLE_BIG)?.toString()?.trim()
            ?: ""
        val conversationTitle = extras?.getCharSequence(Notification.EXTRA_CONVERSATION_TITLE)?.toString()?.trim()
            ?: ""
        val extraSubText = extras?.getCharSequence(Notification.EXTRA_SUB_TEXT)?.toString()?.trim()
            ?: extras?.getCharSequence(Notification.EXTRA_INFO_TEXT)?.toString()?.trim()
            ?: ""
        val title = rawTitle.ifEmpty { conversationTitle }
        val subText = when {
            conversationTitle.isNotEmpty() && conversationTitle != title -> conversationTitle
            extraSubText.isNotEmpty() -> extraSubText
            else -> ""
        }
        val senderName = rawTitle.ifEmpty { conversationTitle }.ifEmpty { extraSubText }
        return SenderFields(
            title = title,
            conversationTitle = conversationTitle,
            subText = subText,
            senderName = senderName
        )
    }

    private fun extractNotificationText(
        extras: android.os.Bundle?,
        tickerText: String
    ): Triple<String, String, String> {
        val senderFields = extractSenderFields(extras)
        val title = senderFields.title

        val bigText = extras?.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString()?.trim() ?: ""
        val standardText = extras?.getCharSequence(Notification.EXTRA_TEXT)?.toString()?.trim() ?: ""
        val textLines = extras?.getCharSequenceArray(Notification.EXTRA_TEXT_LINES)
            ?.mapNotNull { it?.toString()?.trim() }
            ?.filter { it.isNotEmpty() }
            ?.joinToString("\n")
            ?: ""
        val summaryText = extras?.getCharSequence(Notification.EXTRA_SUMMARY_TEXT)?.toString()?.trim() ?: ""

        val message = when {
            bigText.isNotEmpty() -> bigText
            standardText.isNotEmpty() -> standardText
            textLines.isNotEmpty() -> textLines
            summaryText.isNotEmpty() -> summaryText
            tickerText.isNotEmpty() -> tickerText
            else -> ""
        }

        return Triple(title, message, senderFields.subText)
    }

    internal fun isBackgroundStatus(
        notification: Notification?,
        packageName: String,
        appName: String,
        category: String,
        isGroupSummary: Boolean
    ): Boolean {
        val extras = notification?.extras ?: return false
        val shortcutId = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) notification.shortcutId else null
        val template = extras.getString(Notification.EXTRA_TEMPLATE).orEmpty()
        val fields = listOf(
            Notification.EXTRA_TITLE, Notification.EXTRA_TITLE_BIG, Notification.EXTRA_TEXT,
            Notification.EXTRA_BIG_TEXT, Notification.EXTRA_SUB_TEXT, Notification.EXTRA_INFO_TEXT,
            Notification.EXTRA_SUMMARY_TEXT
        ).map { extras.getCharSequence(it)?.toString().orEmpty() } +
            extras.getCharSequenceArray(Notification.EXTRA_TEXT_LINES).orEmpty().map { it.toString() } +
            listOf(notification.tickerText?.toString().orEmpty())
        return BackgroundStatusFilter.shouldExclude(
            packageName = packageName,
            appName = appName,
            category = category,
            textFields = fields,
            progressIndeterminate = extras.getBoolean(Notification.EXTRA_PROGRESS_INDETERMINATE),
            progressMax = extras.getInt(Notification.EXTRA_PROGRESS_MAX),
            progress = if (extras.containsKey(Notification.EXTRA_PROGRESS)) extras.getInt(Notification.EXTRA_PROGRESS) else null,
            hasConversationOrGroup = isGroupSummary || !shortcutId.isNullOrEmpty() ||
                extras.containsKey(Notification.EXTRA_MESSAGES) ||
                !extras.getCharSequence(Notification.EXTRA_CONVERSATION_TITLE).isNullOrBlank() ||
                template.endsWith("MessagingStyle") || template.endsWith("CallStyle")
        )
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return
        val packageName = sbn.packageName ?: return
        val key = sbn.key ?: return

        // Skip our own notifications
        if (packageName == applicationContext.packageName) return

        val notification = sbn.notification
        val category = notification?.category ?: ""
        val extras = notification?.extras

        if (isCallNotification(category, extras?.containsKey("android.callType") == true)) {
            enqueueWorker { scheduleStore.onHeldNotificationReleased(key) }
            return
        }

        if (sbn.isOngoing) return

        val flags = notification?.flags ?: 0
        val isGroupSummary = (flags and Notification.FLAG_GROUP_SUMMARY) != 0
        val isForeground = (flags and Notification.FLAG_FOREGROUND_SERVICE) != 0
        val canSnooze = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !sbn.isOngoing && !isForeground
        val userId = DualAppDetector.extractUserId(sbn.user)
        val evaluationTimeMs = System.currentTimeMillis()
        val postTime = if (sbn.postTime > 0) sbn.postTime else evaluationTimeMs
        val senderFields = extractSenderFields(extras)

        // Keep the hide and its pending hold visible to Reset All as one operation.
        synchronized(NativeScheduleStore.resetLock) {
            val fast = scheduleStore.evaluateFast(
                packageName = packageName,
                evaluationTimeMs = evaluationTimeMs,
                category = category,
                notificationKey = key,
                canSnooze = canSnooze,
                userId = userId,
                title = senderFields.title,
                conversationTitle = senderFields.conversationTitle,
                subText = senderFields.subText
            )

            if (fast.decision.shouldBlock || fast.decision.isManagedOrOverridden) {
                PendingIntentCache.put(key, packageName, notification?.contentIntent)
            }

            var hiddenAction = NativeScheduleStore.FastHideOutcome.NONE
            if (fast.decision.shouldBlock) {
                val snoozeMs = fast.snoozeDurationMs
                if (snoozeMs != null) {
                    if (snooze(key, snoozeMs)) {
                        hiddenAction = NativeScheduleStore.FastHideOutcome.SNOOZED
                        NativeScheduleStore.pendingHeldKeys[key] = fast.resetGeneration
                    } else {
                        cancelNotification(key)
                        hiddenAction = NativeScheduleStore.FastHideOutcome.CANCELLED
                    }
                } else {
                    cancelNotification(key)
                    hiddenAction = NativeScheduleStore.FastHideOutcome.CANCELLED
                }
            }

            if (userId == 0 &&
                !fast.decision.shouldBlock &&
                !fast.decision.isManagedOrOverridden &&
                !fast.isKnownHeld &&
                NativeScheduleStore.isHeldKeysLoaded
            ) {
                return
            }

            val shortcutId = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                notification?.shortcutId ?: ""
            } else ""
            val tickerText = notification?.tickerText?.toString()?.trim() ?: ""

            // Phase 2 (asynchronous): extract full text, resolve app label, write SQLite, and schedule digest.
            enqueueWorker {
                try {
                    val (title, message, subText) = extractNotificationText(extras, tickerText)
                    val appName = resolveAppName(packageName)
                    synchronized(NativeScheduleStore.resetLock) workerLock@{
                        if (fast.resetGeneration != NativeScheduleStore.resetGeneration) return@workerLock
                        if (userId != 0) {
                            val displayName = if (appName == packageName) "" else appName
                            DualAppDetector.recordDetectedClone(applicationContext, packageName, userId, displayName)
                        }
                        val isSelfMessage = isOwnMessage(extras, title)
                        scheduleStore.recordFastPathNotification(
                            packageName = packageName,
                            postTimeMs = postTime,
                            appName = appName,
                            title = title,
                            message = message,
                            subText = subText,
                            category = category,
                            isGroupSummary = isGroupSummary,
                            notificationKey = key,
                            conversationKey = shortcutId,
                            evaluationTimeMs = evaluationTimeMs,
                            isSelfMessage = isSelfMessage,
                            fast = fast,
                            hiddenAction = hiddenAction,
                            controller = this,
                            userId = userId,
                            conversationTitle = senderFields.conversationTitle,
                            senderName = senderFields.senderName,
                            excludeFromActivity = isBackgroundStatus(notification, packageName, appName, category, isGroupSummary)
                        )
                        NativeScheduleStore.pendingHeldKeys.remove(key, fast.resetGeneration)
                    }
                } catch (error: Exception) {
                    Log.e(TAG, "Failed to process notification; releasing any pending hold", error)
                    synchronized(NativeScheduleStore.resetLock) {
                        if (fast.resetGeneration == NativeScheduleStore.resetGeneration &&
                            NativeScheduleStore.pendingHeldKeys[key] == fast.resetGeneration &&
                            snooze(key, DigestPlanner.RELEASE_NOW_MS)
                        ) {
                            NativeScheduleStore.pendingHeldKeys.remove(key, fast.resetGeneration)
                        }
                    }
                }
            }
        }
    }

    override fun onNotificationRemoved(sbn: StatusBarNotification?, rankingMap: RankingMap?, reason: Int) {
        super.onNotificationRemoved(sbn, rankingMap, reason)
        val key = sbn?.key ?: return
        val shouldForgetInsight = reason != REASON_SNOOZED
        // Snoozing and our own cancels also remove; only the source app removing it counts.
        val shouldRemoveHeld = reason == REASON_APP_CANCEL || reason == REASON_APP_CANCEL_ALL
        if (!shouldForgetInsight && !shouldRemoveHeld) return
        val generation = synchronized(NativeScheduleStore.resetLock) { NativeScheduleStore.resetGeneration }
        enqueueWorker {
            synchronized(NativeScheduleStore.resetLock) {
                if (generation != NativeScheduleStore.resetGeneration) return@synchronized
                if (shouldForgetInsight) {
                    try {
                        NotiflowDatabase.getInstance(applicationContext).forgetInsightNotification(key)
                    } catch (e: Exception) {
                        Log.e(TAG, "Could not update Insights notification state", e)
                    }
                }
                if (shouldRemoveHeld) {
                    scheduleStore.onHeldNotificationRemoved(key)
                }
            }
        }
    }

    override fun snooze(key: String, durationMs: Long): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        return try {
            snoozeNotification(key, durationMs.coerceAtLeast(DigestPlanner.RELEASE_NOW_MS))
            true
        } catch (e: Exception) {
            Log.w(TAG, "Snooze failed for a notification; cancelling instead", e)
            false
        }
    }

    override fun cancel(key: String): Boolean {
        return try {
            cancelNotification(key)
            true
        } catch (_: Exception) {
            false
        }
    }

    /**
     * After a restart or reconnect, forget held items Android no longer has, adopt any
     * unknown snoozed notifications whose package is currently blocked (in case the process
     * died between fast-path `snooze()` and the async DB write), and re-apply rules.
     */
    private fun checkHeldAfterConnect() {
        val generation = synchronized(NativeScheduleStore.resetLock) {
            NativeScheduleStore.resetGeneration
        }
        val present = HashSet<String>()
        val snoozedList = mutableListOf<StatusBarNotification>()
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val snoozed = snoozedNotifications ?: return
                snoozed.forEach {
                    it.key?.let(present::add)
                    snoozedList.add(it)
                }
            }
            val active = activeNotifications ?: return
            active.forEach { it.key?.let(present::add) }
        } catch (e: Exception) {
            Log.w(TAG, "Could not read snoozed notifications", e)
            return
        }
        enqueueWorker {
            synchronized(NativeScheduleStore.resetLock) workerLock@{
                if (generation != NativeScheduleStore.resetGeneration) return@workerLock
                scheduleStore.syncHeldKeysFromDb()
                scheduleStore.dropLostHeld(present)
                adoptOrphanedSnoozed(snoozedList)
                scheduleStore.reconcileHeld(this)
                DigestNotifier.postDueIfScheduled(applicationContext)
                DigestNotifier.rescheduleAll(applicationContext)
            }
        }
    }

    private fun adoptOrphanedSnoozed(snoozedList: List<StatusBarNotification>) {
        for (sbn in snoozedList) {
            val key = sbn.key ?: continue
            val packageName = sbn.packageName ?: continue
            if (packageName == applicationContext.packageName) continue
            if (sbn.isOngoing) continue
            if (scheduleStore.isKeyHeldInDb(key)) continue

            val notification = sbn.notification
            val category = notification?.category ?: ""
            val extras = notification?.extras
            if (isCallNotification(category, extras?.containsKey("android.callType") == true)) continue

            val flags = notification?.flags ?: 0
            val isGroupSummary = (flags and Notification.FLAG_GROUP_SUMMARY) != 0
            val tickerText = notification?.tickerText?.toString()?.trim() ?: ""
            val (title, message, subText) = extractNotificationText(extras, tickerText)
            val appName = resolveAppName(packageName)
            val postTime = if (sbn.postTime > 0) sbn.postTime else System.currentTimeMillis()
            val shortcutId = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                notification?.shortcutId ?: ""
            } else ""
            val userId = DualAppDetector.extractUserId(sbn.user)

            PendingIntentCache.put(key, packageName, notification?.contentIntent)
            scheduleStore.adoptOrphanedSnoozedNotification(
                packageName = packageName,
                postTimeMs = postTime,
                appName = appName,
                title = title,
                message = message,
                subText = subText,
                category = category,
                isGroupSummary = isGroupSummary,
                notificationKey = key,
                conversationKey = shortcutId,
                isSelfMessage = isOwnMessage(extras, title),
                controller = this,
                userId = userId,
                excludeFromActivity = isBackgroundStatus(notification, packageName, appName, category, isGroupSummary)
            )
        }
    }

    override fun onDestroy() {
        worker.shutdown()
        super.onDestroy()
    }

    private fun resolveAppName(packageName: String): String {
        return try {
            val pm = applicationContext.packageManager
            val appInfo = pm.getApplicationInfo(packageName, 0)
            pm.getApplicationLabel(appInfo).toString()
        } catch (_: Exception) {
            packageName
        }
    }
}

