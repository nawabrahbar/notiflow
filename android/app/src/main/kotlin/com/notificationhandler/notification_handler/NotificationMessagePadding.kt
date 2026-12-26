package com.notificationhandler.notification_handler

internal object NotificationMessagePadding {
    private val trailingPadding = Regex(
        """\r?\n(?:[ \t\u00a0]*\u200c\u2003){3,}[ \t\u00a0]*\u200c?[ \t\u00a0\r\n]*$"""
    )

    fun clean(message: String): String =
        message.replace(trailingPadding, "").trimEnd()
}
