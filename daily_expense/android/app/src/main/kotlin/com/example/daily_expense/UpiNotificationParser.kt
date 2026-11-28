package com.example.daily_expense

import java.util.Locale

data class ParsedUpiPayment(
    val amount: Double,
    val merchant: String,
    val payeeVpa: String?,
    val utrRef: String?,
    val source: String,
    val sourceApp: String,
    val rawNote: String,
    val occurredAtMillis: Long,
)

object UpiNotificationParser {

    private val BLOCKED_PACKAGES = setOf(
        "com.whatsapp",
        "com.whatsapp.w4b",
        "org.telegram.messenger",
        "org.telegram.messenger.web",
        "com.instagram.android",
        "com.facebook.orca",
        "com.facebook.katana",
        "com.snapchat.android",
        "com.discord",
        "com.slack",
        "com.microsoft.teams",
        "com.google.android.gm",
        "com.android.chrome",
    )

    private val KNOWN_PAYMENT_PACKAGES = setOf(
        "money.super.payments",                     // super.money
        "com.google.android.apps.nbu.paisa.user",   // Google Pay
        "com.phonepe.app",                          // PhonePe
        "com.phonepe.app.business",                 // PhonePe Business
        "net.one97.paytm",                          // Paytm
        "in.org.npci.upiapp",                       // BHIM
        "com.dreamplug.androidapp",                 // CRED
        "in.amazon.mShop.android.shopping",         // Amazon Pay
        "com.naviapp",                              // Navi UPI
        "indwin.c3.shareapp",                       // slice
        "money.jupiter",                            // Jupiter
        "com.epifi.paisa",                          // Fi Money
        "com.csam.icici.bank.imobile",              // ICICI iMobile
        "com.sbi.lotusintouch",                     // YONO SBI
        "com.sbi.SBIFreedomPlus",                   // SBI
        "com.snapwork.hdfc",                        // HDFC Bank
        "com.hdfcbank.payzapp",                     // PayZapp
        "com.axis.mobile",                          // Axis Mobile
        "com.msf.kbank.mobile",                     // Kotak811 / Kotak
        "com.idfcfirstbank.optimus",                // IDFC FIRST
        "com.google.android.apps.messaging",        // Google Messages
        "com.samsung.android.messaging",            // Samsung Messages
    )

    private val IGNORE_KEYWORDS = listOf(
        "received",
        "credited",
        "refund",
        "cashback",
        "reward",
        "won ",
        "request",
        "requested",
        "collect",
        "declined",
        "failed",
        "unsuccessful",
        "reversed",
        "otp",
        "one time password",
        "verification code",
        "bill generated",
        "is due",
        "due on",
        "autopay mandate",
        "available bal",
        "avl bal",
    )

    private val DEBIT_KEYWORDS = listOf(
        "paid",
        "sent",
        "debited",
        "spent",
        "payment of",
        "transferred",
        "purchase",
        "withdrawn",
    )

    private val FINANCIAL_CONTEXT_KEYWORDS = listOf(
        "upi",
        "vpa",
        "a/c",
        "acct",
        "account",
        "bank",
        "utr",
        "ref no",
        "txn",
        "transaction",
        "card",
        "@",
    )

    private val AMOUNT_REGEX = Regex(
        """(?:₹|rs\.?|inr)\s*([0-9]{1,3}(?:,[0-9]{2,3})*(?:\.[0-9]{1,2})?|[0-9]+(?:\.[0-9]{1,2})?)""",
        RegexOption.IGNORE_CASE
    )

    private val UTR_REGEX = Regex(
        """(?:upi\s*(?:ref|txn|transaction)?\s*(?:no|id)?|utr|ref\s*no)[:\s#-]*([0-9]{12})""",
        RegexOption.IGNORE_CASE
    )

    private val VPA_REGEX = Regex("""([a-zA-Z0-9._-]+@[a-zA-Z0-9]+)""")

    private val PAYEE_REGEX = Regex(
        """\b(?:paid|sent|debited|spent|transferred)?[^a-z0-9]*(?:₹|rs\.?|inr)?\s*[0-9,.]*\s*(?:to|at|towards|info[:\s]+upi/[a-z]+/[0-9]+/)\s*([a-zA-Z0-9 &._'-]{2,60})""",
        RegexOption.IGNORE_CASE
    )

    private val TITLE_PAID_TO_REGEX = Regex(
        """^(?:paid|sent)\s+(?:₹|rs\.?|inr)?\s*[0-9,.]+\s+to\s+(.+)$""",
        RegexOption.IGNORE_CASE
    )

