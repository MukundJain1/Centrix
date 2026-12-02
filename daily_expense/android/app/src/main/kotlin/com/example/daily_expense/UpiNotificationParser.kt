package com.example.daily_expense

import java.util.Locale

data class ParsedUpiPayment(
    val amount: Double,
    val merchant: String,
    val payeeVpa: String?,
    val utrRef: String?,
    val txType: String,
    val paymentMode: String,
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

    private val ALWAYS_IGNORE_KEYWORDS = listOf(
        "collect request",
        "payment request",
        "has requested",
        "requested money",
        "requested ₹",
        "requested rs",
        "declined",
        "failed",
        "unsuccessful",
        "otp",
        "one time password",
        "verification code",
        "bill generated",
        "is due",
        "due on",
        "autopay mandate",
        "personal loan",
        "instant loan",
        "pre-approved",
        "preapproved",
        "loan offer",
        "loan upto",
        "loan up to",
        "get loan",
        "get a loan",
        "eligible for",
        "eligibility",
        "check your",
        "check limit",
        "credit limit",
        "credit line",
        "pay later",
        "paylater",
        "apply now",
        "avail now",
        "claim now",
        "minimum balance",
        "min balance",
        "low balance",
        "amb not maintained",
        "eod balance",
        "closing balance",
        "opening balance",
        "balance as on",
        "balance in a/c",
        "balance in your a/c",
        "a/c balance is",
        "account balance is",
        "your balance is",
        "net balance",
        "ledger bal",
        "clear bal",
    )

    private val BALANCE_ONLY_PREFIX_REGEX = Regex(
        """^\s*(?:dear\s+customer[,\s]*)?(?:your\s+|ur\s+)?(?:available|avl|clear|current|ledger|total|a/c|acct|account)?\s*bal(?:ance)?\b""",
        RegexOption.IGNORE_CASE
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

    private val CREDIT_KEYWORDS = listOf(
        "credited",
        "received",
        "deposited",
        "refund",
        "refunded",
        "cashback",
        "salary",
        "reversed",
        "reversal",
        "clearing",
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
        "refund",
        "salary",
        "cashback",
        "@",
    )

    private val KNOWN_BRANDS = listOf(
        "myntra",
        "amazon",
        "flipkart",
        "swiggy",
        "zomato",
        "blinkit",
        "zepto",
        "instamart",
        "uber",
        "ola",
        "rapido",
        "ajio",
        "nykaa",
        "meesho",
        "irctc",
        "makemytrip",
        "goibibo",
        "bookmyshow",
        "bigbasket",
        "decathlon",
        "croma",
    )

    private val BANK_ACCOUNT_NOISE = listOf(
        "credit alert",
        "debit alert",
        "hdfc bank",
        "icici bank",
        "sbi bank",
        "state bank",
        "axis bank",
        "kotak bank",
        "idfc bank",
        "yes bank",
        "punjab national",
        "bank of baroda",
        "canara bank",
        "union bank",
        "bank a/c",
        "bank a",
        "a/c",
        "acct",
        "account",
        "from hdfc",
        "from icici",
        "from sbi",
        "from axis",
        "from kotak",
        "your a/c",
        "ur a/c",
        "saving a/c",
        "savings a/c",
        "current a/c",
        "upi",
        "vpa",
        "neft",
        "imps",
        "rtgs",
        "clearing",
        "transfer",
        "bank",
        "info",
        "p2a",
        "p2m",
        "cr",
        "dr",
        "na",
        "none",
        "null",
        "self",
    )

    private val AMOUNT_REGEX = Regex(
        """(?:₹|rs\.?|inr)\s*((?:[0-9]{1,3}(?:,[0-9]{2,3})+|[0-9]+)(?:\.[0-9]{1,2})?)(?!\d)""",
        RegexOption.IGNORE_CASE
    )

    private val UTR_REGEX = Regex(
        """(?:upi\s*(?:ref|txn|transaction)?\s*(?:no|id)?|utr|ref\s*no|ref)[:\s#-]*([0-9]{12})""",
        RegexOption.IGNORE_CASE
    )

    private val VPA_REGEX = Regex("""([a-zA-Z0-9._-]+@[a-zA-Z0-9]+)""")

    private val VPA_WITH_PAREN_NAME_REGEX = Regex(
        """[a-zA-Z0-9._-]+@[a-zA-Z0-9]+\s*\(([^()]{2,50})\)""",
        RegexOption.IGNORE_CASE
    )

    private val UPI_SLASH_SEGMENT_REGEX = Regex(
        """\bupi/(?:p2a|p2m|cr|dr|ar|ab)/[0-9]{6,16}/([^/\n()]{2,50})""",
        RegexOption.IGNORE_CASE
    )

    private val NEFT_IMPS_SENDER_REGEX = Regex(
        """\b(?:neft|imps|rtgs)\s*(?:cr)?[-/\s]+(?:[a-zA-Z]{4}0[a-zA-Z0-9]{6}|[0-9]{9,16})[-/\s]+([a-zA-Z][a-zA-Z0-9 &._'-]{2,55}?)(?=\s*(?:[-/]|\bon\b|\bref\b|\butr\b|\binto\b|\bto\b|\(|$))""",
        RegexOption.IGNORE_CASE
    )

    private val SENT_YOU_REGEX = Regex(
        """^([a-zA-Z0-9 &._'-]{2,50})\s+(?:has\s+)?sent\s+(?:you\s+)?(?:₹|rs\.?|inr)""",
        RegexOption.IGNORE_CASE
    )

    private val CREDIT_FROM_REGEX = Regex(
        """(?:received\s+(?:₹|rs\.?|inr)?\s*[0-9,.]*\s*from|credited\s+(?:to\s+.*?\s+)?(?:by|from)|from\s+(?:vpa\s+)?|by\s+vpa\s+|by\s+transfer\s*[-–:]?\s*)([a-zA-Z0-9 @._'-]{2,60}?)(?=\s*(?:\n|\bon\b|\bvia\b|\bref\b|\butr\b|\bupi\b|\btxn\b|\binto\b|\bto\b|\(|/|$))""",
        RegexOption.IGNORE_CASE
    )

    private val EXPLICIT_TO_REGEX = Regex(
        """(?:^|\n|\s)to\s+(?:vpa\s+[a-zA-Z0-9._-]+@[a-zA-Z0-9]+\s*[-–(:]?\s*)?([a-zA-Z0-9 &._'-]{2,60}?)(?=\s*(?:\n|\bon\b|\bvia\b|\busing\b|\bref\b|\butr\b|\bupi\b|\btxn\b|\bfor\b|\bnot\b|\bif\b|\bcall\b|\bsms\b|\bavl\b|\bbal\b|\(|$))""",
        RegexOption.IGNORE_CASE
    )

    private val TRANSFER_TO_REGEX = Regex(
        """(?:paid\s+to|sent\s+to|transferred\s+to|trf\s+to|payment\s+to|debited\s+towards|spent\s+at|purchase\s+at)\s*([a-zA-Z0-9 &._'-]{2,60}?)(?=\s*(?:\n|\bon\b|\bvia\b|\bfrom\b|\bref\b|\butr\b|\bupi\b|\btxn\b|\bfor\b|\(|$))""",
        RegexOption.IGNORE_CASE
    )

    private val TITLE_PAID_TO_REGEX = Regex(
        """^(?:paid|sent)\s+(?:₹|rs\.?|inr)?\s*[0-9,.]+\s+to\s+(.+)$""",
        RegexOption.IGNORE_CASE
    )

    private fun stripBalanceSuffix(lower: String): String {
        return lower.split(
            Regex("""\b(?:avl\s*bal|available\s*bal|clear\s*bal|ledger\s*bal|closing\s*bal|updated\s*bal)\b""")
        ).firstOrNull().orEmpty()
    }

    private fun resolveTxType(primaryLower: String): String? {
        val isCredit = CREDIT_KEYWORDS.any { primaryLower.contains(it) }
        val isDebit = DEBIT_KEYWORDS.any { primaryLower.contains(it) }
        if (!isCredit && !isDebit) return null
        if (isCredit) return "income"
        return "expense"
    }

    private fun inferPaymentMode(lower: String, vpa: String?, source: String): String {
        if (vpa != null || lower.contains("upi") || lower.contains("vpa") || source == "upi_notification") {
            return "upi"
        }
        if (lower.contains("card") || lower.contains("pos ") || lower.contains("ecom")) {
            return "card"
        }
        return "bank"
    }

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
        if (ALWAYS_IGNORE_KEYWORDS.any { lower.contains(it) }) return null
        if (BALANCE_ONLY_PREFIX_REGEX.containsMatchIn(combined)) return null

        val primaryLower = stripBalanceSuffix(lower)
        val txType = resolveTxType(primaryLower) ?: return null

        if (packageName !in KNOWN_PAYMENT_PACKAGES &&
            FINANCIAL_CONTEXT_KEYWORDS.none { lower.contains(it) }
        ) {
            return null
        }

        return buildPayment(
            title = title.trim(),
            body = body.trim(),
            combined = combined,
            txType = txType,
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
        val digitsOnly = cleanSender.replace(Regex("""[^0-9]"""), "")
        if (cleanSender.startsWith("+") || digitsOnly.length >= 10) return null

        val cleanBody = body.trim()
        if (cleanBody.isBlank()) return null

        val lower = cleanBody.lowercase(Locale.ROOT)
        if (ALWAYS_IGNORE_KEYWORDS.any { lower.contains(it) }) return null
        if (BALANCE_ONLY_PREFIX_REGEX.containsMatchIn(cleanBody)) return null
        if (FINANCIAL_CONTEXT_KEYWORDS.none { lower.contains(it) }) return null

        val primaryLower = stripBalanceSuffix(lower)
        val txType = resolveTxType(primaryLower) ?: return null

        return buildPayment(
            title = "",
            body = cleanBody,
            combined = cleanBody.replace(Regex("""\s+"""), " "),
            txType = txType,
            source = "sms",
            sourceApp = cleanSender.ifEmpty { "BANK_SMS" },
            timestampMillis = timestampMillis,
        )
    }

    private fun buildPayment(
        title: String,
        body: String,
        combined: String,
        txType: String,
        source: String,
        sourceApp: String,
        timestampMillis: Long,
    ): ParsedUpiPayment? {
        val primarySegment = combined.split(
            Regex("""\b(?:avl\s*bal|available\s*bal|clear\s*bal|ledger\s*bal|closing\s*bal)\b""", RegexOption.IGNORE_CASE)
        ).firstOrNull().orEmpty()

        val amountMatch = AMOUNT_REGEX.find(primarySegment) ?: return null
        val rawAmount = amountMatch.groupValues[1].replace(",", "")
        val amount = rawAmount.toDoubleOrNull() ?: return null
        if (amount <= 0.0 || amount > 10_000_000.0) return null

        val vpa = VPA_REGEX.find(combined)?.groupValues?.getOrNull(1)?.lowercase(Locale.ROOT)
        val utr = UTR_REGEX.find(combined)?.groupValues?.getOrNull(1)
        val merchant = extractMerchant(title, body, vpa, txType, sourceApp)
        val paymentMode = inferPaymentMode(combined.lowercase(Locale.ROOT), vpa, source)

        return ParsedUpiPayment(
            amount = amount,
            merchant = merchant,
            payeeVpa = vpa,
            utrRef = utr,
            txType = txType,
            paymentMode = paymentMode,
            source = source,
            sourceApp = sourceApp,
            rawNote = combined.take(300),
            occurredAtMillis = if (timestampMillis > 0) timestampMillis else System.currentTimeMillis(),
        )
    }

    private fun isBankHeaderNoise(candidate: String): Boolean {
        val lower = candidate.lowercase(Locale.ROOT).trim()
        if (lower.length < 2) return true
        if (lower.startsWith("upi ") || lower.startsWith("ref ") || lower.startsWith("utr ")) return true
        if (lower.matches(Regex("""[a-z]{4}0[a-z0-9]{6}"""))) return true
        if (lower.matches(Regex("""[0-9x*]+"""))) return true
        return BANK_ACCOUNT_NOISE.any {
            lower == it || lower.startsWith("$it ") || lower.contains("bank a/c") || lower.contains("alert")
        }
    }

    private fun vpaToReadableName(vpa: String?): String? {
        if (vpa.isNullOrBlank() || !vpa.contains("@")) return null
        var handle = vpa.substringBefore("@").lowercase(Locale.ROOT)
        handle = handle
            .replace(Regex("""\.(?:payu|rzp|razorpay|cashfree|bharatpe|paytm|ybl|oksbi|okicici|okaxis|okhdfcbank)$"""), "")
            .replace(Regex("""[._-]+"""), " ")
            .replace(Regex("""\d+$"""), "")
            .trim()
        if (handle.length < 2 || isBankHeaderNoise(handle)) return null
        return handle.split(" ")
            .filter { it.isNotBlank() }
            .joinToString(" ") { word ->
                word.replaceFirstChar { it.titlecase(Locale.ROOT) }
            }
    }

    private fun extractMerchant(
        title: String,
        body: String,
        vpa: String?,
        txType: String,
        sourceApp: String,
    ): String {
        val lowerAll = "$title $body $sourceApp".lowercase(Locale.ROOT)
        val multiLineSpace = "$title\n$body".trim()

        if (txType == "income") {
            val brand = KNOWN_BRANDS.firstOrNull { lowerAll.contains(it) }
            if (brand != null) {
                val niceBrand = brand.replaceFirstChar { it.titlecase(Locale.ROOT) }
                return if (lowerAll.contains("refund") || lowerAll.contains("reversal")) {
                    "$niceBrand Refund"
                } else {
                    niceBrand
                }
            }

            SENT_YOU_REGEX.find(multiLineSpace)?.groupValues?.getOrNull(1)?.let { candidate ->
                val cleaned = cleanPayeeName(candidate)
                if (!isBankHeaderNoise(cleaned)) return cleaned
            }

            VPA_WITH_PAREN_NAME_REGEX.find(multiLineSpace)?.groupValues?.getOrNull(1)?.let { paren ->
                val cleaned = cleanPayeeName(paren)
                if (!isBankHeaderNoise(cleaned)) return cleaned
            }

            UPI_SLASH_SEGMENT_REGEX.find(multiLineSpace)?.groupValues?.getOrNull(1)?.let { seg ->
                val cleaned = cleanPayeeName(seg)
                if (!isBankHeaderNoise(cleaned)) return cleaned
            }

            NEFT_IMPS_SENDER_REGEX.find(multiLineSpace)?.groupValues?.getOrNull(1)?.let { candidate ->
                val cleaned = cleanPayeeName(candidate)
                if (!isBankHeaderNoise(cleaned)) {
                    return if (lowerAll.contains("salary")) "$cleaned (Salary)" else cleaned
                }
            }

            for (match in CREDIT_FROM_REGEX.findAll(multiLineSpace)) {
                val candidate = match.groupValues.getOrNull(1).orEmpty().trim()
                if (candidate.contains("@")) {
                    vpaToReadableName(candidate.lowercase(Locale.ROOT))?.let { vpaName ->
                        return vpaName
                    }
                }
                val cleaned = cleanPayeeName(candidate)
                if (!isBankHeaderNoise(cleaned)) return cleaned
            }

            vpaToReadableName(vpa)?.let { return it }

            if (lowerAll.contains("salary") || lowerAll.contains("payroll")) return "Salary Credit"
            if (lowerAll.contains("refund") || lowerAll.contains("reversal") || lowerAll.contains("reversed")) return "Merchant Refund"
            if (lowerAll.contains("cashback") || lowerAll.contains("reward")) return "Cashback Credit"
            if (lowerAll.contains("neft")) return "NEFT Transfer Received"
            if (lowerAll.contains("imps")) return "IMPS Transfer Received"
            if (vpa != null || lowerAll.contains("upi")) return "UPI Transfer Received"
            return "Bank Credit Received"
        }

        TITLE_PAID_TO_REGEX.find(title)?.groupValues?.getOrNull(1)?.let { candidate ->
            val cleaned = cleanPayeeName(candidate)
            if (!isBankHeaderNoise(cleaned)) return cleaned
        }

        VPA_WITH_PAREN_NAME_REGEX.find(multiLineSpace)?.groupValues?.getOrNull(1)?.let { paren ->
            val cleaned = cleanPayeeName(paren)
            if (!isBankHeaderNoise(cleaned)) return cleaned
        }

        UPI_SLASH_SEGMENT_REGEX.find(multiLineSpace)?.groupValues?.getOrNull(1)?.let { seg ->
            val cleaned = cleanPayeeName(seg)
            if (!isBankHeaderNoise(cleaned)) return cleaned
        }

        TRANSFER_TO_REGEX.find(multiLineSpace)?.groupValues?.getOrNull(1)?.let { candidate ->
            val cleaned = cleanPayeeName(candidate)
            if (!isBankHeaderNoise(cleaned)) return cleaned
        }

        for (match in EXPLICIT_TO_REGEX.findAll(multiLineSpace)) {
            val candidate = match.groupValues.getOrNull(1).orEmpty()
            val cleaned = cleanPayeeName(candidate)
            if (!isBankHeaderNoise(cleaned)) {
                return cleaned
            }
        }

        val lowerTitle = title.lowercase(Locale.ROOT)
        if (title.length in 2..45 &&
            !lowerTitle.contains("payment") &&
            !lowerTitle.contains("debited") &&
            !lowerTitle.contains("credited") &&
            !lowerTitle.contains("alert") &&
            !lowerTitle.contains("super.money") &&
            !lowerTitle.contains("google pay") &&
            !lowerTitle.contains("phonepe") &&
            !lowerTitle.contains("paytm") &&
            AMOUNT_REGEX.find(title) == null
        ) {
            val cleaned = cleanPayeeName(title)
            if (!isBankHeaderNoise(cleaned)) return cleaned
        }

        vpaToReadableName(vpa)?.let { return it }

        return "UPI Payment"
    }

    private fun cleanPayeeName(raw: String): String {
        var name = raw
            .split(
                Regex(
                    """\b(?:via|using|from|on|for|upi|ref|utr|txn|a/c|acct|id|avl|bal|neft|imps|rtgs|not|if|call|sms)\b""",
                    RegexOption.IGNORE_CASE
                )
            )
            .firstOrNull()
            .orEmpty()

        name = name.substringBefore("(").substringBefore("@")
        name = name.replace(Regex("""[^a-zA-Z0-9 &._'-]"""), " ")
        name = name.replace(Regex("""\s+"""), " ").trim(' ', '.', '-', '_')

        if (name.length >= 3 && name == name.uppercase(Locale.ROOT)) {
            name = name.lowercase(Locale.ROOT).split(" ")
                .filter { it.isNotBlank() }
                .joinToString(" ") { w -> w.replaceFirstChar { it.titlecase(Locale.ROOT) } }
        }
        return name.take(80)
    }
}
