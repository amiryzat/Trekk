package com.amiryzat.trekk.domain

import java.util.Locale

/** Port of NotificationFilter.swift. Runs before any parsing or storage. */
object NotificationFilter {
    private val phrases = listOf("verification code", "verify your", "pengesahan", "kata laluan sekali")

    // Not followed by a letter: "TAC123", "mTAC" and "OTPs" match; "TACO BELL" and "contact us" don't.
    private val codeWord = Regex("(?:otp|tac)s?(?![a-z])")

    fun isOtp(text: String): Boolean {
        val lower = text.lowercase(Locale.ROOT)
        return codeWord.containsMatchIn(lower) || phrases.any { it in lower }
    }
}

sealed interface ParseResult {
    data class Parsed(val type: TransactionType, val amountSen: Long, val merchant: String?, val method: PaymentMethod?) : ParseResult
    data object Skip : ParseResult
    data object Unrecognised : ParseResult
}

/**
 * Port of NotificationParsing.swift. The formats come from real iPhone samples; a bank's Android wording may
 * differ, in which case the alert lands in Review with its text. Never add a format without a real sample.
 */
object NotificationParser {
    private const val RM = """RM\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)"""
    private val i = RegexOption.IGNORE_CASE

    private class Format(pattern: String, val type: TransactionType, val method: PaymentMethod?, val merchantFirst: Boolean = false) {
        val regex = Regex(pattern, i)
    }

    private val formats = mapOf(
        Provider.RYT to listOf(
            Format("You've sent $RM to (.+?) on [0-9]", TransactionType.EXPENSE, PaymentMethod.BANK_TRANSFER),
            Format("You've paid $RM to (.+?) on [0-9]", TransactionType.EXPENSE, null),
            Format("$RM paid at (.+?) using", TransactionType.EXPENSE, PaymentMethod.CARD),
            Format("You've received $RM from (.+?) on [0-9]", TransactionType.INCOME, PaymentMethod.BANK_TRANSFER)),
        Provider.GXBANK to listOf(
            Format("""You've received $RM from (.+?)\.""", TransactionType.INCOME, PaymentMethod.BANK_TRANSFER),
            Format("""Your transaction $RM to (.+?) is successful\.?\s*$""", TransactionType.EXPENSE, PaymentMethod.BANK_TRANSFER)),
        Provider.TNG to listOf(
            Format("""(?:you've received money!\s*)?(.+?) has transferred $RM to you\.""", TransactionType.INCOME,
                PaymentMethod.BANK_TRANSFER, merchantFirst = true),
            Format("""You have successfully transferred $RM to (.+?)\.?\s*$""", TransactionType.EXPENSE, PaymentMethod.BANK_TRANSFER),
            // Names the user, not who paid.
            Format("$RM received for ", TransactionType.INCOME, PaymentMethod.QR)),
        Provider.MAYBANK to listOf(
            Format("You've just received $RM in your account", TransactionType.INCOME, PaymentMethod.BANK_TRANSFER),
            // \b, or "Unsuccessful payment of" would match too.
            Format("""\bSuccessful payment of $RM to (.+?)\.?\s*REF:\s*QR""", TransactionType.EXPENSE, PaymentMethod.QR),
            // FPX: an online shop, so never one half of a transfer.
            Format("""\bSuccessful payment of $RM to (.+?) on [0-9]{1,2} [a-z]{3,9} [0-9]{4}\b""", TransactionType.EXPENSE, PaymentMethod.WEB_PAYMENT)),
        Provider.AEON to listOf(
            Format("You have received a DuitNow Transfer of $RM", TransactionType.INCOME, PaymentMethod.BANK_TRANSFER),
            // Says neither how nor to whom. A transfer to another bank reads like this.
            Format("You have performed a transaction amounting to $RM", TransactionType.EXPENSE, null)),
    )

    fun parse(provider: Provider, text: String): ParseResult {
        val clean = text.replace('\u2019', '\'').replace('\u00A0', ' ')
        val lower = clean.lowercase(Locale.ROOT)
        if (provider == Provider.RYT && listOf("daily interest", "new balance", "on hold").any { it in lower }) return ParseResult.Skip
        for (format in formats[provider].orEmpty()) {
            val groups = format.regex.find(clean)?.groupValues ?: continue
            val (merchant, amount) = if (format.merchantFirst) groups[1] to groups[2] else groups.getOrNull(2) to groups[1]
            val sen = Money.parse(amount) ?: continue
            val method = if (provider == Provider.RYT) methodFrom(lower) ?: format.method else format.method
            return ParseResult.Parsed(format.type, sen, merchant?.trim(), method)
        }
        return ParseResult.Unrecognised
    }

    private fun methodFrom(lower: String): PaymentMethod? = when {
        ("paid at" in lower && "using" in lower) || "card payment" in lower -> PaymentMethod.CARD
        "duitnow qr" in lower || "qr payment" in lower -> PaymentMethod.QR
        listOf("duitnow transfer", "instant transfer", "fund transfer").any { it in lower } -> PaymentMethod.BANK_TRANSFER
        else -> null
    }

    private val money = Regex("""(?:RM|MYR)\s*[0-9]|[0-9]\s*MYR""", i)

    /** Bank apps also post news and reminders. Only text with an amount is worth a review item. */
    fun mentionsMoney(text: String) = money.containsMatchIn(text)
}
