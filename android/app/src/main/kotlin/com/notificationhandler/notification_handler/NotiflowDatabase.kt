package com.notificationhandler.notification_handler

import android.content.ContentValues
import android.content.Context
import net.zetetic.database.DatabaseErrorHandler
import net.zetetic.database.sqlcipher.SQLiteDatabase
import net.zetetic.database.sqlcipher.SQLiteOpenHelper
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

/**
 * On-device SQLite store for the Activity log and Catch-Up Digest rule windows.
 * Nothing here leaves the phone; rows older than [RETENTION_MS] are pruned.
 */
class NotiflowDatabase private constructor(context: Context, prepared: PreparedDatabase) :
    SQLiteOpenHelper(
        context.applicationContext, prepared.name, prepared.password, null, DB_VERSION, 0,
        DatabaseErrorHandler { _, error -> throw error }, null, false
    ) {

    internal constructor(context: Context, databaseName: String = DB_NAME) :
        this(context, EncryptedDatabase.prepare(context, databaseName))

    private val sensitiveRepeats = SensitiveRepeatCache()

    companion object {
        const val DB_NAME = "notiflow.db"
        private const val DB_VERSION = 11
        const val RETENTION_MS = 30L * 24 * 60 * 60 * 1000
        private const val MAX_TEXT_LENGTH = 1000
        /** A group summary posted this close to a real message of the same app repeats it. */
        const val SUMMARY_SIBLING_MS = 5_000L
        private val PRIORITY_CATEGORIES = setOf("msg", "call", "email", "reminder", "alarm", "event")

        @Volatile
        private var instance: NotiflowDatabase? = null

        fun getInstance(context: Context): NotiflowDatabase =
            instance ?: synchronized(this) {
                instance ?: NotiflowDatabase(context).also { instance = it }
            }

        const val DELIVERY_SNOOZED = "snoozed"
        const val DELIVERY_RELEASED = "released"
        const val DELIVERY_REMOVED = "removed"
        const val DIGEST_SHOWN = 1
        const val DIGEST_SKIPPED = 2
        const val MAX_HELD_TOTAL = 200
        const val MAX_HELD_PER_PACKAGE = 50
        val ACTIVITY_CLEAR_SCOPES = setOf("all", "digest", "history", "silenced", "allowed")

        fun isPriority(category: String, conversationKey: String): Boolean =
            conversationKey.isNotBlank() || PRIORITY_CATEGORIES.contains(category.lowercase())
    }

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL(
            """
            CREATE TABLE notification_events (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                package_name TEXT NOT NULL,
                user_id INTEGER NOT NULL DEFAULT 0,
                app_name TEXT,
                title TEXT,
                message TEXT,
                sub_text TEXT,
                category TEXT,
                post_time_ms INTEGER NOT NULL,
                notification_key TEXT,
                conversation_key TEXT,
                action TEXT NOT NULL,
                reason TEXT,
                rule_name TEXT,
                time_window TEXT,
                window_id INTEGER,
                is_group_summary INTEGER NOT NULL DEFAULT 0,
                delivery TEXT,
                history_only INTEGER NOT NULL DEFAULT 0,
                digest_revision INTEGER NOT NULL DEFAULT 1,
                digest_read INTEGER NOT NULL DEFAULT 0,
                activity_revision INTEGER NOT NULL DEFAULT 1,
                suppressed_summary_revision INTEGER,
                is_important INTEGER NOT NULL DEFAULT 0,
                importance_reason TEXT NOT NULL DEFAULT '',
                sender_name TEXT NOT NULL DEFAULT '',
                backup_id TEXT NOT NULL UNIQUE
            )
            """.trimIndent()
        )
        db.execSQL(
            """
            CREATE TABLE rule_windows (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                package_name TEXT NOT NULL,
                user_id INTEGER NOT NULL DEFAULT 0,
                app_name TEXT,
                rule_name TEXT,
                start_ms INTEGER NOT NULL,
                end_ms INTEGER NOT NULL,
                reviewed INTEGER NOT NULL DEFAULT 0,
                digest_posted INTEGER NOT NULL DEFAULT 0,
                backup_id TEXT NOT NULL UNIQUE
            )
            """.trimIndent()
        )
        db.execSQL("CREATE INDEX idx_events_time ON notification_events(post_time_ms)")
        db.execSQL("CREATE INDEX idx_events_package ON notification_events(package_name)")
        db.execSQL("CREATE INDEX idx_events_window ON notification_events(window_id)")
        db.execSQL("CREATE INDEX idx_windows_package_end ON rule_windows(package_name, end_ms)")
        createHeldTable(db)
        createInsightsTables(db)
        createPrivacySettingsTable(db)
        createActivityRevisionTrigger(db)
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
        if (oldVersion < 2) {
            db.execSQL("ALTER TABLE notification_events ADD COLUMN delivery TEXT")
            createHeldTable(db)
        }
        if (oldVersion < 3) {
            db.execSQL("ALTER TABLE notification_events ADD COLUMN history_only INTEGER NOT NULL DEFAULT 0")
        }
        if (oldVersion < 4) createInsightsTables(db)
        if (oldVersion < 5) {
            for (table in listOf("notification_events", "rule_windows")) {
                db.execSQL("ALTER TABLE $table ADD COLUMN backup_id TEXT")
                db.execSQL("UPDATE $table SET backup_id = lower(hex(randomblob(16)))")
                db.execSQL("CREATE UNIQUE INDEX idx_${table}_backup_id ON $table(backup_id)")
            }
        }
        if (oldVersion < 6) {
            db.execSQL("ALTER TABLE notification_events ADD COLUMN digest_revision INTEGER NOT NULL DEFAULT 1")
            db.execSQL("ALTER TABLE notification_events ADD COLUMN digest_read INTEGER NOT NULL DEFAULT 0")
            db.execSQL("UPDATE notification_events SET digest_read = 1 WHERE window_id IN (SELECT id FROM rule_windows WHERE reviewed = 1)")
        }
        if (oldVersion < 7) {
            createHeldTable(db)
            for (table in listOf("notification_events", "rule_windows", "held_notifications")) {
                val exists = db.rawQuery("PRAGMA table_info($table)", null).use { cursor ->
                    var found = false
                    while (cursor.moveToNext()) {
                        if (cursor.getString(1) == "user_id") found = true
                    }
                    found
                }
                if (!exists) db.execSQL("ALTER TABLE $table ADD COLUMN user_id INTEGER NOT NULL DEFAULT 0")
            }
        }
        if (oldVersion < 8) {
            db.execSQL("ALTER TABLE notification_events ADD COLUMN activity_revision INTEGER NOT NULL DEFAULT 1")
            createActivityRevisionTrigger(db)
        }
        if (oldVersion < 9) {
            db.execSQL("ALTER TABLE notification_events ADD COLUMN suppressed_summary_revision INTEGER")
        }
        if (oldVersion < 11) {
            createPrivacySettingsTable(db)
            ensureNotificationEventColumns(db)
        }
    }

    private fun ensureNotificationEventColumns(db: SQLiteDatabase) {
        val existing = mutableSetOf<String>()
        db.rawQuery("PRAGMA table_info(notification_events)", null).use { cursor ->
            while (cursor.moveToNext()) {
                existing.add(cursor.getString(1))
            }
        }
        if ("is_important" !in existing) {
            db.execSQL("ALTER TABLE notification_events ADD COLUMN is_important INTEGER NOT NULL DEFAULT 0")
        }
        if ("importance_reason" !in existing) {
            db.execSQL("ALTER TABLE notification_events ADD COLUMN importance_reason TEXT NOT NULL DEFAULT ''")
        }
        if ("sender_name" !in existing) {
            db.execSQL("ALTER TABLE notification_events ADD COLUMN sender_name TEXT NOT NULL DEFAULT ''")
        }
    }

    private fun createActivityRevisionTrigger(db: SQLiteDatabase) {
        db.execSQL(
            """CREATE TRIGGER initialize_activity_revision AFTER INSERT ON notification_events
                BEGIN
                    UPDATE notification_events SET activity_revision = abs(random() % 4611686018427387903) + 1 WHERE id = NEW.id;
                END""".trimIndent()
        )
        db.execSQL(
            """CREATE TRIGGER update_activity_revision AFTER UPDATE OF
                package_name, user_id, app_name, title, message, sub_text, category,
                post_time_ms, notification_key, conversation_key, action, reason,
                rule_name, time_window, window_id, is_group_summary, delivery,
                history_only, digest_revision, digest_read, backup_id ON notification_events
                BEGIN
                    UPDATE notification_events SET activity_revision = activity_revision + 1 WHERE id = NEW.id;
                END""".trimIndent()
        )
    }

    private fun createInsightsTables(db: SQLiteDatabase) {
        db.execSQL("CREATE TABLE insight_hours (package_name TEXT NOT NULL, app_name TEXT NOT NULL, hour_ms INTEGER NOT NULL, allowed INTEGER NOT NULL DEFAULT 0, silenced INTEGER NOT NULL DEFAULT 0, PRIMARY KEY(package_name, hour_ms))")
        db.execSQL("CREATE TABLE insight_active (notification_key TEXT PRIMARY KEY, seen_ms INTEGER NOT NULL)")
        db.execSQL("CREATE TABLE insight_summaries (package_name TEXT NOT NULL, post_ms INTEGER NOT NULL, hour_ms INTEGER NOT NULL, action TEXT NOT NULL)")
        db.execSQL("CREATE TABLE insight_coverage (start_ms INTEGER NOT NULL, end_ms INTEGER)")
        db.execSQL("CREATE TABLE insight_settings (id INTEGER PRIMARY KEY CHECK(id = 1), enabled INTEGER NOT NULL)")
        db.execSQL("INSERT INTO insight_settings(id, enabled) VALUES(1, 1)")
        db.execSQL("INSERT INTO insight_coverage(start_ms) VALUES(?)", arrayOf(System.currentTimeMillis()))
    }

    private fun createPrivacySettingsTable(db: SQLiteDatabase) {
        db.execSQL(
            "CREATE TABLE IF NOT EXISTS privacy_settings (" +
                "id INTEGER PRIMARY KEY CHECK(id = 1), " +
                "sensitive_content_protection_enabled INTEGER NOT NULL DEFAULT 1)"
        )
        db.execSQL(
            "INSERT OR IGNORE INTO privacy_settings(id, sensitive_content_protection_enabled) VALUES(1, 1)"
        )
    }

    /**
     * Notifications currently snoozed by Notiflow, so a returning original is recognised
     * (let through, not logged again) and held items can be re-snoozed after rule edits.
     */
    private fun createHeldTable(db: SQLiteDatabase) {
        db.execSQL(
            """
            CREATE TABLE IF NOT EXISTS held_notifications (
                notification_key TEXT PRIMARY KEY,
                package_name TEXT NOT NULL,
                user_id INTEGER NOT NULL DEFAULT 0,
                window_id INTEGER,
                release_at_ms INTEGER NOT NULL
            )
            """.trimIndent()
        )
    }

    override fun onOpen(db: SQLiteDatabase) {
        super.onOpen(db)
        db.execSQL("CREATE TABLE IF NOT EXISTS migration_state (name TEXT PRIMARY KEY)")
        ensureNotificationEventColumns(db)
    }

    data class EventInput(
        val packageName: String,
        val appName: String,
        val title: String,
        val message: String,
        val subText: String,
        val category: String,
        val postTimeMs: Long,
        val notificationKey: String,
        val conversationKey: String,
        val isBlocked: Boolean,
        val reason: String,
        val ruleName: String?,
        val timeWindow: String?,
        val isGroupSummary: Boolean,
        val isHistoryOnly: Boolean = false,
        val userId: Int = 0,
        val senderName: String = ""
    )

    /**
     * Returns the id of the window for [packageName] that overlaps [startMs]..[endMs],
     * updating its bounds to the latest rule state, or creates a new one.
     * Windows whose end-of-rule notification was already handled are never reused, so a rule
     * extended after it ended gets a new window (starting where the old one ended) and its own
     * notification.
     */
    @Synchronized
    fun upsertWindow(packageName: String, appName: String, ruleName: String?, startMs: Long, endMs: Long, userId: Int = 0): Long {
        val db = writableDatabase
        val handledEnd = db.rawQuery(
            "SELECT MAX(end_ms) FROM rule_windows WHERE package_name = ? AND user_id = ? AND start_ms <= ? AND end_ms >= ? " +
                "AND digest_posted != 0",
            arrayOf(packageName, userId.toString(), endMs.toString(), startMs.toString())
        ).use { c -> if (c.moveToFirst() && !c.isNull(0)) c.getLong(0) else null }
        val effectiveStart = if (handledEnd != null) minOf(endMs, maxOf(startMs, handledEnd)) else startMs
        db.rawQuery(
            "SELECT id, start_ms FROM rule_windows WHERE package_name = ? AND user_id = ? AND start_ms <= ? AND end_ms >= ? " +
                "AND digest_posted = 0 ORDER BY end_ms DESC LIMIT 1",
            arrayOf(packageName, userId.toString(), endMs.toString(), startMs.toString())
        ).use { c ->
            if (c.moveToFirst()) {
                val id = c.getLong(0)
                val existingStart = c.getLong(1)
                val values = ContentValues().apply {
                    put("start_ms", minOf(existingStart, effectiveStart))
                    put("end_ms", endMs)
                    if (appName.isNotBlank()) put("app_name", appName)
                    if (!ruleName.isNullOrBlank()) put("rule_name", ruleName)
                }
                db.update("rule_windows", values, "id = ?", arrayOf(id.toString()))
                return id
            }
        }
        val values = ContentValues().apply {
            put("package_name", packageName)
            put("user_id", userId)
            put("app_name", appName)
            put("rule_name", ruleName)
            put("start_ms", effectiveStart)
            put("end_ms", endMs)
            put("backup_id", UUID.randomUUID().toString())
        }
        return db.insertOrThrow("rule_windows", null, values)
    }

    /**
     * Inserts an event. Inside a digest window, a repeat of the same notification key or
     * conversation updates the existing row so digest counts stay unique.
     * Returns false when the event was dropped as a rapid duplicate.
     */
    @Synchronized
    fun recordEvent(input: EventInput, windowId: Long?, dedupWindowMs: Long): Boolean {
        val db = writableDatabase
        val outcome: RecordOutcome
        db.beginTransaction()
        try {
            outcome = recordEventInTransaction(db, input, windowId, dedupWindowMs)
            if (outcome.recorded) recordInsight(db, input)
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
        outcome.invalidatedId?.let(sensitiveRepeats::remove)
        if (outcome.insertedId != null && outcome.digest != null) {
            sensitiveRepeats.put(outcome.insertedId, outcome.digest)
        }
        return outcome.recorded
    }

    @Synchronized
    fun recordInsightOnly(input: EventInput) {
        val db = writableDatabase
        db.beginTransaction()
        try {
            recordInsight(db, input)
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    private data class RecordOutcome(
        val recorded: Boolean,
        val insertedId: Long? = null,
        val digest: ByteArray? = null,
        val invalidatedId: Long? = null
    )

    private fun recordEventInTransaction(db: SQLiteDatabase, input: EventInput, windowId: Long?, dedupWindowMs: Long): RecordOutcome {
        val protectionEnabled = sensitiveContentProtectionEnabled(db)
        val sensitive = protectionEnabled &&
            SensitiveContent.containsSensitiveContent(input.title, input.message, input.subText)
        val digest = if (sensitive && input.notificationKey.isNotBlank()) {
            sensitiveRepeats.fingerprint(input.title, input.message, input.subText)
        } else null
        val storedTitle = if (sensitive) {
            SensitiveContent.redactTitle(input.title).take(MAX_TEXT_LENGTH)
        } else {
            input.title.take(MAX_TEXT_LENGTH)
        }
        val storedMessage = if (sensitive) {
            SensitiveContent.HIDDEN
        } else {
            NotificationMessagePadding.clean(input.message).take(MAX_TEXT_LENGTH)
        }
        val values = ContentValues().apply {
            put("package_name", input.packageName)
            put("user_id", input.userId)
            put("app_name", input.appName)
            put("title", storedTitle)
            put("message", storedMessage)
            put("sub_text", if (sensitive) SensitiveContent.HIDDEN else input.subText.take(MAX_TEXT_LENGTH))
            put("category", input.category)
            put("post_time_ms", input.postTimeMs)
            put("notification_key", input.notificationKey)
            put("conversation_key", input.conversationKey)
            put("action", if (input.isBlocked) "silenced" else "allowed")
            put("reason", input.reason)
            put("rule_name", input.ruleName)
            put("time_window", input.timeWindow)
            if (windowId != null) put("window_id", windowId) else putNull("window_id")
            put("is_group_summary", if (input.isGroupSummary) 1 else 0)
            put("history_only", if (input.isHistoryOnly) 1 else 0)
            put(
                "sender_name",
                (if (sensitive && input.senderName.isNotBlank() &&
                    input.senderName == input.subText && input.senderName != input.title
                ) "" else if (sensitive) SensitiveContent.redactTitle(input.senderName) else input.senderName)
                    .take(MAX_TEXT_LENGTH)
            )
        }

        if (input.isGroupSummary && hasMessageSibling(db, input.packageName, input.userId, input.postTimeMs)) return RecordOutcome(false)

        if (windowId != null && (input.notificationKey.isNotBlank() || input.conversationKey.isNotBlank())) {
            val existingId = findWindowDuplicate(db, windowId, input)
            if (existingId != null) {
                val identical = db.rawQuery(
                    "SELECT notification_key, conversation_key, category, is_group_summary, title, message, sub_text, post_time_ms " +
                        "FROM notification_events WHERE id = ?",
                    arrayOf(existingId.toString())
                ).use { cursor ->
                    if (!cursor.moveToFirst()) false else {
                        val sameIdentity = (cursor.getString(0) ?: "") == input.notificationKey &&
                            (cursor.getString(1) ?: "") == input.conversationKey &&
                            (cursor.getString(2) ?: "") == input.category &&
                            (cursor.getInt(3) != 0) == input.isGroupSummary
                        val sameContent = if (sensitive) {
                            digest != null && sensitiveRepeats.matches(existingId, digest)
                        } else {
                            (cursor.getString(4) ?: "") == input.title.take(MAX_TEXT_LENGTH) &&
                                NotificationMessagePadding.clean(cursor.getString(5) ?: "").take(MAX_TEXT_LENGTH) == storedMessage &&
                                (cursor.getString(6) ?: "") == input.subText.take(MAX_TEXT_LENGTH)
                        }
                        val withinWindow = kotlin.math.abs(input.postTimeMs - cursor.getLong(7)) <= dedupWindowMs
                        sameIdentity && sameContent && withinWindow
                    }
                }
                if (identical) return RecordOutcome(false)
                // Capture source belongs to the original row, not today's app mode.
                values.remove("history_only")
                db.update("notification_events", values, "id = ?", arrayOf(existingId.toString()))
                db.execSQL("UPDATE notification_events SET digest_revision = digest_revision + 1, digest_read = 0 WHERE id = ?", arrayOf(existingId))
                db.execSQL("UPDATE rule_windows SET reviewed = 0 WHERE id = ?", arrayOf(windowId))
                return RecordOutcome(true, insertedId = existingId, digest = digest, invalidatedId = existingId)
            }
        }

        if (digest != null && !input.isGroupSummary) {
            val windowClause = if (windowId == null) "window_id IS NULL" else "window_id = ?"
            val args = mutableListOf(
                input.packageName,
                input.userId.toString(),
                if (input.isBlocked) "silenced" else "allowed",
                input.notificationKey,
                (input.postTimeMs - dedupWindowMs).toString(),
                (input.postTimeMs + dedupWindowMs).toString()
            )
            if (windowId != null) args.add(windowId.toString())
            db.rawQuery(
                "SELECT id FROM notification_events WHERE package_name = ? AND user_id = ? AND action = ? " +
                    "AND notification_key = ? AND post_time_ms BETWEEN ? AND ? AND $windowClause " +
                    "ORDER BY post_time_ms DESC, id DESC LIMIT 256",
                args.toTypedArray()
            ).use { cursor ->
                while (cursor.moveToNext()) {
                    if (sensitiveRepeats.matches(cursor.getLong(0), digest)) return RecordOutcome(false)
                }
            }
        }

        // Drop rapid repeats of the exact same notification (or its group summary).
        db.rawQuery(
            "SELECT title, message, post_time_ms, notification_key, window_id FROM notification_events WHERE package_name = ? AND user_id = ? AND action = ? " +
                "ORDER BY post_time_ms DESC, id DESC LIMIT 1",
            arrayOf(input.packageName, input.userId.toString(), if (input.isBlocked) "silenced" else "allowed")
        ).use { c ->
            if (c.moveToFirst()) {
                val withinWindow = kotlin.math.abs(input.postTimeMs - c.getLong(2)) <= dedupWindowMs
                val sameContent = (c.getString(0) ?: "") == input.title &&
                    NotificationMessagePadding.clean(c.getString(1) ?: "").take(MAX_TEXT_LENGTH) == storedMessage
                val sameKey = input.notificationKey.isBlank() || (c.getString(3) ?: "").isBlank() ||
                    input.notificationKey == c.getString(3)
                val sameWindow = if (windowId == null) c.isNull(4) else !c.isNull(4) && c.getLong(4) == windowId
                if (withinWindow && sameWindow && sameKey && ((!sensitive && sameContent) || input.isGroupSummary)) {
                    return RecordOutcome(false)
                }
            }
        }

        values.put("backup_id", UUID.randomUUID().toString())
        val id = db.insertOrThrow("notification_events", null, values)
        if (windowId != null && !input.isGroupSummary) {
            db.execSQL("UPDATE rule_windows SET reviewed = 0 WHERE id = ?", arrayOf(windowId))
        }
        return RecordOutcome(true, insertedId = id, digest = digest)
    }

    private fun recordInsight(db: SQLiteDatabase, input: EventInput) {
        if (!insightsEnabled(db)) return
        val now = System.currentTimeMillis()
        if (!input.isGroupSummary) {
            db.rawQuery(
                "SELECT rowid, hour_ms, action FROM insight_summaries WHERE package_name = ? AND post_ms BETWEEN ? AND ?",
                arrayOf(input.packageName, (input.postTimeMs - SUMMARY_SIBLING_MS).toString(), (input.postTimeMs + SUMMARY_SIBLING_MS).toString())
            ).use { cursor ->
                while (cursor.moveToNext()) {
                    val column = if (cursor.getString(2) == "silenced") "silenced" else "allowed"
                    db.execSQL(
                        "UPDATE insight_hours SET $column = MAX(0, $column - 1) WHERE package_name = ? AND hour_ms = ?",
                        arrayOf<Any>(input.packageName, cursor.getLong(1))
                    )
                    db.delete("insight_summaries", "rowid = ?", arrayOf(cursor.getLong(0).toString()))
                }
            }
        }
        if (input.notificationKey.isNotBlank()) {
            val values = ContentValues().apply {
                put("notification_key", insightKey(input.notificationKey))
                put("seen_ms", now)
            }
            if (db.insertWithOnConflict("insight_active", null, values, SQLiteDatabase.CONFLICT_IGNORE) == -1L) return
        }
        val offset = java.util.TimeZone.getDefault().getOffset(now).toLong()
        val hour = Math.floorDiv(now + offset, 3_600_000L) * 3_600_000L - offset
        db.execSQL(
            "INSERT OR IGNORE INTO insight_hours(package_name, app_name, hour_ms) VALUES(?, ?, ?)",
            arrayOf<Any>(input.packageName, input.appName, hour)
        )
        val column = if (input.isBlocked) "silenced" else "allowed"
        db.execSQL(
            "UPDATE insight_hours SET $column = $column + 1, app_name = ? WHERE package_name = ? AND hour_ms = ?",
            arrayOf<Any>(input.appName, input.packageName, hour)
        )
        if (input.isGroupSummary) {
            db.execSQL(
                "INSERT INTO insight_summaries(package_name, post_ms, hour_ms, action) VALUES(?, ?, ?, ?)",
                arrayOf<Any>(input.packageName, input.postTimeMs, hour, column)
            )
        }
    }

    private fun insightsEnabled(db: SQLiteDatabase): Boolean =
        db.rawQuery("SELECT enabled FROM insight_settings WHERE id = 1", null).use {
            check(it.moveToFirst()) { "Insights settings missing" }
            it.getInt(0) == 1
        }

    private fun insightKey(key: String): String =
        java.security.MessageDigest.getInstance("SHA-256")
            .digest(key.toByteArray(Charsets.UTF_8))
            .joinToString("") { "%02x".format(it.toInt() and 0xff) }

    @Synchronized
    fun forgetInsightNotification(key: String) {
        writableDatabase.delete("insight_active", "notification_key = ?", arrayOf(insightKey(key)))
    }

    @Synchronized
    fun isInsightsCollectionEnabled(): Boolean = insightsEnabled(readableDatabase)

    @Synchronized
    fun setInsightsEnabled(enabled: Boolean) {
        val db = writableDatabase
        db.beginTransaction()
        try {
            if (insightsEnabled(db) != enabled) {
                val now = System.currentTimeMillis()
                db.execSQL("UPDATE insight_settings SET enabled = ? WHERE id = 1", arrayOf(if (enabled) 1 else 0))
                if (enabled) db.execSQL("INSERT INTO insight_coverage(start_ms) VALUES(?)", arrayOf(now))
                else db.execSQL("UPDATE insight_coverage SET end_ms = ? WHERE end_ms IS NULL", arrayOf(now))
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    private fun sensitiveContentProtectionEnabled(db: SQLiteDatabase): Boolean =
        db.rawQuery(
            "SELECT sensitive_content_protection_enabled FROM privacy_settings WHERE id = 1",
            null
        ).use {
            if (it.moveToFirst()) it.getInt(0) == 1 else true
        }

    @Synchronized
    fun isSensitiveContentProtectionEnabled(): Boolean =
        sensitiveContentProtectionEnabled(readableDatabase)

    @Synchronized
    fun setSensitiveContentProtectionEnabled(enabled: Boolean) {
        writableDatabase.execSQL(
            "INSERT OR REPLACE INTO privacy_settings(id, sensitive_content_protection_enabled) VALUES(1, ?)",
            arrayOf(if (enabled) 1 else 0)
        )
    }

    @Synchronized
    fun clearInsights() {
        val db = writableDatabase
        db.beginTransaction()
        try {
            db.delete("insight_hours", null, null)
            db.delete("insight_summaries", null, null)
            db.delete("insight_coverage", null, null)
            if (insightsEnabled(db)) {
                db.execSQL("INSERT INTO insight_coverage(start_ms) VALUES(?)", arrayOf(System.currentTimeMillis()))
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    @Synchronized
    fun getInsightsJson(): String {
        val db = readableDatabase
        val cutoff = System.currentTimeMillis() - RETENTION_MS
        val buckets = JSONArray()
        db.rawQuery("SELECT package_name, app_name, hour_ms, allowed, silenced FROM insight_hours WHERE hour_ms >= ? ORDER BY hour_ms", arrayOf((cutoff - 3_600_000L).toString())).use { c ->
            while (c.moveToNext()) buckets.put(JSONObject().apply {
                put("packageName", c.getString(0))
                put("appName", c.getString(1))
                put("hourMs", c.getLong(2))
                put("allowed", c.getInt(3))
                put("silenced", c.getInt(4))
            })
        }
        val coverage = JSONArray()
        db.rawQuery("SELECT start_ms, end_ms FROM insight_coverage WHERE end_ms IS NULL OR end_ms >= ? ORDER BY start_ms", arrayOf(cutoff.toString())).use { c ->
            while (c.moveToNext()) coverage.put(JSONObject().apply {
                put("startMs", c.getLong(0))
                if (!c.isNull(1)) put("endMs", c.getLong(1))
            })
        }
        return JSONObject().put("enabled", insightsEnabled(db)).put("buckets", buckets).put("coverage", coverage).toString()
    }

    /**
     * Captures only explicitly requested backup sections. This does not prune,
     * modify coverage or export held-notification state.
     */
    private fun activityProfileKey(packageName: String, userId: Int): String =
        if (userId == 0) packageName.lowercase() else "${packageName.lowercase()}#$userId"

    @Synchronized
    fun getBackupSnapshot(categories: Set<String>, includeInsights: Boolean, nowMs: Long): String {
        require(categories.all { it in setOf("history", "digest", "silenced", "allowed") }) {
            "Unknown Activity backup category"
        }
        val db = writableDatabase
        val cutoff = nowMs - RETENTION_MS
        val snapshot = JSONObject()
        db.beginTransaction()
        try {
            if (categories.isNotEmpty()) {
                val events = JSONArray()
                val windows = JSONArray()
                val includedWindows = mutableSetOf<String>()
                val ranges = mutableMapOf<Triple<String, Int, String>, Pair<Long, Long>>()
                db.rawQuery(
                    "SELECT e.backup_id, e.package_name, e.app_name, e.title, e.message, e.sub_text, " +
                        "e.category, e.post_time_ms, e.action, e.reason, e.rule_name, e.time_window, " +
                        "e.conversation_key, e.history_only, e.is_group_summary, e.delivery, " +
                        "w.backup_id, w.app_name, w.rule_name, w.start_ms, w.end_ms, " +
                        "CASE WHEN EXISTS (SELECT 1 FROM notification_events unread WHERE unread.window_id = w.id AND unread.is_group_summary = 0 AND unread.digest_read = 0) THEN 0 ELSE 1 END, e.digest_read, e.user_id, w.user_id " +
                        "FROM notification_events e LEFT JOIN rule_windows w ON e.window_id = w.id " +
                        "WHERE e.post_time_ms >= ? AND e.post_time_ms <= ? " +
                        "AND (e.is_group_summary = 0 OR e.suppressed_summary_revision IS NULL OR e.suppressed_summary_revision != e.activity_revision) " +
                        "ORDER BY e.post_time_ms, e.id",
                    arrayOf(cutoff.toString(), nowMs.toString())
                ).use { cursor ->
                    while (cursor.moveToNext()) {
                        val history = cursor.getInt(13) != 0
                        val summary = cursor.getInt(14) != 0
                        val digest = !cursor.isNull(16) &&
                            cursor.getLong(20) <= nowMs - 60_000L &&
                            cursor.getString(8) == "silenced" && !summary
                        val memberships = buildSet {
                            if ("history" in categories && history) add("history")
                            if ("silenced" in categories && cursor.getString(8) == "silenced") add("silenced")
                            if ("allowed" in categories && cursor.getString(8) == "allowed") add("allowed")
                            if ("digest" in categories && digest) add("digest")
                        }
                        if (memberships.isEmpty()) continue
                        val timestamp = cursor.getLong(7)
                        val eventUserId = cursor.getInt(23)
                        for (category in memberships) {
                            val key = Triple(cursor.getString(1), eventUserId, category)
                            val previous = ranges[key]
                            ranges[key] = if (previous == null) timestamp to timestamp
                                else minOf(previous.first, timestamp) to maxOf(previous.second, timestamp)
                        }
                        val event = JSONObject().apply {
                            put("id", cursor.getString(0))
                            put("packageName", cursor.getString(1))
                            put("userId", eventUserId)
                            put("appName", cursor.getString(2) ?: "")
                            put("title", cursor.getString(3) ?: "")
                            put("message", cursor.getString(4) ?: "")
                            put("subText", cursor.getString(5) ?: "")
                            put("category", cursor.getString(6) ?: "")
                            put("timestampMs", cursor.getLong(7))
                            put("action", cursor.getString(8))
                            put("reason", cursor.getString(9) ?: "")
                            put("ruleName", cursor.getString(10) ?: "")
                            put("timeWindow", cursor.getString(11) ?: "")
                            put("conversationKey", cursor.getString(12) ?: "")
                            put("historyOnly", history)
                            put("groupSummary", summary)
                            if (!cursor.isNull(15)) put("delivery", cursor.getString(15))
                        }
                        if ("digest" in categories && digest) {
                            val id = cursor.getString(16)
                            event.put("windowId", id)
                            event.put("digestRead", cursor.getInt(22) != 0)
                            if (includedWindows.add(id)) {
                                windows.put(JSONObject().apply {
                                    put("id", id)
                                    put("packageName", cursor.getString(1))
                                    put("userId", cursor.getInt(24))
                                    put("appName", cursor.getString(17) ?: "")
                                    put("ruleName", cursor.getString(18) ?: "")
                                    put("startMs", cursor.getLong(19))
                                    put("endMs", cursor.getLong(20))
                                    put("reviewed", cursor.getInt(21) != 0)
                                })
                            }
                        }
                        events.put(event)
                    }
                }
                val rangeJson = JSONArray()
                for ((key, range) in ranges.entries.sortedWith(compareBy({ it.key.first }, { it.key.second }, { it.key.third }))) {
                    rangeJson.put(JSONObject().put("packageName", key.first).put("userId", key.second).put("category", key.third)
                        .put("startMs", range.first).put("endMs", range.second))
                }
                snapshot.put("activity", JSONObject()
                    .put("categories", JSONArray(categories.sorted()))
                    .put("ranges", rangeJson)
                    .put("events", events)
                    .put("windows", windows))
            }
            if (includeInsights) {
                val buckets = JSONArray()
                db.rawQuery(
                    "SELECT package_name, app_name, hour_ms, allowed, silenced FROM insight_hours " +
                        "WHERE hour_ms >= ? AND hour_ms <= ? ORDER BY hour_ms",
                    arrayOf((cutoff - 3_600_000L).toString(), nowMs.toString())
                ).use { cursor ->
                    while (cursor.moveToNext()) buckets.put(JSONObject().apply {
                        put("packageName", cursor.getString(0))
                        put("appName", cursor.getString(1))
                        put("hourMs", cursor.getLong(2))
                        put("allowed", cursor.getInt(3))
                        put("silenced", cursor.getInt(4))
                    })
                }
                val coverage = JSONArray()
                db.rawQuery(
                    "SELECT start_ms, end_ms FROM insight_coverage WHERE start_ms <= ? " +
                        "AND (end_ms IS NULL OR end_ms >= ?) ORDER BY start_ms",
                    arrayOf(nowMs.toString(), cutoff.toString())
                ).use { cursor ->
                    while (cursor.moveToNext()) coverage.put(JSONObject().apply {
                        put("startMs", maxOf(cutoff, cursor.getLong(0)))
                        put("endMs", if (cursor.isNull(1)) nowMs else minOf(nowMs, cursor.getLong(1)))
                    })
                }
                snapshot.put("insights", JSONObject().put("buckets", buckets).put("coverage", coverage))
            }
            db.setTransactionSuccessful()
            return snapshot.toString()
        } finally {
            db.endTransaction()
        }
    }

    /**
     * Restores user-selected optional data in one SQLite transaction. Imported
     * events never pass through recordEvent, so they cannot affect Insights or
     * schedule/replay notifications.
     */
    @Synchronized
    fun restoreBackupSnapshot(
        snapshotJson: String,
        activityPackages: Set<String>,
        activityCategories: Set<String>,
        activityReplace: Boolean,
        insightsPackages: Set<String>,
        insightsReplace: Boolean,
        nowMs: Long
    ): JSONObject {
        sensitiveRepeats.clear()
        require(activityCategories.all { it in setOf("history", "digest", "silenced", "allowed") }) {
            "Unknown Activity backup category"
        }
        val snapshot = JSONObject(snapshotJson)
        val cutoff = nowMs - RETENTION_MS
        val db = writableDatabase
        val restored = JSONObject()
        val activity = snapshot.optJSONObject("activity")
        val insightData = snapshot.optJSONObject("insights")
        db.beginTransaction()
        try {
            var importedEvents = 0
            var skippedEvents = 0
            var oldEvents = 0
            var importedWindows = 0
            var importedBuckets = 0
            var skippedBuckets = 0
            var oldBuckets = 0
            var skippedCoverage = 0

            if (activity != null && activityCategories.isNotEmpty()) {
                val normalizedActivityKeys = activityPackages.map { it.lowercase() }.toSet()
                val ranges = activity.optJSONArray("ranges") ?: JSONArray()
                if (activityReplace) {
                    for (i in 0 until ranges.length()) {
                        val range = ranges.getJSONObject(i)
                        val category = range.getString("category")
                        if (category !in activityCategories) continue
                        if (!range.has("userId") || range.isNull("userId")) {
                            throw IllegalArgumentException(
                                "Legacy Activity ranges without profile metadata cannot safely replace existing data. Use Merge instead."
                            )
                        }
                        if (range.getInt("userId") < 0) {
                            throw IllegalArgumentException("Invalid Activity range profile")
                        }
                    }
                    for (i in 0 until ranges.length()) {
                        val range = ranges.getJSONObject(i)
                        val pkg = range.getString("packageName")
                        val category = range.getString("category")
                        val start = range.getLong("startMs")
                        val end = range.getLong("endMs")
                        if (category !in activityCategories || start > end) continue
                        val rangeUserId = range.getInt("userId")
                        val profileKey = activityProfileKey(pkg, rangeUserId)
                        if (profileKey !in normalizedActivityKeys) continue
                        val ids = mutableListOf<Long>()
                        db.rawQuery(
                            "SELECT e.id, e.action, e.history_only, e.is_group_summary, e.window_id, w.end_ms " +
                                "FROM notification_events e LEFT JOIN rule_windows w ON e.window_id = w.id " +
                                "WHERE e.package_name = ? AND e.user_id = ? AND e.post_time_ms BETWEEN ? AND ?",
                            arrayOf(pkg, rangeUserId.toString(), start.toString(), end.toString())
                        ).use { cursor ->
                            while (cursor.moveToNext()) {
                                val history = cursor.getInt(2) != 0
                                val action = cursor.getString(1)
                                val digest = !cursor.isNull(4) && cursor.getString(1) == "silenced" &&
                                    cursor.getInt(3) == 0 &&
                                    !cursor.isNull(5) && cursor.getLong(5) <= nowMs - 60_000L
                                val matches = (category == "history" && history) ||
                                    (category == "silenced" && action == "silenced") ||
                                    (category == "allowed" && action == "allowed") ||
                                    (category == "digest" && digest && action == "silenced")
                                val alsoUnselected = (history && "history" !in activityCategories) ||
                                    (action == "silenced" && "silenced" !in activityCategories) ||
                                    (action == "allowed" && "allowed" !in activityCategories) ||
                                    (digest && "digest" !in activityCategories)
                                if (matches && !alsoUnselected) ids.add(cursor.getLong(0))
                            }
                        }
                        for (id in ids) db.delete("notification_events", "id = ?", arrayOf(id.toString()))
                    }
                }

                val windows = activity.optJSONArray("windows") ?: JSONArray()
                val windowIds = mutableMapOf<String, Long>()
                val windowReviewed = mutableMapOf<String, Boolean>()
                if ("digest" in activityCategories) {
                    for (i in 0 until windows.length()) {
                        val item = windows.getJSONObject(i)
                        val packageName = item.getString("packageName")
                        val userId = item.optInt("userId", 0)
                        val end = item.getLong("endMs")
                        if (activityProfileKey(packageName, userId) !in normalizedActivityKeys || end < cutoff || end > nowMs) continue
                        val backupId = item.getString("id")
                        if (backupId.isBlank()) throw IllegalArgumentException("Invalid Digest identity")
                        var localId: Long? = null
                        db.rawQuery("SELECT id FROM rule_windows WHERE backup_id = ?", arrayOf(backupId)).use {
                            if (it.moveToFirst()) localId = it.getLong(0)
                        }
                        if (localId == null) {
                            val values = ContentValues().apply {
                                put("package_name", packageName)
                                put("user_id", userId)
                                put("app_name", item.optString("appName"))
                                put("rule_name", item.optString("ruleName").ifBlank { null })
                                put("start_ms", item.getLong("startMs"))
                                put("end_ms", end)
                                put("reviewed", if (item.optBoolean("reviewed")) 1 else 0)
                                put("digest_posted", DIGEST_SKIPPED)
                                put("backup_id", backupId)
                            }
                            localId = db.insertOrThrow("rule_windows", null, values)
                            importedWindows++
                        }
                        windowIds[backupId] = localId!!
                        windowReviewed[backupId] = item.optBoolean("reviewed")
                    }
                }

                val events = activity.optJSONArray("events") ?: JSONArray()
                for (i in 0 until events.length()) {
                    val item = events.getJSONObject(i)
                    val packageName = item.optString("packageName")
                    val userId = item.optInt("userId", 0)
                    if (activityProfileKey(packageName, userId) !in normalizedActivityKeys) continue
                    val action = item.optString("action")
                    if (action != "allowed" && action != "silenced") throw IllegalArgumentException("Invalid Activity action")
                    val history = item.optBoolean("historyOnly")
                    val summary = item.optBoolean("groupSummary")
                    val backupWindow = item.optString("windowId").takeIf { it.isNotBlank() }
                    val isDigest = backupWindow != null && "digest" in activityCategories
                    val matches = (history && "history" in activityCategories) ||
                        (action == "silenced" && "silenced" in activityCategories) ||
                        (action == "allowed" && "allowed" in activityCategories) ||
                        (isDigest && action == "silenced")
                    if (!matches) continue
                    val time = item.optLong("timestampMs", -1)
                    if (time < cutoff) { oldEvents++; continue }
                    if (time > nowMs + 60_000L) throw IllegalArgumentException("Activity timestamp is in the future")
                    val backupId = item.optString("id")
                    if (backupId.isBlank()) { skippedEvents++; continue }
                    val values = ContentValues().apply {
                        put("backup_id", backupId)
                        put("package_name", packageName)
                        put("user_id", userId)
                        put("app_name", item.optString("appName"))
                        put("title", item.optString("title").take(MAX_TEXT_LENGTH))
                        put("message", item.optString("message").take(MAX_TEXT_LENGTH))
                        put("sub_text", item.optString("subText").take(MAX_TEXT_LENGTH))
                        put("category", item.optString("category"))
                        put("post_time_ms", time)
                        put("action", action)
                        put("reason", item.optString("reason"))
                        put("rule_name", item.optString("ruleName").ifBlank { null })
                        put("time_window", item.optString("timeWindow").ifBlank { null })
                        put("conversation_key", item.optString("conversationKey"))
                        put("history_only", if (history) 1 else 0)
                        put("is_group_summary", if (summary) 1 else 0)
                        put("delivery", item.optString("delivery").ifBlank { null })
                        if (isDigest) put("digest_read", if (item.optBoolean("digestRead", windowReviewed[backupWindow] == true)) 1 else 0)
                        if (isDigest) put("window_id", windowIds[backupWindow]) else putNull("window_id")
                    }
                    if (db.insertWithOnConflict(
                            "notification_events", null, values, SQLiteDatabase.CONFLICT_IGNORE
                        ) == -1L
                    ) {
                        val targetWindowId = if (isDigest) windowIds[backupWindow] else null
                        var reconnected = false
                        if (targetWindowId != null && action == "silenced" && !summary) {
                            val digestReadVal =
                                if (item.optBoolean("digestRead", windowReviewed[backupWindow] == true)) 1 else 0
                            val updated = db.update(
                                "notification_events",
                                ContentValues().apply {
                                    put("window_id", targetWindowId)
                                    put("digest_read", digestReadVal)
                                },
                                "backup_id = ? AND package_name = ? AND user_id = ? AND action = 'silenced' AND is_group_summary = 0 AND window_id IS NULL",
                                arrayOf(backupId, packageName, userId.toString())
                            )
                            reconnected = updated == 1
                        }
                        if (reconnected) importedEvents++ else skippedEvents++
                    } else {
                        importedEvents++
                    }
                }
                for (id in windowIds.values) {
                        db.execSQL(
                            "UPDATE rule_windows SET reviewed = CASE WHEN EXISTS (SELECT 1 FROM notification_events e WHERE e.window_id = ? AND e.is_group_summary = 0 AND e.digest_read = 0) THEN 0 ELSE 1 END WHERE id = ?",
                            arrayOf(id, id)
                        )
                }
            }

            if (insightData != null && insightsPackages.isNotEmpty()) {
                val buckets = insightData.optJSONArray("buckets") ?: JSONArray()
                for (i in 0 until buckets.length()) {
                    val item = buckets.getJSONObject(i)
                    val packageName = item.optString("packageName")
                    if (packageName !in insightsPackages) continue
                    val hour = item.optLong("hourMs", -1)
                    if (hour < cutoff - 3_600_000L) { oldBuckets++; continue }
                    if (hour > nowMs) throw IllegalArgumentException("Insights bucket is in the future")
                    val allowed = item.optInt("allowed", -1)
                    val silenced = item.optInt("silenced", -1)
                    if (allowed < 0 || silenced < 0) throw IllegalArgumentException("Invalid Insights bucket")
                    val values = ContentValues().apply {
                        put("package_name", packageName)
                        put("app_name", item.optString("appName"))
                        put("hour_ms", hour)
                        put("allowed", allowed)
                        put("silenced", silenced)
                    }
                    val conflict = if (insightsReplace) SQLiteDatabase.CONFLICT_REPLACE else SQLiteDatabase.CONFLICT_IGNORE
                    if (db.insertWithOnConflict("insight_hours", null, values, conflict) == -1L) skippedBuckets++
                    else importedBuckets++
                }
                val coverage = insightData.optJSONArray("coverage") ?: JSONArray()
                // Coverage describes collection on the source device. The
                // current schema has only one destination-wide coverage track,
                // so importing it would falsely imply local collection.
                skippedCoverage = coverage.length()
            }
            restored.put("events", importedEvents)
            restored.put("skippedEvents", skippedEvents)
            restored.put("oldEvents", oldEvents)
            restored.put("windows", importedWindows)
            restored.put("buckets", importedBuckets)
            restored.put("skippedBuckets", skippedBuckets)
            restored.put("oldBuckets", oldBuckets)
            restored.put("skippedCoverage", skippedCoverage)
            db.setTransactionSuccessful()
            return restored
        } finally {
            db.endTransaction()
        }
    }

    private fun hasMessageSibling(db: SQLiteDatabase, packageName: String, userId: Int, postTimeMs: Long): Boolean =
        db.rawQuery(
            "SELECT 1 FROM notification_events WHERE package_name = ? AND user_id = ? AND is_group_summary = 0 " +
                "AND post_time_ms BETWEEN ? AND ? LIMIT 1",
            arrayOf(packageName, userId.toString(), (postTimeMs - SUMMARY_SIBLING_MS).toString(), (postTimeMs + SUMMARY_SIBLING_MS).toString())
        ).use { it.moveToFirst() }

    private fun findWindowDuplicate(db: SQLiteDatabase, windowId: Long, input: EventInput): Long? {
        val clauses = mutableListOf<String>()
        val args = mutableListOf(windowId.toString(), input.packageName)
        if (input.notificationKey.isNotBlank()) {
            clauses.add("notification_key = ?")
            args.add(input.notificationKey)
        }
        if (input.conversationKey.isNotBlank()) {
            clauses.add("conversation_key = ?")
            args.add(input.conversationKey)
        }
        db.rawQuery(
            "SELECT id FROM notification_events WHERE window_id = ? AND package_name = ? AND is_group_summary = " +
                (if (input.isGroupSummary) "1" else "0") + " AND (" +
                clauses.joinToString(" OR ") + ") LIMIT 1",
            args.toTypedArray()
        ).use { c -> return if (c.moveToFirst()) c.getLong(0) else null }
    }

    @Synchronized
    fun pruneOlderThan(cutoffMs: Long) {
        val db = writableDatabase
        db.delete("notification_events", "post_time_ms < ?", arrayOf(cutoffMs.toString()))
        db.delete("rule_windows", "end_ms < ?", arrayOf(cutoffMs.toString()))
        db.delete("held_notifications", "release_at_ms < ?", arrayOf(cutoffMs.toString()))
        db.delete("insight_hours", "hour_ms < ?", arrayOf((cutoffMs - 3_600_000L).toString()))
        db.delete("insight_active", "seen_ms < ?", arrayOf(cutoffMs.toString()))
        db.delete("insight_summaries", "hour_ms < ?", arrayOf(cutoffMs.toString()))
        db.delete("insight_coverage", "end_ms IS NOT NULL AND end_ms < ?", arrayOf(cutoffMs.toString()))
    }

    /**
     * Deletes single log entries (swipe-to-delete). A group summary is only hidden while a
     * real message sits next to it, so summaries left without one are deleted too.
     */
    @Synchronized
    fun deleteEvents(ids: List<Long>): List<String> {
        if (ids.isEmpty()) return emptyList()
        val removedKeys = mutableListOf<String>()
        val db = writableDatabase
        db.beginTransaction()
        try {
            for (id in ids) {
                var packageName: String? = null
                var postTimeMs = 0L
                var notificationKey: String? = null
                var userId = 0
                db.rawQuery(
                    "SELECT package_name, post_time_ms, notification_key, user_id FROM notification_events WHERE id = ?",
                    arrayOf(id.toString())
                ).use { c ->
                    if (c.moveToFirst()) {
                        packageName = c.getString(0)
                        postTimeMs = c.getLong(1)
                        notificationKey = c.getString(2)
                        userId = c.getInt(3)
                    }
                }
                val pkg = packageName ?: continue
                notificationKey?.takeIf { it.isNotBlank() }?.let(removedKeys::add)
                db.delete("notification_events", "id = ?", arrayOf(id.toString()))
                db.execSQL(
                    "DELETE FROM notification_events WHERE is_group_summary = 1 AND package_name = ? AND user_id = ? " +
                        "AND post_time_ms BETWEEN ? AND ? AND NOT EXISTS (SELECT 1 FROM notification_events s " +
                        "WHERE s.package_name = notification_events.package_name AND s.user_id = notification_events.user_id AND s.is_group_summary = 0 " +
                        "AND s.post_time_ms BETWEEN notification_events.post_time_ms - ? " +
                        "AND notification_events.post_time_ms + ?)",
                    arrayOf<Any>(
                        pkg, userId, postTimeMs - SUMMARY_SIBLING_MS, postTimeMs + SUMMARY_SIBLING_MS,
                        SUMMARY_SIBLING_MS, SUMMARY_SIBLING_MS
                    )
                )
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
        return removedKeys
    }

    data class ActivitySummaryVersion(val id: Long, val revision: Long)
    data class ActivityEventVersion(
        val id: Long,
        val revision: Long,
        val hiddenSummaries: List<ActivitySummaryVersion> = emptyList()
    )
    data class ActivityDeletionResult(
        val deletedIds: List<Long>,
        val staleIds: List<Long>,
        val removedKeys: List<String>
    )

    /** Deletes matching snapshot versions atomically; changed or missing rows are left alone. */
    @Synchronized
    fun deleteActivityEventVersions(events: List<ActivityEventVersion>): ActivityDeletionResult {
        require(events.all { event ->
            event.id > 0 && event.revision > 0 &&
                event.hiddenSummaries.all { it.id > 0 && it.revision > 0 }
        } && events.map { it.id }.distinct().size == events.size)
        val db = writableDatabase
        val deleted = mutableListOf<Long>()
        val stale = mutableListOf<Long>()
        val keys = mutableSetOf<String>()
        val summaries = mutableSetOf<ActivitySummaryVersion>()
        var committed = false
        db.beginTransaction()
        try {
            for (event in events) {
                for (summary in event.hiddenSummaries) {
                    val related = db.rawQuery(
                        "SELECT 1 FROM notification_events e JOIN notification_events s " +
                            "ON s.package_name = e.package_name AND s.user_id = e.user_id " +
                            "AND s.post_time_ms BETWEEN e.post_time_ms - ? AND e.post_time_ms + ? " +
                            "WHERE e.id = ? AND e.activity_revision = ? AND e.is_group_summary = 0 " +
                            "AND s.id = ? AND s.activity_revision = ? AND s.is_group_summary = 1",
                        arrayOf(
                            SUMMARY_SIBLING_MS.toString(), SUMMARY_SIBLING_MS.toString(),
                            event.id.toString(), event.revision.toString(),
                            summary.id.toString(), summary.revision.toString()
                        )
                    ).use { it.moveToFirst() }
                    if (related) summaries.add(summary)
                }
                var key: String? = null
                db.rawQuery(
                    "SELECT notification_key FROM notification_events WHERE id = ? AND activity_revision = ?",
                    arrayOf(event.id.toString(), event.revision.toString())
                ).use { if (it.moveToFirst()) key = it.getString(0) }
                val count = db.delete(
                    "notification_events", "id = ? AND activity_revision = ?",
                    arrayOf(event.id.toString(), event.revision.toString())
                )
                if (count == 1) {
                    deleted.add(event.id)
                    key?.takeIf { it.isNotBlank() }?.let(keys::add)
                } else {
                    stale.add(event.id)
                }
            }
            for (summary in summaries) {
                db.update(
                    "notification_events",
                    ContentValues().apply { put("suppressed_summary_revision", summary.revision) },
                    "id = ? AND activity_revision = ? AND is_group_summary = 1 AND NOT EXISTS " +
                        "(SELECT 1 FROM notification_events s WHERE s.package_name = notification_events.package_name " +
                        "AND s.user_id = notification_events.user_id AND s.is_group_summary = 0 " +
                        "AND s.post_time_ms BETWEEN notification_events.post_time_ms - ? AND notification_events.post_time_ms + ?)",
                    arrayOf(summary.id.toString(), summary.revision.toString(), SUMMARY_SIBLING_MS.toString(), SUMMARY_SIBLING_MS.toString())
                )
            }
            val removableKeys = keys.filter { key ->
                db.rawQuery(
                    "SELECT 1 FROM notification_events WHERE notification_key = ? UNION ALL " +
                        "SELECT 1 FROM held_notifications WHERE notification_key = ? LIMIT 1",
                    arrayOf(key, key)
                ).use { !it.moveToFirst() }
            }
            db.setTransactionSuccessful()
            committed = true
            return ActivityDeletionResult(deleted, stale, removableKeys)
        } finally {
            db.endTransaction()
            if (committed) deleted.forEach(sensitiveRepeats::remove)
        }
    }

    /** Deletes everything a digest window silenced; the window row stays so a running rule keeps it. */
    @Synchronized
    fun deleteWindowEvents(windowIds: List<Long>): List<String> {
        val ids = mutableListOf<Long>()
        for (windowId in windowIds) {
            readableDatabase.rawQuery(
                "SELECT id FROM notification_events WHERE window_id = ?",
                arrayOf(windowId.toString())
            ).use { c -> while (c.moveToNext()) ids.add(c.getLong(0)) }
        }
        return deleteEvents(ids)
    }

    @Synchronized
    fun clearAll() {
        sensitiveRepeats.clear()
        val db = writableDatabase
        db.delete("notification_events", null, null)
        db.delete("rule_windows", null, null)
    }

    @Synchronized
    fun resetAllData() {
        sensitiveRepeats.clear()
        val db = writableDatabase
        db.beginTransaction()
        try {
            for (table in listOf(
                "held_notifications", "notification_events", "rule_windows",
                "insight_hours", "insight_active", "insight_summaries", "insight_coverage"
            )) {
                db.delete(table, null, null)
            }
            db.execSQL("UPDATE insight_settings SET enabled = 1 WHERE id = 1")
            db.execSQL("INSERT OR REPLACE INTO privacy_settings(id, sensitive_content_protection_enabled) VALUES(1, 1)")
            db.execSQL("INSERT INTO insight_coverage(start_ms) VALUES(?)", arrayOf(System.currentTimeMillis()))
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    /** Copies the legacy SharedPreferences Activity log (newest first) into the database. */
    @Synchronized
    fun importLegacyEvents(rawJson: String) {
        val db = writableDatabase
        db.beginTransaction()
        try {
            db.rawQuery(
                "SELECT 1 FROM migration_state WHERE name = ?",
                arrayOf("legacy_activity_log")
            ).use { if (it.moveToFirst()) { db.setTransactionSuccessful(); return } }
            val array = JSONArray(rawJson)
            for (i in array.length() - 1 downTo 0) {
                val e = array.getJSONObject(i)
                val pkg = e.getString("packageName")
                require(pkg.isNotBlank()) { "Legacy activity event has no package name" }
                val values = ContentValues().apply {
                    put("package_name", pkg)
                    put("app_name", e.optString("appName"))
                    put("title", e.optString("title"))
                    put("message", e.optString("message"))
                    put("sub_text", e.optString("subText"))
                    put("category", e.optString("category"))
                    put("post_time_ms", e.optLong("timestampMs", System.currentTimeMillis()))
                    put("action", if (e.optBoolean("isBlocked")) "silenced" else "allowed")
                    put("reason", e.optString("reason"))
                    put("rule_name", e.optString("ruleName").ifBlank { null })
                    put("time_window", e.optString("timeWindow").ifBlank { null })
                    put("backup_id", UUID.randomUUID().toString())
                }
                db.insertOrThrow("notification_events", null, values)
            }
            db.insertOrThrow("migration_state", null, ContentValues().apply {
                put("name", "legacy_activity_log")
            })
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    /** Deletes History-source entries without touching this app's scheduled activity. */
    @Synchronized
    fun deleteHistoryForApp(packageName: String, userId: Int = 0): List<String> {
        val ids = mutableListOf<Long>()
        readableDatabase.rawQuery(
            "SELECT id FROM notification_events WHERE package_name = ? AND user_id = ? AND history_only = 1",
            arrayOf(packageName, userId.toString())
        ).use { c -> while (c.moveToNext()) ids.add(c.getLong(0)) }
        return deleteEvents(ids)
    }

    /** Deletes activity rows matching [scope] (and [packages] when scoped per-app). */
    @Synchronized
    fun deleteActivityForApps(
        packages: List<String>,
        scope: String = "all",
        nowMs: Long = System.currentTimeMillis()
    ): List<String> {
        require(packages.isNotEmpty()) { "At least one package is required" }
        return deleteScopedActivity(packages, scope)
    }

    /** Deletes activity rows matching [scope] across all apps. */
    @Synchronized
    fun deleteAllActivityDetails(
        scope: String = "all",
        nowMs: Long = System.currentTimeMillis()
    ): List<String> {
        return deleteScopedActivity(null, scope)
    }

    private fun deleteScopedActivity(packages: List<String>?, scope: String): List<String> {
        require(scope in ACTIVITY_CLEAR_SCOPES) { "Unsupported activity clear scope: $scope" }
        if (scope == "all" && packages == null) {
            writableDatabase.delete("notification_events", null, null)
            return emptyList()
        }
        if (scope == "digest") {
            clearDigest(packages)
            return emptyList()
        }
        val predicates = mutableListOf<String>()
        val args = mutableListOf<String>()
        when (scope) {
            "history" -> predicates.add("history_only = 1")
            "silenced" -> predicates.add("action != 'allowed'")
            "allowed" -> predicates.add("action = 'allowed' AND history_only = 0")
        }
        if (packages != null) {
            val placeholders = packages.joinToString(",") { "?" }
            predicates.add("package_name IN ($placeholders)")
            args.addAll(packages)
        }
        val whereClause = if (predicates.isEmpty()) "" else " WHERE ${predicates.joinToString(" AND ")}"
        val ids = mutableListOf<Long>()
        readableDatabase.rawQuery(
            "SELECT id FROM notification_events$whereClause",
            args.toTypedArray()
        ).use { c -> while (c.moveToNext()) ids.add(c.getLong(0)) }
        return deleteEvents(ids)
    }

    private fun clearDigest(packages: List<String>?) {
        val db = writableDatabase
        val packageClause = if (packages == null) {
            ""
        } else {
            " WHERE package_name IN (${packages.joinToString(",") { "?" }})"
        }
        val args = packages?.toTypedArray() ?: emptyArray()
        db.beginTransaction()
        try {
            db.execSQL(
                "UPDATE notification_events SET window_id = NULL WHERE window_id IN " +
                    "(SELECT id FROM rule_windows$packageClause)",
                args
            )
            db.execSQL(
                "UPDATE rule_windows SET reviewed = 1$packageClause",
                args
            )
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    /** Only count visible Activity rows. A nearby real message supersedes its group summary. */
    private val visibleActivityRow =
        "(e.is_group_summary = 0 OR e.suppressed_summary_revision IS NULL OR e.suppressed_summary_revision != e.activity_revision) " +
            "AND NOT (e.is_group_summary = 1 AND EXISTS (" +
            "SELECT 1 FROM notification_events s WHERE s.package_name = e.package_name AND s.user_id = e.user_id AND s.is_group_summary = 0 " +
            "AND s.post_time_ms BETWEEN e.post_time_ms - ? AND e.post_time_ms + ?))"

    @Synchronized
    internal fun widgetUnreadCount(
        sinceMs: Long = System.currentTimeMillis() - RETENTION_MS
    ): Int = readableDatabase.rawQuery(
        "SELECT COUNT(*) FROM notification_events e JOIN rule_windows w ON e.window_id = w.id " +
            "WHERE e.is_group_summary = 0 AND e.digest_read = 0 AND e.post_time_ms >= ?",
        arrayOf(sinceMs.toString())
    ).use { it.moveToFirst(); it.getInt(0) }

    @Synchronized
    internal fun widgetSilencedCount(startMs: Long, nowMs: Long): Int = readableDatabase.rawQuery(
        "SELECT COUNT(*) FROM notification_events e WHERE e.post_time_ms BETWEEN ? AND ? " +
            "AND e.action != 'allowed' AND $visibleActivityRow",
        arrayOf(startMs.toString(), nowMs.toString(), SUMMARY_SIBLING_MS.toString(), SUMMARY_SIBLING_MS.toString())
    ).use { it.moveToFirst(); it.getInt(0) }

    data class DashboardMetrics(
        val silencedCount: Int,
        val allowedCount: Int,
        val unreviewedDigestCount: Int
    )

    @Synchronized
    internal fun getDashboardMetrics(sinceMs: Long): DashboardMetrics {
        var silenced = 0
        var allowed = 0
        readableDatabase.rawQuery(
            "SELECT " +
                "COALESCE(SUM(CASE WHEN e.action != 'allowed' THEN 1 ELSE 0 END), 0), " +
                "COALESCE(SUM(CASE WHEN e.action = 'allowed' AND e.history_only = 0 THEN 1 ELSE 0 END), 0) " +
                "FROM notification_events e WHERE e.post_time_ms >= ? AND $visibleActivityRow",
            arrayOf(sinceMs.toString(), SUMMARY_SIBLING_MS.toString(), SUMMARY_SIBLING_MS.toString())
        ).use { c ->
            if (c.moveToFirst()) {
                silenced = c.getInt(0)
                allowed = c.getInt(1)
            }
        }
        val unreadDigest = widgetUnreadCount(sinceMs)
        return DashboardMetrics(silenced, allowed, unreadDigest)
    }

    /** Activity log JSON (newest first) in the shape the Flutter Activity screen expects. */
    @Synchronized
    fun getEventsJson(sinceMs: Long): String {
        val result = JSONArray()
        val db = readableDatabase
        val summaries = hiddenSummaryVersions(db, "e.post_time_ms >= ?", arrayOf(sinceMs.toString()))
        db.rawQuery(
            "SELECT id, package_name, app_name, title, message, sub_text, category, post_time_ms, action, " +
                "reason, rule_name, time_window, window_id, delivery, conversation_key, history_only, notification_key, user_id, activity_revision, " +
                "sender_name FROM notification_events e " +
                "WHERE post_time_ms >= ? AND $visibleActivityRow " +
                "ORDER BY post_time_ms DESC, id DESC",
            arrayOf(sinceMs.toString(), SUMMARY_SIBLING_MS.toString(), SUMMARY_SIBLING_MS.toString())
        ).use { c ->
            while (c.moveToNext()) result.put(eventJson(c).apply {
                put("hiddenSummaryVersions", summaries[c.getLong(0)] ?: JSONArray())
            })
        }
        return result.toString()
    }

    private fun eventJson(c: android.database.Cursor): JSONObject = JSONObject().apply {
        put("id", c.getLong(0).toString())
        put("packageName", c.getString(1))
        val userIdIdx = c.getColumnIndex("user_id")
        put("userId", if (userIdIdx >= 0) c.getInt(userIdIdx) else 0)
        c.getString(2)?.takeIf { it.isNotBlank() }?.let { put("appName", it) }
        put("title", c.getString(3) ?: "")
        put("message", c.getString(4) ?: "")
        c.getString(5)?.takeIf { it.isNotBlank() }?.let { put("subText", it) }
        c.getString(6)?.takeIf { it.isNotBlank() }?.let { put("category", it) }
        put("timestampMs", c.getLong(7))
        put("isBlocked", c.getString(8) != "allowed")
        val historyIdx = c.getColumnIndex("history_only")
        put("isHistoryOnly", historyIdx >= 0 && c.getInt(historyIdx) != 0)
        put("reason", c.getString(9) ?: "")
        c.getString(10)?.takeIf { it.isNotBlank() }?.let { put("ruleName", it) }
        c.getString(11)?.takeIf { it.isNotBlank() }?.let { put("timeWindow", it) }
        if (!c.isNull(12)) put("windowId", c.getLong(12))
        val deliveryIdx = c.getColumnIndex("delivery")
        if (deliveryIdx >= 0) c.getString(deliveryIdx)?.let { put("delivery", it) }
        val conversationIdx = c.getColumnIndex("conversation_key")
        if (conversationIdx >= 0) c.getString(conversationIdx)?.takeIf { it.isNotBlank() }?.let { put("conversationKey", it) }
        val keyIdx = c.getColumnIndex("notification_key")
        if (keyIdx >= 0) c.getString(keyIdx)?.takeIf { it.isNotBlank() }?.let { put("notificationKey", it) }
        val revisionIdx = c.getColumnIndex("activity_revision")
        if (revisionIdx >= 0) put("activityRevision", c.getLong(revisionIdx))
        val senderNameIdx = c.getColumnIndex("sender_name")
        put("senderName", if (senderNameIdx >= 0) (c.getString(senderNameIdx) ?: "") else "")
    }

    private fun hiddenSummaryVersions(
        db: SQLiteDatabase,
        eventPredicate: String,
        args: Array<String>
    ): Map<Long, JSONArray> {
        val result = mutableMapOf<Long, JSONArray>()
        db.rawQuery(
            "SELECT e.id, s.id, s.activity_revision FROM notification_events s " +
                "JOIN notification_events e ON e.package_name = s.package_name AND e.user_id = s.user_id " +
                "AND e.is_group_summary = 0 AND e.post_time_ms BETWEEN s.post_time_ms - ? AND s.post_time_ms + ? " +
                "WHERE s.is_group_summary = 1 AND $eventPredicate",
            arrayOf(SUMMARY_SIBLING_MS.toString(), SUMMARY_SIBLING_MS.toString(), *args)
        ).use { cursor ->
            while (cursor.moveToNext()) {
                result.getOrPut(cursor.getLong(0)) { JSONArray() }.put(JSONObject().apply {
                    put("id", cursor.getLong(1).toString())
                    put("revision", cursor.getLong(2))
                })
            }
        }
        return result
    }

    /**
     * Active and ended windows that silenced at least one notification, with unique events.
     */
    @Synchronized
    fun getDigestJson(nowMs: Long): String {
        val db = readableDatabase
        val sinceMs = nowMs - RETENTION_MS
        val sinceArg = arrayOf(sinceMs.toString())
        val summaries = hiddenSummaryVersions(db, "e.window_id IS NOT NULL AND e.post_time_ms >= ?", sinceArg)
        data class DigestWindowAcc(
            val id: Long,
            val packageName: String,
            val userId: Int,
            val appName: String,
            val ruleName: String?,
            val startMs: Long,
            val endMs: Long,
            val events: JSONArray = JSONArray(),
            var priority: Boolean = false,
            var unreadCount: Int = 0
        )

        val accumulators = LinkedHashMap<Long, DigestWindowAcc>()
        db.rawQuery(
            "SELECT w.id, w.package_name, w.app_name, w.rule_name, w.start_ms, w.end_ms, w.user_id " +
                "FROM rule_windows w WHERE EXISTS (SELECT 1 FROM notification_events e " +
                "WHERE e.window_id = w.id AND e.is_group_summary = 0 AND e.post_time_ms >= ?) ORDER BY w.end_ms DESC, w.id DESC",
            sinceArg
        ).use { c ->
            while (c.moveToNext()) {
                val windowId = c.getLong(0)
                accumulators[windowId] = DigestWindowAcc(
                    id = windowId,
                    packageName = c.getString(1),
                    userId = c.getInt(6),
                    appName = c.getString(2) ?: "",
                    ruleName = c.getString(3)?.takeIf { it.isNotBlank() },
                    startMs = c.getLong(4),
                    endMs = c.getLong(5)
                )
            }
        }
        if (accumulators.isEmpty()) return "[]"

        db.rawQuery(
            "SELECT id, package_name, app_name, title, message, sub_text, category, post_time_ms, action, " +
                "reason, rule_name, time_window, window_id, conversation_key, delivery, history_only, digest_revision, digest_read, notification_key, user_id, activity_revision, " +
                "sender_name FROM notification_events " +
                "WHERE window_id IS NOT NULL AND is_group_summary = 0 AND post_time_ms >= ? ORDER BY post_time_ms DESC, id DESC",
            sinceArg
        ).use { ec ->
            while (ec.moveToNext()) {
                val acc = accumulators[ec.getLong(12)] ?: continue
                acc.events.put(eventJson(ec).apply {
                    put("digestRevision", ec.getLong(16))
                    put("digestRead", ec.getInt(17) != 0)
                    put("hiddenSummaryVersions", summaries[ec.getLong(0)] ?: JSONArray())
                })
                if (ec.getInt(17) == 0) acc.unreadCount++
                if (isPriority(ec.getString(6) ?: "", ec.getString(13) ?: "")) acc.priority = true
            }
        }

        val windows = JSONArray()
        for (acc in accumulators.values) {
            if (acc.events.length() == 0) continue
            windows.put(JSONObject().apply {
                put("id", acc.id)
                put("packageName", acc.packageName)
                put("userId", acc.userId)
                put("appName", acc.appName)
                acc.ruleName?.let { put("ruleName", it) }
                put("startMs", acc.startMs)
                put("endMs", acc.endMs)
                put("reviewed", acc.unreadCount == 0)
                put("unreadCount", acc.unreadCount)
                put("isPriority", acc.priority)
                put("count", acc.events.length())
                put("events", acc.events)
            })
        }
        return windows.toString()
    }

    /** Marks ended windows as reviewed; windows still running are left unreviewed. */
    @Synchronized
    fun markWindowsReviewed(ids: List<Long>, nowMs: Long = System.currentTimeMillis()) {
        if (ids.isEmpty()) return
        val db = writableDatabase
        val values = ContentValues().apply { put("reviewed", 1) }
        db.beginTransaction()
        try {
            for (id in ids) {
                db.update("rule_windows", values, "id = ? AND end_ms <= ?", arrayOf(id.toString(), nowMs.toString()))
                db.execSQL("UPDATE notification_events SET digest_read = 1 WHERE window_id = ? AND window_id IN (SELECT id FROM rule_windows WHERE end_ms <= ?)", arrayOf(id, nowMs))
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    data class DigestEventVersion(val id: Long, val revision: Long)

    @Synchronized
    fun markDigestEventsReviewed(windowId: Long, events: List<DigestEventVersion>) {
        val db = writableDatabase
        db.beginTransaction()
        try {
            for (event in events) {
                db.execSQL(
                    "UPDATE notification_events SET digest_read = 1 WHERE id = ? AND window_id = ? AND digest_revision = ?",
                    arrayOf(event.id, windowId, event.revision)
                )
            }
            db.execSQL(
                "UPDATE rule_windows SET reviewed = CASE WHEN EXISTS (SELECT 1 FROM notification_events e WHERE e.window_id = ? AND e.is_group_summary = 0 AND e.digest_read = 0) THEN 0 ELSE 1 END WHERE id = ?",
                arrayOf(windowId, windowId)
            )
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    // -----------------------------------------------------------------------------------
    // Phase 2: snoozed notifications and the end-of-rule notification
    // -----------------------------------------------------------------------------------

    data class HeldNotification(
        val key: String,
        val packageName: String,
        val windowId: Long?,
        val releaseAtMs: Long,
        val userId: Int = 0
    )

    data class OpenWindow(val id: Long, val packageName: String, val startMs: Long, val endMs: Long, val userId: Int = 0)

    data class DueWindow(
        val id: Long,
        val packageName: String,
        val appName: String,
        val endMs: Long,
        val count: Int,
        val events: List<DigestEventVersion>
    )

    data class WeeklyInsightsSummary(
        val enabled: Boolean,
        val totalRecorded: Int,
        val totalSilenced: Int,
        val busiestAppName: String?
    )

    /**
     * Records that [key] is snoozed until [releaseAtMs] and marks its event "snoozed".
     * Enforces snooze-pile caps ([MAX_HELD_PER_PACKAGE] per package, [MAX_HELD_TOTAL] total)
     * by evicting the oldest held row(s) and returning their notification keys so the listener
     * can cancel them instead of letting snoozed notifications pile up unbounded.
     */
    @Synchronized
    fun holdNotification(key: String, packageName: String, windowId: Long?, releaseAtMs: Long, userId: Int = 0): List<String> {
        val db = writableDatabase
        val evictedKeys = mutableListOf<String>()
        db.beginTransaction()
        try {
            db.insertWithOnConflict("held_notifications", null, ContentValues().apply {
                put("notification_key", key)
                put("package_name", packageName)
                put("user_id", userId)
                if (windowId != null) put("window_id", windowId) else putNull("window_id")
                put("release_at_ms", releaseAtMs)
            }, SQLiteDatabase.CONFLICT_REPLACE)
            if (windowId != null) {
                db.update(
                    "notification_events",
                    ContentValues().apply { put("delivery", DELIVERY_SNOOZED) },
                    "notification_key = ? AND window_id = ?",
                    arrayOf(key, windowId.toString())
                )
            }

            // 1. Per-package cap (max 50)
            val pkgCount = db.rawQuery(
                "SELECT COUNT(*) FROM held_notifications WHERE package_name = ?",
                arrayOf(packageName)
            ).use { c -> if (c.moveToFirst()) c.getInt(0) else 0 }
            if (pkgCount > MAX_HELD_PER_PACKAGE) {
                val excess = pkgCount - MAX_HELD_PER_PACKAGE
                val toEvict = mutableListOf<Pair<String, Long?>>()
                db.rawQuery(
                    "SELECT notification_key, window_id FROM held_notifications " +
                        "WHERE package_name = ? AND notification_key != ? ORDER BY rowid ASC LIMIT ?",
                    arrayOf(packageName, key, excess.toString())
                ).use { c ->
                    while (c.moveToNext()) {
                        toEvict.add(c.getString(0) to if (c.isNull(1)) null else c.getLong(1))
                    }
                }
                for ((evictedKey, evictedWindowId) in toEvict) {
                    evictHeldRowInTransaction(db, evictedKey, evictedWindowId)
                    evictedKeys.add(evictedKey)
                }
            }

            // 2. Global total cap (max 200)
            val totalCount = db.rawQuery(
                "SELECT COUNT(*) FROM held_notifications",
                null
            ).use { c -> if (c.moveToFirst()) c.getInt(0) else 0 }
            if (totalCount > MAX_HELD_TOTAL) {
                val excess = totalCount - MAX_HELD_TOTAL
                val toEvict = mutableListOf<Pair<String, Long?>>()
                db.rawQuery(
                    "SELECT notification_key, window_id FROM held_notifications " +
                        "WHERE notification_key != ? ORDER BY rowid ASC LIMIT ?",
                    arrayOf(key, excess.toString())
                ).use { c ->
                    while (c.moveToNext()) {
                        toEvict.add(c.getString(0) to if (c.isNull(1)) null else c.getLong(1))
                    }
                }
                for ((evictedKey, evictedWindowId) in toEvict) {
                    evictHeldRowInTransaction(db, evictedKey, evictedWindowId)
                    evictedKeys.add(evictedKey)
                }
            }

            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
        return evictedKeys
    }

    private fun evictHeldRowInTransaction(db: SQLiteDatabase, evictedKey: String, windowId: Long?) {
        db.delete("held_notifications", "notification_key = ?", arrayOf(evictedKey))
        if (windowId != null) {
            db.update(
                "notification_events",
                ContentValues().apply { put("delivery", DELIVERY_REMOVED) },
                "notification_key = ? AND (window_id = ? OR window_id IS NULL) AND delivery = ?",
                arrayOf(evictedKey, windowId.toString(), DELIVERY_SNOOZED)
            )
        }
    }

    @Synchronized
    fun getHeld(key: String): HeldNotification? =
        readableDatabase.rawQuery(
            "SELECT notification_key, package_name, window_id, release_at_ms, user_id FROM held_notifications WHERE notification_key = ?",
            arrayOf(key)
        ).use { c -> if (c.moveToFirst()) heldFrom(c) else null }

    @Synchronized
    fun getAllHeld(): List<HeldNotification> {
        val result = mutableListOf<HeldNotification>()
        readableDatabase.rawQuery(
            "SELECT notification_key, package_name, window_id, release_at_ms, user_id FROM held_notifications ORDER BY release_at_ms",
            null
        ).use { c -> while (c.moveToNext()) result.add(heldFrom(c)) }
        return result
    }

    private fun heldFrom(c: android.database.Cursor) = HeldNotification(
        key = c.getString(0),
        packageName = c.getString(1),
        windowId = if (c.isNull(2)) null else c.getLong(2),
        releaseAtMs = c.getLong(3),
        userId = c.getInt(4)
    )

    @Synchronized
    fun updateHeldRelease(key: String, releaseAtMs: Long) {
        writableDatabase.update(
            "held_notifications",
            ContentValues().apply { put("release_at_ms", releaseAtMs) },
            "notification_key = ?",
            arrayOf(key)
        )
    }

    /** Stops tracking [key] and records how it left the snooze ("released" or "removed"). */
    @Synchronized
    fun finishHeld(key: String, delivery: String) {
        val db = writableDatabase
        val held = getHeld(key) ?: return
        db.delete("held_notifications", "notification_key = ?", arrayOf(key))
        if (held.windowId != null) {
            db.update(
                "notification_events",
                ContentValues().apply { put("delivery", delivery) },
                "notification_key = ? AND (window_id = ? OR window_id IS NULL) AND delivery = ?",
                arrayOf(key, held.windowId.toString(), DELIVERY_SNOOZED)
            )
        }
    }

    /** Windows that have not ended yet at [nowMs] and whose notification is still pending. */
    @Synchronized
    fun getOpenWindows(nowMs: Long): List<OpenWindow> {
        val result = mutableListOf<OpenWindow>()
        readableDatabase.rawQuery(
            "SELECT id, package_name, start_ms, end_ms, user_id FROM rule_windows WHERE end_ms + 60000 > CAST(? AS INTEGER) AND digest_posted = 0",
            arrayOf(nowMs.toString())
        ).use { c ->
            while (c.moveToNext()) result.add(OpenWindow(c.getLong(0), c.getString(1), c.getLong(2), c.getLong(3), c.getInt(4)))
        }
        return result
    }

    @Synchronized
    fun updateWindowEnd(id: Long, endMs: Long) {
        writableDatabase.update(
            "rule_windows",
            ContentValues().apply { put("end_ms", endMs) },
            "id = ?",
            arrayOf(id.toString())
        )
    }

    private val pendingDigestFilter =
        "w.digest_posted = 0 AND EXISTS (SELECT 1 FROM notification_events e " +
            "WHERE e.window_id = w.id AND e.is_group_summary = 0 AND e.digest_read = 0)"

    /** Earliest time a not-yet-notified window with silenced items ends, or null. */
    @Synchronized
    fun nextDigestDueMs(): Long? =
        readableDatabase.rawQuery(
            "SELECT MIN(w.end_ms) + 60000 FROM rule_windows w WHERE $pendingDigestFilter",
            null
        ).use { c -> if (c.moveToFirst() && !c.isNull(0)) c.getLong(0) else null }

    /** Earliest end of a not-yet-notified window that is still running at [nowMs], or null. */
    @Synchronized
    fun nextPendingDueAfter(nowMs: Long): Long? =
        readableDatabase.rawQuery(
            "SELECT MIN(w.end_ms) + 60000 FROM rule_windows w WHERE w.end_ms + 60000 > CAST(? AS INTEGER) AND $pendingDigestFilter",
            arrayOf(nowMs.toString())
        ).use { c -> if (c.moveToFirst() && !c.isNull(0)) c.getLong(0) else null }

    /** Ended windows with silenced items that have not been notified yet. */
    @Synchronized
    fun getDueDigestWindows(nowMs: Long): List<DueWindow> = queryDigestWindows(
        "w.end_ms + 60000 <= CAST(? AS INTEGER) AND $pendingDigestFilter",
        arrayOf(nowMs.toString())
    )

    /** Unreviewed ended windows whose release minute falls in (startMs, endMs] and <= nowMs. */
    @Synchronized
    fun getUnreviewedEndedWindowsInRange(startMs: Long, endMs: Long, nowMs: Long): List<DueWindow> =
        queryDigestWindows(
            "w.end_ms + 60000 <= CAST(? AS INTEGER) AND w.end_ms + 60000 > CAST(? AS INTEGER) AND w.end_ms + 60000 <= CAST(? AS INTEGER) AND $pendingDigestFilter",
            arrayOf(nowMs.toString(), startMs.toString(), endMs.toString())
        )

    @Synchronized
    fun getWeeklyInsightsSummary(rangeStartMs: Long, rangeEndMs: Long): WeeklyInsightsSummary {
        val db = readableDatabase
        val enabled = insightsEnabled(db)
        var totalAllowed = 0
        var totalSilenced = 0
        db.rawQuery(
            "SELECT COALESCE(SUM(allowed), 0), COALESCE(SUM(silenced), 0) " +
                "FROM insight_hours WHERE hour_ms >= ? AND hour_ms <= ?",
            arrayOf(rangeStartMs.toString(), rangeEndMs.toString())
        ).use { c ->
            if (c.moveToFirst()) {
                totalAllowed = c.getInt(0)
                totalSilenced = c.getInt(1)
            }
        }
        val totalRecorded = totalAllowed + totalSilenced
        var busiestAppName: String? = null
        if (totalRecorded > 0) {
            db.rawQuery(
                "SELECT COALESCE(MAX(NULLIF(TRIM(app_name), '')), package_name) AS display_name, " +
                    "SUM(allowed + silenced) AS total " +
                    "FROM insight_hours WHERE hour_ms >= ? AND hour_ms <= ? " +
                    "GROUP BY package_name HAVING total > 0 " +
                    "ORDER BY total DESC, LOWER(display_name) ASC LIMIT 1",
                arrayOf(rangeStartMs.toString(), rangeEndMs.toString())
            ).use { c ->
                if (c.moveToFirst()) {
                    busiestAppName = c.getString(0)?.takeIf { it.isNotBlank() }
                }
            }
        }
        return WeeklyInsightsSummary(
            enabled = enabled,
            totalRecorded = totalRecorded,
            totalSilenced = totalSilenced,
            busiestAppName = busiestAppName
        )
    }

    /** Windows shown in the Notiflow notification that the user has not reviewed yet. */
    @Synchronized
    fun getShownUnreviewedWindows(): List<DueWindow> = queryDigestWindows(
        "w.digest_posted = $DIGEST_SHOWN AND EXISTS (SELECT 1 FROM notification_events e WHERE e.window_id = w.id AND e.is_group_summary = 0 AND e.digest_read = 0)",
        emptyArray()
    )

    private fun queryDigestWindows(where: String, args: Array<String>): List<DueWindow> {
        data class DueWindowAcc(
            val id: Long,
            val packageName: String,
            val appName: String,
            val endMs: Long,
            val events: MutableList<DigestEventVersion> = mutableListOf()
        )

        val accumulators = LinkedHashMap<Long, DueWindowAcc>()
        readableDatabase.rawQuery(
            "SELECT w.id, w.package_name, w.app_name, w.end_ms, " +
                "(SELECT COUNT(*) FROM notification_events e WHERE e.window_id = w.id AND e.is_group_summary = 0 AND e.digest_read = 0) AS cnt " +
                "FROM rule_windows w WHERE $where ORDER BY w.end_ms",
            args
        ).use { c ->
            while (c.moveToNext()) {
                if (c.getInt(4) > 0) {
                    val id = c.getLong(0)
                    accumulators[id] = DueWindowAcc(id, c.getString(1), c.getString(2) ?: "", c.getLong(3))
                }
            }
        }
        if (accumulators.isEmpty()) return emptyList()

        readableDatabase.rawQuery(
            "SELECT window_id, id, digest_revision FROM notification_events " +
                "WHERE window_id IS NOT NULL AND is_group_summary = 0 AND digest_read = 0",
            null
        ).use { ec ->
            while (ec.moveToNext()) {
                val acc = accumulators[ec.getLong(0)] ?: continue
                acc.events.add(DigestEventVersion(ec.getLong(1), ec.getLong(2)))
            }
        }
        return accumulators.values
            .filter { it.events.isNotEmpty() }
            .map { DueWindow(it.id, it.packageName, it.appName, it.endMs, it.events.size, it.events) }
    }

    /** [state] is [DIGEST_SHOWN] or [DIGEST_SKIPPED] (toggle off or permission missing). */
    @Synchronized
    fun markDigestPosted(ids: List<Long>, state: Int) {
        if (ids.isEmpty()) return
        val db = writableDatabase
        val values = ContentValues().apply { put("digest_posted", state) }
        db.beginTransaction()
        try {
            for (id in ids) db.update("rule_windows", values, "id = ?", arrayOf(id.toString()))
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }
}
