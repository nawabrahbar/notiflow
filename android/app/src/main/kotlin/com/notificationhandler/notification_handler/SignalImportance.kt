package com.notificationhandler.notification_handler

import java.util.Locale

data class ImportanceResult(
    val isImportant: Boolean,
    val reason: String
)

/**
 * Pure-Kotlin offline notification importance classifier.
 * Never transmits data off-device.
 */
object SignalImportance {
    const val BURST_THRESHOLD = 3
    const val BURST_WINDOW_MS = 5 * 60 * 1000L

    private val otpContextRegex = Regex(
        """\b(?:otp|one[\s-]*time|verif(?:y|ication)|auth(?:entication)?|security\s*code|passcode|pin|code|2fa|mfa)\b""",
        RegexOption.IGNORE_CASE
    )
    private val otpDigitRegex = Regex("""\b\d{4,8}\b""")

    private val securityRegex = Regex(
        """\b(?:security\s*alert|unauthorized|unusual\s*activity|suspicious|login\s*attempt|new\s*sign[\s-]*in|password\s*(?:changed|reset)|account\s*(?:locked|compromised)|fraud)\b""",
        RegexOption.IGNORE_CASE
    )
    private val paymentRegex = Regex(
        """\b(?:payment|transaction|debited|credited|charged|invoice|receipt|refund|bank|upi|transfer|card\s*(?:used|declined)|withdrawal|deposit|paid|due\s*date|overdue)\b""",
        RegexOption.IGNORE_CASE
    )
    private val deliveryRegex = Regex(
        """\b(?:deliver(?:y|ed)|out\s*for\s*delivery|shipped|dispatched|parcel|package|courier|arriving\s*today|tracking|order\s*(?:confirmed|ready|arrived)|rider)\b""",
        RegexOption.IGNORE_CASE
    )
    private val urgentRegex = Regex(
        """\b(?:urgent|emergency|asap|immediately|critical|action\s*required|important|alert|deadline|final\s*notice|missed\s*call)\b""",
        RegexOption.IGNORE_CASE
    )

    fun classify(
        title: String,
        message: String,
        subText: String = "",
        isVip: Boolean = false,
        burstCount: Int = 0,
        importantKeywords: List<String> = emptyList(),
        ignoredKeywords: List<String> = emptyList(),
        importantSenders: Map<String, List<String>> = emptyMap(),
        ignoredSenders: Map<String, List<String>> = emptyMap(),
        appKey: String = "",
        senderName: String = ""
    ): ImportanceResult {
        if (isVip) {
            return ImportanceResult(isImportant = true, reason = "VIP sender")
        }

        val normalizedSender = senderName.trim()
        if (normalizedSender.isNotEmpty() && appKey.isNotBlank()) {
            val ignoredForApp = lookupSenders(ignoredSenders, appKey)
            if (ignoredForApp.any { it.equals(normalizedSender, ignoreCase = true) }) {
                return ImportanceResult(isImportant = false, reason = "")
            }
            val importantForApp = lookupSenders(importantSenders, appKey)
            if (importantForApp.any { it.equals(normalizedSender, ignoreCase = true) }) {
                return ImportanceResult(isImportant = true, reason = "Important sender")
            }
        }

        val combinedText = listOf(title, message, subText)
            .filter { it.isNotBlank() }
            .joinToString(" ")

        if (combinedText.isNotBlank()) {
            if (otpContextRegex.containsMatchIn(combinedText) && otpDigitRegex.containsMatchIn(combinedText)) {
                return ImportanceResult(isImportant = true, reason = "OTP detected")
            }

            val lowerText = combinedText.lowercase(Locale.ROOT)
            val isKeywordIgnored = ignoredKeywords.any { kw ->
                val trimmed = kw.trim()
                trimmed.isNotEmpty() && lowerText.contains(trimmed.lowercase(Locale.ROOT))
            }

            if (!isKeywordIgnored) {
                val matchesCustomKeyword = importantKeywords.any { kw ->
                    val trimmed = kw.trim()
                    trimmed.isNotEmpty() && lowerText.contains(trimmed.lowercase(Locale.ROOT))
                }
                if (matchesCustomKeyword) {
                    return ImportanceResult(isImportant = true, reason = "Urgent keyword")
                }
                if (securityRegex.containsMatchIn(combinedText)) {
                    return ImportanceResult(isImportant = true, reason = "Security")
                }
                if (paymentRegex.containsMatchIn(combinedText)) {
                    return ImportanceResult(isImportant = true, reason = "Payment")
                }
                if (deliveryRegex.containsMatchIn(combinedText)) {
                    return ImportanceResult(isImportant = true, reason = "Delivery")
                }
                if (urgentRegex.containsMatchIn(combinedText)) {
                    return ImportanceResult(isImportant = true, reason = "Urgent keyword")
                }
            }
        }

        if (burstCount >= BURST_THRESHOLD) {
            return ImportanceResult(isImportant = true, reason = "Repeated messages")
        }

        return ImportanceResult(isImportant = false, reason = "")
    }

    private fun lookupSenders(map: Map<String, List<String>>, appKey: String): List<String> {
        map[appKey]?.let { return it }
        return map.entries.firstOrNull { it.key.equals(appKey, ignoreCase = true) }?.value ?: emptyList()
    }
}
