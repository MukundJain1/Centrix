package com.example.daily_expense

import java.util.Locale

data class ParsedUpiPayment(
    val amount: Double,
    val merchant: String,
    val payeeVpa: String?,
    val utrRef: String?,
    val txType: String,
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
        "request",
        "requested",
        "collect",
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
        "pre-approved",
        "loan",
        "credit limit",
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

    // Strong transaction verbs that prove money actually moved (not just a balance summary)
    private val ACTIVE_TX_VERB_REGEX = Regex(
        """\b(?:debited|credited|paid|sent|received|withdrawn|spent|refunded|refund|cashback|salary|deposited|purchase|transferred|trf)\b""",
        RegexOption.IGNORE_CASE
    )

    // Balance summary SMS that start with "Available bal..." or "Avl bal..." without an active debit/credit verb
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
        "cashback",
        "salary",
        "reversed",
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
        "@",
    )

    private val BANK_ACCOUNT_NOISE = listOf(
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

    private val EXPLICIT_TO_REGEX = Regex(
        """(?:^|\n|\s)to\s+(?:vpa\s+[a-zA-Z0-9._-]+@[a-zA-Z0-9]+\s*[-–(:]?\s*)?([a-zA-Z0-9 &._'-]{2,60}?)(?=\s*(?:\n|\bon\b|\bvia\b|\busing\b|\bref\b|\butr\b|\bupi\b|\btxn\b|\bfor\b|\bnot\b|\bif\b|\bcall\b|\bsms\b|\bavl\b|\bbal\b|\(|$))""",
        RegexOption.IGNORE_CASE
    )

    private val TRANSFER_TO_REGEX = Regex(
        """(?:paid\s+to|sent\s+to|transferred\s+to|trf\s+to|payment\s+to|debited\s+towards|spent\s+at|purchase\s+at|info[:\s]+upi/[a-z0-9]+/[0-9]+/)\s*([a-zA-Z0-9 &._'-]{2,60}?)(?=\s*(?:\n|\bon\b|\bvia\b|\bfrom\b|\bref\b|\butr\b|\bupi\b|\btxn\b|\bfor\b|\(|$))""",
        RegexOption.IGNORE_CASE
    )

    private val CREDIT_FROM_REGEX = Regex(
        """(?:received\s+from|credited\s+by|credited\s+from|from\s+vpa\s+[a-zA-Z0-9._-]+@[a-zA-Z0-9]+\s*[-–(:]?\s*|by\s+transfer\s*[-–:]?\s*)([a-zA-Z0-9 &._'-]{2,60}?)(?=\s*(?:\n|\bon\b|\bvia\b|\bref\b|\butr\b|\bupi\b|\btxn\b|\binto\b|\bto\b|\(|$))""",
        RegexOption.IGNORE_CASE
    )

    private val TITLE_PAID_TO_REGEX = Regex(
        """^(?:paid|sent)\s+(?:₹|rs\.?|inr)?\s*[0-9,.]+\s+to\s+(.+)$""",
        RegexOption.IGNORE_CASE
    )

    private fun isBalanceOnlyMessage(cleanBody: String, lower: String): Boolean {
        if (BALANCE_ONLY_PREFIX_REGEX.containsMatchIn(cleanBody)) return true
        // Strip trailing "Avl Bal: Rs.XXXXX" clause so balance words in footers never confuse verb matching
        val primaryClause = lower.split(
            Regex("""\b(?:avl\s*bal|available\s*bal|clear\s*bal|ledger\s*bal|closing\s*bal|updated\s*bal)\b""")
        ).firstOrNull().orEmpty()
        if (!ACTIVE_TX_VERB_REGEX.containsMatchIn(primaryClause)) {
            return true
        }
        return false
    }

    private fun resolveTxType(primaryLower: String): String? {
        val isCredit = CREDIT_KEYWORDS.any { primaryLower.contains(it) }
        val isDebit = DEBIT_KEYWORDS.any { primaryLower.contains(it) }
        if (!isCredit && !isDebit) return null
        if (isCredit) return "income"
        return "expense"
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
        if (isBalanceOnlyMessage(combined, lower)) return null

        val primaryLower = lower.split(
            Regex("""\b(?:avl\s*bal|available\s*bal|clear\s*bal|ledger\s*bal|closing\s*bal)\b""")
        ).firstOrNull().orEmpty()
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
        if (FINANCIAL_CONTEXT_KEYWORDS.none { lower.contains(it) }) return null
        if (isBalanceOnlyMessage(cleanBody, lower)) return null

        val primaryLower = lower.split(
            Regex("""\b(?:avl\s*bal|available\s*bal|clear\s*bal|ledger\s*bal|closing\s*bal)\b""")
        ).firstOrNull().orEmpty()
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
        // Match the transaction amount BEFORE any "Avl Bal: Rs.XXXX" suffix
        val primarySegment = combined.split(
            Regex("""\b(?:avl\s*bal|available\s*bal|clear\s*bal|ledger\s*bal|closing\s*bal)\b""", RegexOption.IGNORE_CASE)
        ).firstOrNull().orEmpty()

        val amountMatch = AMOUNT_REGEX.find(primarySegment) ?: return null
        val rawAmount = amountMatch.groupValues[1].replace(",", "")
        val amount = rawAmount.toDoubleOrNull() ?: return null
        if (amount <= 0.0 || amount > 10_000_000.0) return null

        val vpa = VPA_REGEX.find(combined)?.groupValues?.getOrNull(1)?.lowercase(Locale.ROOT)
        val utr = UTR_REGEX.find(combined)?.groupValues?.getOrNull(1)
        val merchant = extractMerchant(title, body, vpa, txType)

        return ParsedUpiPayment(
            amount = amount,
            merchant = merchant,
            payeeVpa = vpa,
            utrRef = utr,
            txType = txType,
            source = source,
            sourceApp = sourceApp,
            rawNote = combined.take(300),
            occurredAtMillis = if (timestampMillis > 0) timestampMillis else System.currentTimeMillis(),
        )
    }

    private fun isBankHeaderNoise(candidate: String): Boolean {
        val lower = candidate.lowercase(Locale.ROOT).trim()
        if (lower.length < 2) return true
        if (lower == "clearing" || lower == "bank" || lower == "upi" || lower == "vpa") return true
        return BANK_ACCOUNT_NOISE.any { lower == it || lower.startsWith(it) || lower.contains("bank a/c") }
    }

    private fun extractMerchant(
        title: String,
        body: String,
        vpa: String?,
        txType: String,
    ): String {
        val lowerAll = "$title $body".lowercase(Locale.ROOT)
        if (txType == "income") {
            if (lowerAll.contains("salary")) return "Salary"
            if (lowerAll.contains("refund")) return "Refund"
            if (lowerAll.contains("cashback")) return "Cashback"

            CREDIT_FROM_REGEX.find("$title\n$body")?.groupValues?.getOrNull(1)?.let { candidate ->
                val cleaned = cleanPayeeName(candidate)
                if (!isBankHeaderNoise(cleaned)) return cleaned
            }
        }

        TITLE_PAID_TO_REGEX.find(title)?.groupValues?.getOrNull(1)?.let { candidate ->
            val cleaned = cleanPayeeName(candidate)
            if (!isBankHeaderNoise(cleaned)) return cleaned
        }

        val multiLineSpace = "$title\n$body".trim()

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

        if (!vpa.isNullOrBlank() && vpa.contains("@")) {
            val handle = vpa.substringBefore("@")
                .replace(Regex("""[._-]+"""), " ")
                .replace(Regex("""\d+$"""), "")
                .trim()
            if (handle.length >= 2 && !isBankHeaderNoise(handle)) {
                return handle.split(" ")
                    .filter { it.isNotBlank() }
                    .joinToString(" ") { word ->
                        word.replaceFirstChar { it.titlecase(Locale.ROOT) }
                    }
            }
        }

        return if (txType == "income") "Bank Credit" else "UPI Payment"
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
