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

    /** Who past moves between the user's own accounts were sent to: the user, as each bank spells them. */
    fun ownNames(transactions: Collection<Transaction>): Names {
        val rows = transactions.filter { it.status == Status.CONFIRMED }
        return Names(rows.filter { it.type == TransactionType.TRANSFER && it.source == Source.NOTIFICATION }.mapNotNull { letters(it.detectedName) }.toSet(),
            rows.filter { it.extra.isRepayment }.mapNotNull { letters(it.extra.detected) }.toSet())
    }

    /** [others]: people in Paybacks, as their banks' payments name them. Money to or from them is never a move between the user's accounts. */
    class Names(val own: Set<String>, val others: Set<String>)

    /** Whether a payment can be one half of a move between banks. A QR payment only when it went to the user by name: any other is a shop.
     *  One that says neither how nor to whom (AEON) might be; [fits] then looks at the other half. */
    fun isMove(type: TransactionType?, method: PaymentMethod?, merchant: String?, ownNames: Names): Boolean = !isOther(merchant, ownNames) && when (method) {
        PaymentMethod.BANK_TRANSFER -> true
        PaymentMethod.QR -> type == TransactionType.INCOME || (type == TransactionType.EXPENSE && isOwn(merchant, ownNames))
        null -> type == TransactionType.EXPENSE && merchant == null
        else -> false
    }

    /** Whether two halves belong together. When the outgoing one names nobody, money that came from somebody else isn't its other half. */
    fun fits(outMethod: PaymentMethod?, sender: String?, ownNames: Names) = outMethod != null || sender == null || isOwn(sender, ownNames)

    fun isOwn(name: String?, ownNames: Names) = letters(name)?.let { who -> ownNames.own.any { same(it, who) } } == true
    private fun isOther(name: String?, ownNames: Names) = ownNames.others.isNotEmpty() && !isOwn(name, ownNames) && letters(name)?.let { who -> ownNames.others.any { same(it, who) } } == true

    /** Banks cut a long name off at different lengths, and some leave the spaces out. */
    private fun same(a: String, b: String) = a == b || (minOf(a.length, b.length) >= 12 && (a.startsWith(b) || b.startsWith(a)))
    private fun letters(name: String?) = name?.let { CategoryRules.normalized(it).replace(" ", "") }?.ifEmpty { null }

    fun find(transactions: List<Transaction>): List<Pair> {
        val names = ownNames(transactions)
        val legs = transactions.mapNotNull { leg(it, names) }
        fun others(a: Transaction) = legs.filter {
            val (out, into) = if (a.type == TransactionType.EXPENSE) a to it else it to a
            it.type != a.type && fits(out.method, into.detectedName, names) && it.amountSen == a.amountSen && it.accountId != a.accountId && abs(it.occurredAt - a.occurredAt) <= AlertPipeline.transferWindowMs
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
    private fun leg(t: Transaction, names: Names): Transaction? {
        if (t.source != Source.NOTIFICATION || t.accountId.isEmpty() || t.destinationId != null || t.paysPlan || t.subscription != null) return null
        if (t.status == Status.CONFIRMED) return t.takeIf { !it.extra.isBetweenPeople && isMove(it.type, it.method, it.detectedName, names) && it.amountSen != null && (it.type == TransactionType.EXPENSE || it.type == TransactionType.INCOME) }
        val text = t.rawText ?: return null
        if (t.status != Status.NEEDS_REVIEW || (t.reviewReason?.startsWith("Unrecognised") != true && t.reviewReason != AiReading.reason) || !AiReading.mayHoldPayment(text)) return null
        // It may have been left there before Trekk knew this wording.
        Provider.entries.firstNotNullOfOrNull { NotificationParser.parse(it, text) as? ParseResult.Parsed }?.let { read ->
            return t.copy(type = read.type, amountSen = read.amountSen, method = read.method, merchant = read.merchant, extra = t.extra.copy(detected = read.merchant, renamed = null)).takeIf { isMove(it.type, it.method, it.detectedName, names) }
        }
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
