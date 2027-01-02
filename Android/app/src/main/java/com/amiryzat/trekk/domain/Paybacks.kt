package com.amiryzat.trekk.domain

import com.amiryzat.trekk.newId
import kotlin.math.abs

// Port of Paybacks.swift; change both. What every person owes the user, or the user owes them, from loans, shared bills and repayments together.

/** Somebody the user lends to, pays for or shares bills with. Not stored by itself: every record names them. */
data class Payee(val id: String, val name: String)

/** A repayment that moved no account in Trekk, such as cash. Every other one is a transaction with `extra.personId`. [incoming]: they paid the user. */
data class PersonPayment(override val id: String = newId(), val personId: String, val person: String, val incoming: Boolean, val amountSen: Long, val at: Long) : Record

/**
 * Always worked out from the records, so editing or deleting one is enough. What one owes the other is one amount: a lunch
 * they paid for lowers what they owe. It is taken off the oldest first. [bills] come with their payments.
 */
class PaybackLedger(debts: List<Debt>, bills: List<SharedBill>, payments: List<PersonPayment>, transactions: Collection<Transaction>) {
    sealed interface Source {
        data class Loan(val debt: Debt) : Source
        data class Bill(val bill: SharedBill) : Source
        /** A repayment of one loan or one bill, or of the person as a whole: outside Trekk, or a transaction. */
        data class LoanPayment(val debt: Debt) : Source
        data class BillPayment(val payment: BillSettlement) : Source
        data class Payment(val payment: PersonPayment) : Source
        data object Row : Source
    }

    /** [raises]: it makes them owe the user more, such as a loan to them, a bill paid for them or money given back to them. [leftSen]: still open, nothing for repayments. */
    data class Entry(val id: String, val source: Source, val at: Long, val amountSen: Long, val raises: Boolean, val leftSen: Long = 0, val transaction: Transaction? = null, val due: java.time.LocalDate? = null) {
        val isPayment get() = source !is Source.Loan && source !is Source.Bill
    }

    /** [netSen]: above zero they owe the user, below zero the user owes them. [entries]: newest first. */
    data class Person(val id: String, val name: String, val netSen: Long, val entries: List<Entry>) {
        val isSettled get() = netSen == 0L
        val due get() = entries.filter { it.leftSen > 0 }.mapNotNull { it.due }.minOrNull()
        val payee get() = Payee(id, name)
    }

    /** Who was last in something first. */
    val people: List<Person>
    private val left = HashMap<String, Long>()

    val collectSen get() = people.sumOf { maxOf(it.netSen, 0) }
    val oweSen get() = people.sumOf { maxOf(-it.netSen, 0) }
    /** Who isn't settled, the largest amount first. */
    val open get() = people.filter { !it.isSettled }.sortedWith(compareByDescending<Person> { abs(it.netSen) }.thenBy { it.id })

