package com.amiryzat.trekk.domain

import java.time.LocalDate
import java.time.temporal.ChronoUnit
import kotlin.math.abs

// A lender takes one amount for everything that is due: TikTok never says what each item cost. So the bank's row stays the
// only transaction, and it says itself which instalments it paid. Port of PlanPayments.swift; change both.

/** One instalment that a payment covered, with its share of the amount. */
data class PlanPart(val purchaseId: String, val instalment: Int, val amountSen: Long)

val Transaction.planParts: List<PlanPart> get() = extra.plans.orEmpty()
/** It pays a plan: one by itself, or several instalments at once. */
val Transaction.paysPlan get() = payLaterPurchaseId != null || planParts.isNotEmpty()
fun Transaction.pays(plan: String) = payLaterPurchaseId == plan || planParts.any { it.purchaseId == plan }
/** What a plan's own page shows: only the part of a shared payment that was for it. */
fun Transaction.senFor(plan: String) = if (planParts.isEmpty()) amountSen else planParts.filter { it.purchaseId == plan }.sumOf { it.amountSen }
/** What no instalment has taken yet. */
val Transaction.freeSen get() = (amountSen ?: 0) - planParts.sumOf { it.amountSen }

/** How a bank may write it. Another lender has no name Trekk could know. */
private val PayLaterProvider.names get() = when (this) {
    PayLaterProvider.SPAYLATER -> listOf("shopee", "spaylater")
    PayLaterProvider.TIKTOK -> listOf("tiktok")
    PayLaterProvider.ATOME -> listOf("atome")
    PayLaterProvider.GRAB -> listOf("grab")
    PayLaterProvider.LAZADA -> listOf("lazada")
    PayLaterProvider.BOOST -> listOf("boost")
    PayLaterProvider.CUSTOM -> emptyList()
}

fun PayLaterProvider.isNamed(text: String?): Boolean {
    val words = CategoryRules.normalized(text ?: return false).split(" ")
    val joined = words.joinToString("")
    return names.any { name -> joined.startsWith(name) || words.any { it.startsWith(name) } }
}

object PlanPayments {
    /** [replaced]: expenses that ticking these instalments recorded. The payment takes their place, or the money counts twice. */
    data class Match(val payment: String, val parts: List<PlanPart>, val replaced: List<String>)

    private const val week = 7 * 86_400_000L

    /**
     * Payments a bank reported that are exactly what a lender was owed. The lender's name and the amount to the sen are the
     * proof, so nobody confirms it; anything less is only offered when an instalment is ticked ([offers]). A payment the
     * user took an instalment away from, or said is another one, has a list already and is left alone.
     */
    fun find(transactions: Collection<Transaction>, purchases: List<Purchase>, accounts: List<PayLaterAccount>): List<Match> {
        // Nothing paid before this could be for any plan, and most payments are older.
        val since = (purchases.flatMap { it.schedule }.minOfOrNull { it.due } ?: return emptyList()).minusDays(36).startMs
        val refunded = transactions.mapNotNull { it.linkedId }.toSet()
        val rows = transactions.filter { it.status == Status.CONFIRMED && (it.paysPlan || it.type == TransactionType.TRANSFER) }.toMutableList()
        return transactions.filter {
            isLoose(it) && it.extra.plans == null && it.payLaterPurchaseId == null && it.extra.leftOut != true && it.source != Source.MANUAL && it.source != Source.RECEIPT && it.occurredAt >= since
        }.sortedWith(compareBy({ it.occurredAt }, { it.id })).mapNotNull { payment ->
            val match = accounts.filter { it.provider.isNamed(payment.detectedName) }
                .mapNotNull { account -> match(payment, account.id, purchases.filter { it.accountId == account.id }, rows, refunded) }.singleOrNull() ?: return@mapNotNull null
            rows.removeAll { it.id in match.replaced }
            rows += link(payment, match.parts, purchases)
            match
        }
    }

