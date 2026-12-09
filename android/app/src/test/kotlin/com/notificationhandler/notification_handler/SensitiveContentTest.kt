package com.notificationhandler.notification_handler

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class SensitiveContentTest {
    @Test
    fun detectsSecretsAndFinancialDetailsAcrossFields() {
        for ((title, message, subText) in listOf(
            Triple("Login", "Your verification code is 123456", ""),
            Triple("Login", "Your verification code is 123 456", ""),
            Triple("Login", "Your verification code is ABCDEF", ""),
            Triple("Verification code", "ABCDEF", ""),
            Triple("OTP", "123456", ""),
            Triple("Login", "Your code is 123456", ""),
            Triple("Recovery", "Use backup code A1B2-C3D4", ""),
            Triple("Password", "password: abcDef123", ""),
            Triple("Bank", "Payment of $42.50", ""),
            Triple("Account", "", "number: 12345678")
        )) {
            assertTrue("$title / $message / $subText", SensitiveContent.containsSensitiveContent(title, message, subText))
        }
    }

    @Test
    fun ordinaryMessagesAndUnrelatedNumbersAreNotHidden() {
        assertFalse(SensitiveContent.containsSensitiveContent("Chat", "See you at 1234 Main Street", ""))
        assertFalse(SensitiveContent.containsSensitiveContent("Weather", "Temperature 21", ""))
        assertFalse(SensitiveContent.containsSensitiveContent("Security", "An update is available", ""))
        assertFalse(SensitiveContent.containsSensitiveContent("Verification", "Your verification code is outdated", ""))
        assertFalse(SensitiveContent.containsSensitiveContent("Code review", "The code is BROKEN", ""))
        assertFalse(SensitiveContent.containsSensitiveContent("Chat", "Meet at 123 456 Main Street", ""))
    }
}
