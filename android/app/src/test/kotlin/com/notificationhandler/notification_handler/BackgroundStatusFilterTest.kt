package com.notificationhandler.notification_handler

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class BackgroundStatusFilterTest {
    private fun matches(
        app: String = "com.google.android.gm",
        appName: String = "Gmail",
        category: String = "progress",
        fields: List<String> = listOf("Gmail", "Syncing new emails"),
        indeterminate: Boolean = false,
        max: Int = 100,
        progress: Int? = 20,
        conversation: Boolean = false
    ) = BackgroundStatusFilter.shouldExclude(app, appName, category, fields, indeterminate, max, progress, conversation)

    @Test
    fun knownAppSpecificPhrasesWithActiveProgressAreExcluded() {
        assertTrue(matches())
        assertTrue(matches(fields = listOf("Gmail", "  SYNCING MAIL  "), indeterminate = true, max = 0, progress = null))
        assertTrue(matches(app = "com.snapchat.android", appName = "Snapchat", fields = listOf("Snapchat", "Updating messages")))
        assertTrue(matches(app = "com.instagram.android", appName = "Instagram", fields = listOf("Uploading story")))
        assertTrue(matches(app = "com.instagram.android", appName = "Instagram", fields = listOf("Uploading post")))
        assertTrue(matches(app = "com.whatsapp", appName = "WhatsApp", fields = listOf("WhatsApp", "Backing up")))
        assertTrue(matches(app = "com.whatsapp", appName = "WhatsApp", fields = listOf("Backup in progress")))
    }

    @Test
    fun keepsRealMessagesAndAmbiguousOrUnverifiedStatuses() {
        assertFalse(matches(app = "com.example.other"))
        assertFalse(matches(fields = listOf("Gmail", "syncing")))
        assertFalse(matches(fields = listOf("Gmail", "Please check syncing new emails")))
        assertFalse(matches(fields = listOf("Alice", "Syncing new emails")))
        assertFalse(matches(fields = listOf("Gmail", "Syncing new emails", "Meet me today")))
        assertFalse(matches(fields = listOf("Gmail", "Sync failed")))
        assertFalse(matches(fields = listOf("Gmail", "Syncing mail failed")))
        assertFalse(matches(app = "com.instagram.android", appName = "Instagram", fields = listOf("Upload complete")))
        assertFalse(matches(app = "com.whatsapp", appName = "WhatsApp", fields = listOf("Backup failed")))
        assertFalse(matches(category = "email"))
        assertFalse(matches(category = "msg"))
        assertFalse(matches(category = "err"))
        assertFalse(matches(conversation = true))
        assertFalse(matches(max = 0, progress = null))
        assertFalse(matches(max = 100, progress = null))
        assertFalse(matches(max = 100, progress = 100))
        assertFalse(matches(max = 100, progress = -1))
    }
}
