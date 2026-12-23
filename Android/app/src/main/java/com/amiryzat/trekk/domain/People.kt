package com.amiryzat.trekk.domain

import java.time.LocalDate

// Port of People.swift: what was lent and borrowed, and shared bills. Change both.

/** Why a change to a debt or a split can't be made, in the app's words. */
object PeopleProblem {
    const val debtRow = "This belongs to Who Owes Who, so its type can't change. Edit the debt there."
    const val refundRow = "This is a friend's share from Bill Split, so its type can't change. Untick them there instead."
    const val paidBack = "Someone has already paid you back for this. Untick them in Bill Split first."
    const val stillPaid = "Someone you removed has already paid you back. Untick them in Bill Split first."
}

// MARK: Who Owes Who

/** [start] is the type of the row that lent or borrowed it, [back] of the rows that pay it back. They also tell the two apart. */
enum class Direction(val label: String, val start: TransactionType, val back: TransactionType) {
    LENT("Lent", TransactionType.EXPENSE, TransactionType.INCOME), BORROWED("Borrowed", TransactionType.INCOME, TransactionType.EXPENSE)
}

/** Paid back without an account in Trekk. */
data class DebtPayment(val id: String, val amountSen: Long, val at: Long)

/** [amountSen] is only used while no transaction says what was lent or borrowed. See [DebtLedger.totalSen]. */
data class Debt(override val id: String, val person: String, val direction: Direction, val amountSen: Long, val at: Long, val due: LocalDate? = null, val note: String? = null,
    val payments: List<DebtPayment> = emptyList()) : Record

/**
 * What is still owed, always worked out from the rows, so editing or deleting one is enough. Rows are told apart by
 * type. A debt whose own row was deleted keeps its amount: the money was still lent.
 */
class DebtLedger(val debts: List<Debt>, transactions: List<Transaction>) {
    /** [transaction] is null when no account was used. */
    data class Entry(val id: String, val debt: Debt, val at: Long, val amountSen: Long, val isPayment: Boolean, val transaction: Transaction? = null)

    /** [lentSen] is still to come from them, [borrowedSen] still to pay them. */
    data class Person(val id: String, val name: String, val debts: List<Debt>, val lentSen: Long, val borrowedSen: Long) {
        val netSen get() = lentSen - borrowedSen
        val isSettled get() = lentSen == 0L && borrowedSen == 0L
    }

    private val rows = transactions.filter { it.status == Status.CONFIRMED && it.extra.debtId != null }.groupBy { it.extra.debtId }
    private fun rows(debt: Debt, type: TransactionType) = rows[debt.id].orEmpty().filter { it.type == type }

    fun totalSen(debt: Debt): Long = rows(debt, debt.direction.start).let { start -> if (start.isEmpty()) debt.amountSen else start.sumOf { it.amountSen ?: 0 } }
    fun paidSen(debt: Debt): Long = rows(debt, debt.direction.back).sumOf { it.amountSen ?: 0 } + debt.payments.sumOf { it.amountSen }
    /** Never negative: too much paid back doesn't turn a loan around. [extraSen] says how much too much. */
    fun leftSen(debt: Debt): Long = maxOf(totalSen(debt) - paidSen(debt), 0)
    fun extraSen(debt: Debt): Long = maxOf(paidSen(debt) - totalSen(debt), 0)

    private fun left(debts: List<Debt>, direction: Direction) = debts.sumOf { if (it.direction == direction) leftSen(it) else 0 }
    val lentSen get() = left(debts, Direction.LENT)
    val borrowedSen get() = left(debts, Direction.BORROWED)

    /** By name. Capitals, accents and spaces around it don't make somebody else. */
    val people: List<Person> by lazy {
        debts.groupBy { NameRules.fold(it.person) }.map { (key, all) ->
            Person(key, all.last().person, all.sortedWith(compareByDescending<Debt> { it.at }.thenByDescending { it.id }), left(all, Direction.LENT), left(all, Direction.BORROWED))
        }.sortedBy { it.id }
    }

    /** Everything that happened, newest first. */
    fun history(debts: List<Debt>): List<Entry> = debts.flatMap { debt ->
        fun entry(t: Transaction, payment: Boolean) = Entry(t.id, debt, t.occurredAt, t.amountSen ?: 0, payment, t)
        rows(debt, debt.direction.start).map { entry(it, false) }.ifEmpty { listOf(Entry(debt.id, debt, debt.at, debt.amountSen, false)) } +
            rows(debt, debt.direction.back).map { entry(it, true) } + debt.payments.map { Entry(it.id, debt, it.at, it.amountSen, true) }
    }.sortedWith(compareByDescending<Entry> { it.at }.thenByDescending { it.id })
}

// MARK: Bill Split

enum class SplitMethod(val label: String) { EQUAL("Equal"), AMOUNTS("Amounts"), SHARES("Shares"), ITEMS("Items") }