    init {
        val rows = transactions.filter { it.status == Status.CONFIRMED }.associateBy { it.id }
        val entries = LinkedHashMap<String, MutableList<Entry>>()
        val names = HashMap<String, Pair<Long, String>>()
        val net = HashMap<String, Long>()
        fun add(person: String, name: String, entry: Entry) {
            entries.getOrPut(person) { mutableListOf() } += entry
            val old = names[person]
            if (old == null || entry.at > old.first || entry.at == old.first && name > old.second) names[person] = entry.at to name
        }
        fun owes(person: String, sen: Long) { net[person] = (net[person] ?: 0) + sen }

        val loans = DebtLedger(debts, transactions.toList())
        for (debt in debts) {
            val person = debt.personId ?: idOf(debt.person)
            val lent = debt.direction == Direction.LENT
            val open = loans.leftSen(debt)
            owes(person, loans.netSen(debt))
            val history = loans.history(listOf(debt))
            history.lastOrNull { !it.isPayment }?.let { add(person, debt.person, Entry(debt.id, Source.Loan(debt), it.at, loans.totalSen(debt), lent, open, it.transaction, debt.due)) }
            for (one in history) if (one.isPayment) add(person, debt.person, Entry(one.id, Source.LoanPayment(debt), one.at, one.amountSen, !lent, transaction = one.transaction))
        }
        for (bill in bills) {
            val me = bill.me?.id ?: continue
            val now = bill.duesOrNull() ?: continue
            val before = bill.copy(payments = emptyList()).duesOrNull() ?: continue
            for (one in bill.people) if (!one.isMe) {
                val person = one.personId ?: idOf(one.name)
                fun owed(dues: List<BillDue>) = dues.sumOf { if (it.from == one.id && it.to == me) it.amountSen else if (it.from == me && it.to == one.id) -it.amountSen else 0 }
                val was = owed(before)
                val open = owed(now)
                owes(person, open)
                if (was != 0L || open != 0L) add(person, one.name, Entry(bill.id + one.id, Source.Bill(bill), bill.at, abs(if (was == 0L) open else was), (if (open == 0L) was else open) > 0, abs(open), rows[bill.expenseId]))
                for (payment in bill.payments) if (setOf(payment.from, payment.to) == setOf(me, one.id))
                    add(person, one.name, Entry(payment.id, Source.BillPayment(payment), payment.at, payment.amountSen, payment.from == me, transaction = rows[payment.transactionId]))
            }
        }
        for (payment in payments) {
            owes(payment.personId, if (payment.incoming) -payment.amountSen else payment.amountSen)
            add(payment.personId, payment.person, Entry(payment.id, Source.Payment(payment), payment.at, payment.amountSen, !payment.incoming))
        }
        for (row in rows.values) if (row.isPayback) {
            val person = row.extra.personId!!
            owes(person, row.paybackSen)
            add(person, row.extra.person ?: row.merchant ?: "Unknown", Entry(row.id, Source.Row, row.occurredAt, row.amountSen ?: 0, row.type == TransactionType.EXPENSE, transaction = row))
        }

        people = entries.map { (person, all) ->
            val sen = net[person] ?: 0
            val sorted = all.sortedWith(compareBy({ it.at }, { it.id }))
            // Only the side that is still owed has anything open. What was paid, or owed the other way, covers the oldest.
            var covered = sorted.sumOf { if (it.raises == (sen > 0)) it.leftSen else 0 } - abs(sen)
            val worked = sorted.map { entry ->
                if (entry.isPayment) return@map entry
                val open = if (sen != 0L && entry.raises == (sen > 0)) entry.leftSen else 0
                val part = minOf(open, maxOf(covered, 0))
                covered -= part
                left[entry.id] = open - part
                entry.copy(leftSen = open - part)
            }
            Person(person, names[person]?.second.orEmpty(), sen, worked.reversed())
        }.sortedWith(compareByDescending<Person> { it.entries[0].at }.thenBy { it.id })
    }

    fun leftSen(debt: Debt) = left[debt.id] ?: 0

    /** What is still to pay of a bill, less what the user and a friend paid each other without naming it. Null: it doesn't add up. */
    fun dues(bill: SharedBill): List<BillDue>? {
        val me = bill.me?.id ?: return null
        return bill.duesOrNull()?.map { due ->
            if (due.from != me && due.to != me) due else due.copy(amountSen = minOf(due.amountSen, left[bill.id + if (due.from == me) due.to else due.from] ?: due.amountSen))
        }?.filter { it.amountSen != 0L }
    }

    /** Who a typed name is: somebody known, or a new person. A new one never takes the id of somebody who was renamed. */
    fun payee(name: String): Payee {
        val key = NameRules.fold(name)
        people.firstOrNull { NameRules.fold(it.name) == key }?.let { return it.payee }
        val id = idOf(name)
        return Payee(if (people.any { it.id == id }) newId() else id, name.trim())
    }

    companion object {
        /** The same on every phone. Records from before 0.34.0 name a person without an id. */
        fun idOf(name: String) = stableId("person|" + NameRules.fold(name))

        private fun SharedBill.duesOrNull() = try { calculate().dues } catch (_: Problem) { null }

        private val Transaction.isPayback get() = status == Status.CONFIRMED && extra.personId != null && extra.debtId == null && extra.groupId == null &&
            (type == TransactionType.INCOME || type == TransactionType.EXPENSE) && amountSen != null
        private val Transaction.paybackSen get() = (amountSen ?: 0) * if (type == TransactionType.INCOME) -1 else 1

        /** Repayments of the person as a whole that were made before [end], above zero when more went to them than came back. */
        fun paidSen(payments: List<PersonPayment>, transactions: Collection<Transaction>, end: Long) =
            payments.sumOf { if (it.at >= end) 0 else if (it.incoming) -it.amountSen else it.amountSen } + transactions.sumOf { if (it.isPayback && it.occurredAt < end) it.paybackSen else 0 }
    }
}
