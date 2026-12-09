package com.notificationhandler.notification_handler

/** Conservative local heuristics, not a guarantee that every secret is detected. */
object SensitiveContent {
    const val HIDDEN = "Sensitive content hidden"

    private val secretContext = Regex(
        """(?i)\b(?:otp|one[\s-]*time|verification|verify|authentication|auth|security|login|sign[\s-]*in|passcode|password|passwd|pin|recovery|backup|code|token)\b"""
    )
    private val codeValue = Regex("""(?i)\b(?=[a-z0-9-]{4,32}\b)(?=[a-z0-9-]*\d)[a-z0-9]+(?:-[a-z0-9]+)*\b""")
    private val contextualCode = Regex(
        """(?i:\b(?:verification|authentication|security|recovery|backup|one[\s-]*time)\s+(?:code|token|key)\b|\botp\b)\s*(?i:(?:is|of)\s+)?[:#=-]?\s*(?:\d{3,4}[ \t-]\d{3,4}|[A-Z]{4,10})\b"""
    )
    private val passwordValue = Regex("""(?i)\b(?:password|passwd|passcode)\s*(?:is\s+|[:=#]\s*)\S+""")
    private val financialContext = Regex(
        """(?i)\b(?:bank|account|card|credit|debit|payment|transaction|transfer|balance|iban|swift|routing|cvv|cvc|salary|amount|paid|purchase|withdrawal|deposit)\b"""
    )
    private val financialValue = Regex(
        """(?i)(?:[$€£₹]\s*\d|\b\d[\d,.]*\s*(?:usd|eur|gbp|inr)\b|\b\d[\d\s-]{3,}\d\b|\b(?:cvv|cvc|iban|account|card|routing)\s*(?:number|no\.?|:|#)\s*[a-z0-9*•-]{3,})"""
    )

    fun containsSensitiveContent(title: String, message: String, subText: String): Boolean {
        val text = listOf(title, message, subText).joinToString("\n")
        val secret = secretContext.containsMatchIn(text) && codeValue.containsMatchIn(text)
        return secret || contextualCode.containsMatchIn(text) || passwordValue.containsMatchIn(text) ||
            (financialContext.containsMatchIn(text) && financialValue.containsMatchIn(text))
    }
}