/** [isMe]: the user's own share. [paidOutside]: ticked without a refund in Trekk; a refund is found by its id instead, see [BillSplit.refundId]. */
data class SplitPart(val id: String, val name: String, val isMe: Boolean = false, val amountSen: Long = 0, val shares: Int? = null, val paidOutside: Boolean = false)

/** [people] had it. Nobody chosen means everybody. */
data class SplitLine(val name: String, val amountSen: Long, val people: List<String> = emptyList())

/** [expenseId]: the user's own expense for the whole bill. */
data class BillSplit(override val id: String, val title: String?, val at: Long, val expenseId: String?, val totalSen: Long, val method: SplitMethod, val parts: List<SplitPart>,
    val lines: List<SplitLine> = emptyList(), val serviceSen: Long = 0, val taxSen: Long = 0, val discountSen: Long = 0) : Record {
    /** The items with the charges. */
    val linesSen get() = lines.sumOf { it.amountSen } + serviceSen + taxSen - discountSen

    /** The same id on every phone, so two phones that tick the same friend make one refund. */
    fun refundId(part: String) = stableId("split|${id.uppercase()}|${part.uppercase()}")

    /**
     * The split with everybody's amount worked out. With items, whatever the total has on top of them (service charge,
     * tax, less a discount) is shared in proportion to what each person had. A total of 0 is then the items' own.
     */
    fun sharedOut(): BillSplit {
        if (parts.size < 2) throw Problem("Add at least one person.")
        val weights = when (method) {
            SplitMethod.EQUAL -> parts.map { 1L }
            SplitMethod.AMOUNTS -> parts.map { it.amountSen }
            SplitMethod.SHARES -> parts.map { (it.shares ?: 1).coerceIn(0, 1_000_000).toLong() }
            SplitMethod.ITEMS -> {
                val all = LongArray(parts.size)
                for (line in lines) if (line.amountSen > 0) {
                    val sharing = parts.indices.filter { parts[it].id in line.people }.ifEmpty { parts.indices.toList() }
                    allocate(line.amountSen, sharing.map { 1L }).forEachIndexed { i, sen -> all[sharing[i]] += sen }
                }
                all.toList()
            }
        }
        val total = if (method == SplitMethod.ITEMS && totalSen == 0L) maxOf(linesSen, 0) else totalSen
        val sum = weights.sum()
        if (method == SplitMethod.ITEMS && sum == 0L) throw Problem("Add at least one item.")
        if (total <= 0) throw Problem("Enter the total.")
        if (total > Money.maxSen || (method != SplitMethod.SHARES && sum > Money.maxSen)) throw Problem("Amount is too large.")
        if (method == SplitMethod.AMOUNTS && sum != total)
            throw Problem(if (sum < total) "${Money.format(total - sum)} isn't shared out yet." else "That is ${Money.format(sum - total)} more than the total.")
        if (sum <= 0) throw Problem("Give at least one person a share.")
        val amounts = allocate(total, weights)
        return copy(totalSen = total, parts = parts.mapIndexed { i, part -> part.copy(amountSen = amounts[i]) })
    }

    /** For the share sheet: names and amounts, nothing else. */
    val shareText get() = (parts.map { "${if (it.isMe) "Me" else it.name}: ${Money.format(it.amountSen)}" } + "Total: ${Money.format(totalSen)}").joinToString("\n")

    /**
     * Who has paid, worked out from the rows. [expense] is null without one, or when it was deleted or isn't an expense any
     * more. [refunds] are by part. [changedSen]: the expense's amount when the split no longer adds up to it.
     */
    class State(val expense: Transaction?, val refunds: Map<String, Transaction>, val waitingSen: Long, val changedSen: Long?, val expenseIsGone: Boolean)

    fun state(rows: Map<String, Transaction>): State {
        fun row(id: String?, type: TransactionType) = rows[id]?.takeIf { it.status == Status.CONFIRMED && it.type == type }
        val expense = row(expenseId, TransactionType.EXPENSE)
        val refunds = parts.mapNotNull { part -> row(refundId(part.id), TransactionType.REFUND)?.let { part.id to it } }.toMap()
        // A share that grew after it was paid back still waits for the difference.
        return State(expense, refunds, parts.sumOf { if (it.isMe || it.paidOutside) 0 else maxOf(it.amountSen - (refunds[it.id]?.amountSen ?: 0), 0) },
            expense?.amountSen?.takeIf { it != totalSen }, expenseId != null && expense == null)
    }

    companion object {
        /**
         * Shares [total] out by weight in whole sen. The sen left over go to whoever lost most to rounding, then in order, so
         * the parts always add up. Somebody with no weight never gets any.
         */
        fun allocate(total: Long, weights: List<Long>): List<Long> {
            val sum = weights.sum()
            if (sum <= 0) return weights.map { 0 }
            val parts = weights.map { total * it / sum }.toMutableList()
            for (i in weights.indices.sortedByDescending { total * weights[it] % sum }.take((total - parts.sum()).toInt())) parts[i]++
            return parts
        }
    }
}