    private fun match(payment: Transaction, account: String, plans: List<Purchase>, rows: List<Transaction>, refunded: Set<String>): Match? {
        val sen = payment.amountSen ?: return null
        if (plans.isEmpty()) return null
        val day = Ledger.day(payment.occurredAt)
        // Paying next month's bill early is usual, paying the one after it isn't.
        val last = day.plusDays(35)
        fun unpaid(rows: List<Transaction>) = PayLaterLedger(plans, PayLaterLedger.payments(rows, plans, setOf(account))).bills
            .map { bill -> bill.lines.filter { it.remainingSen > 0 } }.filter { it.isNotEmpty() && it[0].due <= last }
        fun fits(lines: List<PayLaterLine>) = lines.sumOf { it.remainingSen } == sen
        fun upTo(bills: List<List<PayLaterLine>>) = bills.indices.map { bills.take(it + 1).flatten() }
        fun parts(lines: List<PayLaterLine>) = lines.map { PlanPart(it.purchaseId, it.number, it.remainingSen) }

        // What is overdue is paid first.
        val open = unpaid(rows)
        if (open.isNotEmpty() && open[0][0].due <= day) upTo(open).find(::fits)?.let { return Match(payment.id, parts(it), emptyList()) }
        // Then the bill closest to the payment, also when it was ticked before the bank's alert came.
        val ids = plans.map { it.id }.toSet()
        val ticked = rows.filter { isTick(it) && it.payLaterPurchaseId in ids && it.accountId == payment.accountId && abs(it.occurredAt - payment.occurredAt) <= week && it.id !in refunded }
        val bills = if (ticked.isEmpty()) open else unpaid(rows - ticked.toSet())
        val near = bills.filter { it[0].due >= day.minusDays(35) }
        // Some lenders take each due date of a month by itself.
        val dates = near.flatten().groupBy { it.due }.values
        fun gap(due: LocalDate) = abs(ChronoUnit.DAYS.between(day, due))
        val closest = (near + dates).sortedWith(compareBy({ gap(it[0].due) }, { it[0].due }, { -it.size }))
        for (lines in closest + upTo(bills)) if (fits(lines)) replaced(lines, ticked)?.let { return Match(payment.id, parts(lines), it) }
        return null
    }

    /** The recorded expenses that these instalments make superfluous. Null when one of them paid something else too. */
    private fun replaced(lines: List<PayLaterLine>, ticked: List<Transaction>): List<String>? = lines.groupBy { it.purchaseId }.flatMap { (plan, mine) ->
        val rows = ticked.filter { it.payLaterPurchaseId == plan }
        val aimed = rows.filter { row -> mine.any { it.number == row.payLaterInstalment } }
        val whole = rows.filter { it.payLaterInstalment == null }
        val paid = (aimed + whole).sumOf { it.amountSen ?: 0 }
        val owed = mine.sumOf { it.remainingSen }
        if (paid > owed || whole.isNotEmpty() && paid != owed) return null
        (aimed + whole).map { it.id }
    }.sorted()

    /** An ordinary expense that isn't tied to anything but, at most, instalments. */
    private fun isLoose(t: Transaction) = t.status == Status.CONFIRMED && t.type == TransactionType.EXPENSE && t.accountId.isNotEmpty() && t.subscription == null &&
        t.extra.debtId == null && t.extra.groupId == null && t.extra.splitId == null

    /** Recorded by Trekk for a tick or a payment in Bills & Debt, with nothing of the user's hanging on it. */
    private fun isTick(t: Transaction) = isLoose(t) && t.payLaterPurchaseId != null && t.source == Source.MANUAL && t.extra.matchedPayment == null &&
        t.extra.detected == null && t.extra.items == null && t.rawText == null

    /** The payment with these instalments added to it. */
    fun link(payment: Transaction, parts: List<PlanPart>, purchases: List<Purchase>): Transaction {
        val alone = parts.singleOrNull()?.takeIf { payment.planParts.isEmpty() && payment.amountSen == it.amountSen }
        val all = if (alone != null) parts else (payment.planParts + parts).groupBy { it.purchaseId to it.instalment }.map { (_, same) -> same[0].copy(amountSen = same.sumOf { it.amountSen }) }
        val t = if (alone != null) payment.copy(payLaterPurchaseId = alone.purchaseId, extra = payment.extra.copy(matchedPayment = alone.instalment, plans = null))
            else payment.copy(extra = payment.extra.copy(plans = all))
        // One row has one category: that of the plan that took the most, unless the user chose one.
        if (t.categoryId != null && t.autoCategory != true) return t
        val shares = all.groupBy { it.purchaseId }.mapValues { (_, mine) -> mine.sumOf { it.amountSen } }
        val largest = purchases.filter { it.id in shares && it.categoryId != null }.minWithOrNull(compareBy({ -shares.getValue(it.id) }, { it.id })) ?: return t
        return t.with(largest.pick).copy(autoCategory = true)
    }

