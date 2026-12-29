package com.notificationhandler.notification_handler

import java.util.Locale

internal object BackgroundStatusFilter {
    private val phrases = mapOf(
        "com.google.android.gm" to setOf("syncing new emails", "syncing mail"),
        "com.snapchat.android" to setOf("updating messages"),
        "com.instagram.android" to setOf("uploading story", "uploading post"),
        "com.whatsapp" to setOf("backing up", "backup in progress")
    )
    private val statusCategories = setOf("", "progress", "service", "status")

    fun shouldExclude(
        packageName: String,
        appName: String,
        category: String,
        textFields: List<String>,
        progressIndeterminate: Boolean,
        progressMax: Int,
        progress: Int?,
        hasConversationOrGroup: Boolean
    ): Boolean {
        val expected = phrases[packageName] ?: return false
        if (hasConversationOrGroup || category !in statusCategories) return false
        val activeProgress = progressIndeterminate ||
            (progressMax > 0 && progress != null && progress >= 0 && progress < progressMax)
        if (!activeProgress) return false
        val app = appName.trim().lowercase(Locale.ROOT)
        val fields = textFields.map { it.trim().lowercase(Locale.ROOT) }.filter { it.isNotEmpty() }
        return fields.any { it in expected } && fields.all { it in expected || (app.isNotEmpty() && it == app) }
    }
}
