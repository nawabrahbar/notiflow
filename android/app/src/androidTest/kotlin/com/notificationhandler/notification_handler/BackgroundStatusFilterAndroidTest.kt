package com.notificationhandler.notification_handler

import android.app.Notification
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class BackgroundStatusFilterAndroidTest {
    @Test
    fun readsAndroidProgressAndRejectsConversationAndExtraContent() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val listener = NotificationHandlerListenerService()
        fun notification(text: String): Notification =
            Notification.Builder(context, "test")
                .setContentTitle("Gmail")
                .setContentText(text)
                .setProgress(100, 25, false)
                .build()
        fun matches(notification: Notification) =
            listener.isBackgroundStatus(notification, "com.google.android.gm", "Gmail", "", false)

        assertTrue(matches(notification("Syncing mail")))
        assertFalse(matches(notification("A message about syncing mail")))
        assertFalse(matches(notification("Syncing mail").apply {
            extras.putCharSequence(Notification.EXTRA_SUB_TEXT, "Someone@example.com")
        }))
        assertFalse(matches(notification("Syncing mail").apply {
            extras.putCharSequence(Notification.EXTRA_CONVERSATION_TITLE, "Alice")
        }))
        assertFalse(listener.isBackgroundStatus(notification("Syncing mail"), "com.google.android.gm", "Gmail", "", true))
    }
}
