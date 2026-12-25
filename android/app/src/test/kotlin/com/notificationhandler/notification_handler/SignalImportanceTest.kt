package com.notificationhandler.notification_handler

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class SignalImportanceTest {

    @Test
    fun vipSenderAlwaysMarkedImportant() {
        val result = SignalImportance.classify(
            title = "Mom",
            message = "Dinner at 7",
            isVip = true,
            ignoredKeywords = listOf("dinner")
        )
        assertTrue(result.isImportant)
        assertEquals("VIP sender", result.reason)
    }

    @Test
    fun otpWithContextAndDigitsIsImportant() {
        val result = SignalImportance.classify(
            title = "Bank",
            message = "Your verification code is 492018. Do not share."
        )
        assertTrue(result.isImportant)
        assertEquals("OTP detected", result.reason)
    }

    @Test
    fun digitsWithoutOtpContextAreNotOtp() {
        val result = SignalImportance.classify(
            title = "Store",
            message = "Save 1500 points on order 12345"
        )
        assertFalse(result.isImportant)
    }

    @Test
    fun securityPaymentDeliveryAndUrgentKeywordsClassified() {
        val security = SignalImportance.classify(
            title = "Account",
            message = "Security alert: new sign-in from Linux"
        )
        assertTrue(security.isImportant)
        assertEquals("Security", security.reason)

        val payment = SignalImportance.classify(
            title = "Bank",
            message = "UPI payment of 250 debited"
        )
        assertTrue(payment.isImportant)
        assertEquals("Payment", payment.reason)

        val delivery = SignalImportance.classify(
            title = "Courier",
            message = "Your parcel is out for delivery"
        )
        assertTrue(delivery.isImportant)
        assertEquals("Delivery", delivery.reason)

        val urgent = SignalImportance.classify(
            title = "Lead",
            message = "Need your review ASAP"
        )
        assertTrue(urgent.isImportant)
        assertEquals("Urgent keyword", urgent.reason)
    }

    @Test
    fun customSendersAndIgnoredOverridesRespected() {
        val importantSender = SignalImportance.classify(
            title = "Alice",
            message = "Hey there",
            appKey = "com.whatsapp:0",
            senderName = "Alice",
            importantSenders = mapOf("com.whatsapp:0" to listOf("alice"))
        )
        assertTrue(importantSender.isImportant)
        assertEquals("Important sender", importantSender.reason)

        val ignoredSender = SignalImportance.classify(
            title = "PromoBot",
            message = "URGENT action required!",
            appKey = "com.whatsapp:0",
            senderName = "PromoBot",
            ignoredSenders = mapOf("com.whatsapp:0" to listOf("promobot"))
        )
        assertFalse(ignoredSender.isImportant)

        val ignoredKeyword = SignalImportance.classify(
            title = "Shop",
            message = "Urgent flash sale",
            ignoredKeywords = listOf("flash sale")
        )
        assertFalse(ignoredKeyword.isImportant)

        val customImportantKeyword = SignalImportance.classify(
            title = "Clinic",
            message = "Your lab report is ready",
            importantKeywords = listOf("lab report")
        )
        assertTrue(customImportantKeyword.isImportant)
        assertEquals("Urgent keyword", customImportantKeyword.reason)
    }

    @Test
    fun burstThresholdTriggersAtThreeMessages() {
        val below = SignalImportance.classify(
            title = "Friend",
            message = "ping",
            burstCount = SignalImportance.BURST_THRESHOLD - 1
        )
        assertFalse(below.isImportant)

        val atThreshold = SignalImportance.classify(
            title = "Friend",
            message = "ping",
            burstCount = SignalImportance.BURST_THRESHOLD
        )
        assertTrue(atThreshold.isImportant)
        assertEquals("Repeated messages", atThreshold.reason)
    }
}