    fun parse(
        packageName: String,
        title: String,
        text: String,
        bigText: String,
        postTimeMillis: Long,
    ): ParsedUpiPayment? {
        if (packageName in BLOCKED_PACKAGES) return null

        val body = if (bigText.length > text.length) bigText else text
        val combined = listOf(title.trim(), body.trim())
            .filter { it.isNotEmpty() }
            .joinToString(" | ")
        if (combined.isBlank()) return null

        val lower = combined.lowercase(Locale.ROOT)

        if (IGNORE_KEYWORDS.any { lower.contains(it) }) return null
        if (DEBIT_KEYWORDS.none { lower.contains(it) }) return null

        if (packageName !in KNOWN_PAYMENT_PACKAGES &&
            FINANCIAL_CONTEXT_KEYWORDS.none { lower.contains(it) }
        ) {
            return null
        }

        return buildPayment(
            title = title.trim(),
            body = body.trim(),
            combined = combined,
            source = "upi_notification",
            sourceApp = packageName,
            timestampMillis = postTimeMillis,
        )
    }

    fun parseSms(
        sender: String,
        body: String,
        timestampMillis: Long,
    ): ParsedUpiPayment? {
        val cleanSender = sender.trim()
        // Ignore personal 10-digit phone numbers completely.
        val digitsOnly = cleanSender.replace(Regex("""[^0-9]"""), "")
        if (cleanSender.startsWith("+") || digitsOnly.length >= 10) return null

        val cleanBody = body.trim()
        if (cleanBody.isBlank()) return null

        val lower = cleanBody.lowercase(Locale.ROOT)
        if (IGNORE_KEYWORDS.any { lower.contains(it) }) return null
        if (DEBIT_KEYWORDS.none { lower.contains(it) }) return null
        if (FINANCIAL_CONTEXT_KEYWORDS.none { lower.contains(it) }) return null

        return buildPayment(
            title = "",
            body = cleanBody,
            combined = cleanBody,
            source = "sms",
            sourceApp = cleanSender.ifEmpty { "BANK_SMS" },
            timestampMillis = timestampMillis,
        )
    }

    private fun buildPayment(
        title: String,
        body: String,
        combined: String,
        source: String,
        sourceApp: String,
        timestampMillis: Long,
    ): ParsedUpiPayment? {
        val amountMatch = AMOUNT_REGEX.find(combined) ?: return null
        val rawAmount = amountMatch.groupValues[1].replace(",", "")
        val amount = rawAmount.toDoubleOrNull() ?: return null
        if (amount <= 0.0 || amount > 10_000_000.0) return null

        val vpa = VPA_REGEX.find(combined)?.groupValues?.getOrNull(1)?.lowercase(Locale.ROOT)
        val utr = UTR_REGEX.find(combined)?.groupValues?.getOrNull(1)
        val merchant = extractMerchant(title, body, vpa)

        return ParsedUpiPayment(
            amount = amount,
            merchant = merchant,
            payeeVpa = vpa,
            utrRef = utr,
            source = source,
            sourceApp = sourceApp,
            rawNote = combined.take(300),
            occurredAtMillis = if (timestampMillis > 0) timestampMillis else System.currentTimeMillis(),
        )
    }

    private fun extractMerchant(title: String, body: String, vpa: String?): String {
        TITLE_PAID_TO_REGEX.find(title)?.groupValues?.getOrNull(1)?.let { candidate ->
            val cleaned = cleanPayeeName(candidate)
            if (cleaned.isNotBlank()) return cleaned
        }

        val searchSpace = "$title$body".trim()
        PAYEE_REGEX.find(searchSpace)?.groupValues?.getOrNull(1)?.let { candidate ->
            val cleaned = cleanPayeeName(candidate)
            if (cleaned.isNotBlank()) return cleaned
        }

        val lowerTitle = title.lowercase(Locale.ROOT)
        if (title.length in 2..45 &&
            !lowerTitle.contains("payment") &&
            !lowerTitle.contains("debited") &&
            !lowerTitle.contains("alert") &&
            !lowerTitle.contains("super.money") &&
            !lowerTitle.contains("google pay") &&
            !lowerTitle.contains("phonepe") &&
            !lowerTitle.contains("paytm") &&
            AMOUNT_REGEX.find(title) == null
        ) {
            val cleaned = cleanPayeeName(title)
            if (cleaned.isNotBlank()) return cleaned
        }

        if (!vpa.isNullOrBlank() && vpa.contains("@")) {
            val handle = vpa.substringBefore("@")
                .replace(Regex("""[._-]+"""), " ")
                .replace(Regex("""\d+$"""), "")
                .trim()
            if (handle.length >= 2) {
                return handle.split(" ")
                    .filter { it.isNotBlank() }
                    .joinToString(" ") { word ->
                        word.replaceFirstChar { it.titlecase(Locale.ROOT) }
                    }
            }
        }

        return "UPI Payment"
    }

    private fun cleanPayeeName(raw: String): String {
        var name = raw
            .split(
                Regex(
                    """\b(?:via|using|from|on|for|upi|ref|utr|txn|a/c|acct|id|avl|bal)\b""",
                    RegexOption.IGNORE_CASE
                )
            )
            .firstOrNull()
            .orEmpty()

        name = name.substringBefore("(").substringBefore("@")
        name = name.replace(Regex("""[^a-zA-Z0-9 &._'-]"""), " ")
        name = name.replace(Regex("""\s+"""), " ").trim(' ', '.', '-', '_')
        return name.take(80)
    }
}