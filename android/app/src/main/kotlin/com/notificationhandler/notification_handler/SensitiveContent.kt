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

    private val contextualCodeMask = Regex(
        """((?i:\b(?:verification|authentication|security|recovery|backup|one[\s-]*time)\s+(?:code|token|key)\b|\botp\b)\s*(?i:(?:is|of)\s+)?[:#=-]?\s*)((?:\d{3,4}[ \t-]\d{3,4}|[A-Z]{4,10})\b)"""
    )
    private val passwordMask = Regex("""(?i)(\b(?:password|passwd|passcode)\s*(?:is\s+|[:=#]\s*))(\S+)""")
    private val labeledFinancialMask = Regex(
        """(?i)(\b(?:cvv|cvc|iban|account|card|routing)\s*(?:number|no\.?|:|#)\s*)([a-z0-9*•-]{3,})"""
    )
    private val currencyFinancialMask = Regex("""(?i)(?:[$€£₹]\s*\d[\d,.]*|\b\d[\d,.]*\s*(?:usd|eur|gbp|inr)\b)""")
    private val numericFinancialMask = Regex("""\b\d[\d\s-]{3,}\d\b""")

    private fun maskToken(token: String): String =
        token.map { ch -> if (ch.isLetterOrDigit()) '*' else ch }.joinToString("")

    fun containsSensitiveContent(title: String, message: String, subText: String): Boolean {
        val text = listOf(title, message, subText).joinToString("\n")
        val secret = secretContext.containsMatchIn(text) && codeValue.containsMatchIn(text)
        return secret || contextualCode.containsMatchIn(text) || passwordValue.containsMatchIn(text) ||
            (financialContext.containsMatchIn(text) && financialValue.containsMatchIn(text))
    }

    fun redactTitle(title: String): String {
        if (title.isBlank()) return title
        var result = passwordMask.replace(title) { match ->
            "${match.groupValues[1]}****"
        }
        result = contextualCodeMask.replace(result) { match ->
            "${match.groupValues[1]}${maskToken(match.groupValues[2])}"
        }
        result = codeValue.replace(result) { match ->
            maskToken(match.value)
        }
        result = labeledFinancialMask.replace(result) { match ->
            "${match.groupValues[1]}${maskToken(match.groupValues[2])}"
        }
        if (financialContext.containsMatchIn(title)) {
            result = currencyFinancialMask.replace(result) { match ->
                maskToken(match.value)
            }
            result = numericFinancialMask.replace(result) { match ->
                maskToken(match.value)
            }
        }
        return result
    }
}
