package com.notificationhandler.notification_handler

import org.junit.Assert.assertEquals
import org.junit.Test

class NotificationMessagePaddingTest {
    @Test
    fun removesObservedTrailingPaddingBeforeTruncation() {
        val padding = ("\u200c\u2003 ").repeat(400)
        assertEquals(
            "First line\n\nLast sentence.",
            NotificationMessagePadding.clean("First line\n\nLast sentence.\n$padding\u200c")
        )
    }

    @Test
    fun preservesMeaningfulFormattingAndTextFollowingSimilarSequences() {
        val messages = listOf(
            "فارسی\u200c",
            "👩\u200d💻",
            "text\n\u200c\u2003 \u200c\u2003",
            "text\n${("\u200c\u2003 ").repeat(4)}visible",
            "text ${("\u200c\u2003 ").repeat(4)}",
        )
        for (message in messages) {
            assertEquals(message.trimEnd(), NotificationMessagePadding.clean(message))
        }
    }

    @Test
    fun trimsOrdinaryTrailingWhitespaceWithoutRemovingInternalLines() {
        assertEquals("first\n\nsecond", NotificationMessagePadding.clean("first\n\nsecond \n"))
    }
}
