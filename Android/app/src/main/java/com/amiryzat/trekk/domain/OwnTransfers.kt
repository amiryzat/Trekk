package com.amiryzat.trekk.domain

import kotlin.math.abs

/**
 * Money moved between the user's own banks is a transfer, not spending. [AlertPipeline] and [CrossPhone] pair two alerts
 * they can read. This also pairs an alert in a wording Trekk doesn't know (Maybank, Bank Islam, AEON…) with the other
 * bank's alert: same amount, opposite direction, two of the user's accounts, within 10 minutes, and nothing else it could
 * belong to. The second bank is the proof, so nobody has to confirm it. Port of OwnTransfers.swift; change both.
 */
object OwnTransfers {
    const val halfReason = "Other half of a transfer"

    /** [keep] becomes the transfer. [remove] is always an unread alert, never a payment already recorded. */
    data class Pair(val keep: String, val remove: String, val outgoing: Transaction, val incoming: Transaction)

    fun find(transactions: List<Transaction>): List<Pair> {
        val legs = transactions.mapNotNull(::leg)
        fun others(a: Transaction) = legs.filter {
            it.type != a.type && it.amountSen == a.amountSen && it.accountId != a.accountId && abs(it.occurredAt - a.occurredAt) <= AlertPipeline.transferWindowMs
        }
        return legs.filter { it.type == TransactionType.EXPENSE }.mapNotNull { out ->
            val into = others(out).singleOrNull()?.takeIf { others(it).size == 1 } ?: return@mapNotNull null
            if (out.status != Status.NEEDS_REVIEW && into.status != Status.NEEDS_REVIEW) return@mapNotNull null // read alerts have their own rules
            // Every phone keeps the same one: the recorded payment, else the earlier alert.
            val (keep, remove) = listOf(out, into).sortedWith(compareBy({ it.status == Status.NEEDS_REVIEW }, { it.createdAt }, { it.id }))
            Pair(keep.id, remove.id, out, into)
        }
    }

    /** One side of a bank transfer, or null. For an unread alert, what its text says. */
    private fun leg(t: Transaction): Transaction? {
        if (t.source != Source.NOTIFICATION || t.accountId.isEmpty() || t.destinationId != null || t.payLaterPurchaseId != null || t.subscription != null) return null
        if (t.status == Status.CONFIRMED) return t.takeIf { it.method == PaymentMethod.BANK_TRANSFER && it.amountSen != null && (it.type == TransactionType.EXPENSE || it.type == TransactionType.INCOME) }
        val text = t.rawText ?: return null
        if (t.status != Status.NEEDS_REVIEW || (t.reviewReason?.startsWith("Unrecognised") != true && t.reviewReason != AiReading.reason) || !AiReading.mayHoldPayment(text)) return null
        val sen = money.find(text)?.groupValues?.get(1)?.let(Money::parse) ?: return null
        return direction(text)?.let { t.copy(type = it, amountSen = sen, method = PaymentMethod.BANK_TRANSFER) }
    }

    /** Whether money came in or went out, from everyday English and Malay words. Null for shop payments and when it isn't clear. */
    fun direction(text: String): TransactionType? {
        if (purchase.containsMatchIn(text)) return null
        if (youSent.containsMatchIn(text)) return TransactionType.EXPENSE
        val mine = toMe.containsMatchIn(text) to fromMe.containsMatchIn(text)
        val words = came.containsMatchIn(text) to left.containsMatchIn(text)
        val (inward, outward) = if (mine.first != mine.second) mine else words
        return if (inward == outward) null else if (inward) TransactionType.INCOME else TransactionType.EXPENSE
    }

    private val i = RegexOption.IGNORE_CASE
    private val money = Regex("""(?:RM|MYR)\s*(\d[\d,]*(?:\.\d{1,2})?)""", i)
    private val purchase = Regex("""\b(purchase|purchased|spent|merchant|card|kad|cashback|reward|pembelian)\b|\bpaid at\b""", i)
    private val youSent = Regex("""\b(?:you(?:['’]ve| have)?|anda telah) (?:successfully |berjaya )?(?:sent|transferred|memindahkan|menghantar)\b""", i)
    private val toMe = Regex("""\bto you\b|\bto your (?:\w+ )?(?:account|a/c|wallet|e-?wallet)\b|\b(?:ke|ke dalam) akaun anda\b|\bkepada anda\b""", i)
    private val fromMe = Regex("""\bfrom your (?:\w+ )?(?:account|a/c|wallet|e-?wallet)\b|\bdari(?:pada)? akaun anda\b""", i)
    private val came = Regex("""\b(received|credited|deposited|incoming|menerima|diterima|dikreditkan)\b|\b(?:duit|wang|dana) masuk\b|\bmoney in\b""", i)
    private val left = Regex("""\b(sent|debited|transferred|transfer to|memindahkan|dipindahkan|dihantar|didebitkan|pemindahan|pindahan)\b""", i)
}