    /** Payments to the lender around that day that may include this one. Closest first. */
    /** What the user is told about instalments Trekk ticked by itself: which payment, and what it covered. */
    fun report(payments: List<Transaction>, purchases: Collection<Purchase>) = payments.joinToString("\n\n") { payment ->
        val parts = payment.planParts.ifEmpty { listOfNotNull(payment.payLaterPurchaseId?.let { PlanPart(it, payment.extra.matchedPayment ?: 1, payment.amountSen ?: 0) }) }
        val lines = parts.take(8).map { part ->
            val plan = purchases.firstOrNull { it.id == part.purchaseId }
            "${plan?.title ?: "Instalment"} (${part.instalment} of ${plan?.schedule?.size ?: part.instalment}): ${Money.format(part.amountSen)}"
        }
        val more = if (parts.size > 8) listOf("and ${parts.size - 8} more") else emptyList()
        (listOf("Your ${Money.format(payment.amountSen ?: 0)} payment${payment.merchant?.let { " to $it" }.orEmpty()} paid:") + lines + more).joinToString("\n")
    }

    /** The offers: payments to the lender around that day that may include this one. */
    fun offers(sen: Long, provider: PayLaterProvider, payer: String, at: Long, transactions: Collection<Transaction>) = transactions.filter {
        isLoose(it) && it.payLaterPurchaseId == null && it.accountId == payer && abs(it.occurredAt - at) <= week && it.freeSen >= sen && provider.isNamed(it.detectedName)
    }.sortedWith(compareBy({ abs(it.occurredAt - at) }, { it.id }))

    /** The instalments an amount covers, oldest first. What is over stays with the last one. [lines] are the lender's, by due date. */
    fun parts(sen: Long, purchaseId: String?, instalment: Int?, lines: List<PayLaterLine>): List<PlanPart> {
        if (purchaseId != null && instalment != null) return listOf(PlanPart(purchaseId, instalment, sen))
        var left = sen
        val parts = mutableListOf<PlanPart>()
        for (line in lines) if (left > 0 && line.remainingSen > 0 && (purchaseId == null || line.purchaseId == purchaseId)) {
            val take = minOf(left, line.remainingSen)
            parts += PlanPart(line.purchaseId, line.number, take)
            left -= take
        }
        if (left > 0 && parts.isNotEmpty()) parts += parts.removeAt(parts.size - 1).let { it.copy(amountSen = it.amountSen + left) }
        return parts
    }
}

// MARK: Identical orders

/** In front, so that a long name that is cut still says it. */
val Purchase.title get() = if (count > 1) "$count× $item" else item
/** How many of the same order this plan stands for. Its amounts are for all of them. */
val Purchase.count get() = maxOf(quantity ?: 1, 1)

/** The lender bills each order by itself, so each instalment is multiplied: sharing out the doubled total would be a sen off. */
fun Purchase.times(n: Int) = mapped { it * n }.copy(quantity = n.takeIf { it > 1 })

/** The plan of one order, as it is typed in. */
val Purchase.single: Purchase get() {
    val even = (listOf(originalPriceSen, discountSen, downPaymentSen, feesSen, taxSen) + schedule.map { it.amountSen }).all { it % count == 0L }
    return (if (count > 1 && even) mapped { it / count } else this).copy(quantity = null)
}

private fun Purchase.mapped(change: (Long) -> Long) = copy(originalPriceSen = change(originalPriceSen), discountSen = change(discountSen), downPaymentSen = change(downPaymentSen),
    feesSen = change(feesSen), taxSen = change(taxSen), schedule = schedule.map { it.copy(amountSen = change(it.amountSen)) })
