package com.amiryzat.trekk.domain

import java.time.LocalDate

// Port of NetWorth.swift; change both, words included.

data class AssetValue(val date: LocalDate, val amountSen: Long) : java.io.Serializable

/** Something the user owns or owes that no account holds, such as a car or a home loan. Its value is set by hand. [values]: oldest first, one a day. */
data class Asset(override val id: String, val name: String = "", val isDebt: Boolean = false, val values: List<AssetValue> = emptyList(), val note: String? = null) : Record {
    /** The value set last before [end]. Null when there was none yet. */
    fun valueSen(end: LocalDate): Long? = values.lastOrNull { it.date < end }?.amountSen

    fun set(sen: Long, day: LocalDate) = copy(values = (values.filter { it.date != day } + AssetValue(day, sen)).sortedBy { it.date })
}

/** [payLaterIds]: accounts whose balance is what their plans still owe, as on Home. */
class NetWorth(accounts: List<Account>, transactions: Collection<Transaction>, purchases: List<Purchase>, payments: List<PayLaterPayment>, payLaterIds: Set<String>,
    assets: List<Asset>, debts: List<Debt>, today: LocalDate) {
    /** [sen] is never negative in [own] and [owe]: the list says whether it is owned or owed. */
    data class Line(val id: String, val name: String, val sen: Long, val isAsset: Boolean = false)
    /** [day]: the last day of a month, or today. */
    data class Point(val day: LocalDate, val sen: Long)

    val own: List<Line>
    val owe: List<Line>
    /** Accounts the user doesn't count, with their balance. */
    val leftOut: List<Line>
    val points: List<Point>

    init {
        val (out, counted) = accounts.partition { it.extra.leftOutOfNetWorth == true }
        val debt = PayLaterLedger(purchases, payments)
        fun balance(account: Account) = if (account.id in payLaterIds) (debt.creditSen[account.id] ?: 0) - debt.outstandingSen(account.id) else Ledger.balanceSen(account, transactions)
        val order = compareByDescending<Line> { it.sen }.thenBy { it.name }.thenBy { it.id }
        val groups = transactions.filter { it.extra.groupId != null && it.status == Status.CONFIRMED }.groupBy { it.extra.groupId!! }
        val lines = groups.map { (id, rows) -> Line(id, rows.find { it.extra.personalSen != null }?.title("Bill split") ?: "Bill split", rows.sumOf { it.billPositionSen }) }
            .filter { it.sen != 0L } + counted.map { Line(it.id, it.name, balance(it)) } +
            assets.map { a -> Line(a.id, a.name, (a.valueSen(today.plusDays(1)) ?: 0) * if (a.isDebt) -1 else 1, true) }
        val debtIds = assets.filter { it.isDebt }.map { it.id }.toSet()
        val (minus, plus) = lines.partition { it.sen < 0 || it.id in debtIds }
        // Money between people, from Who Owes Who.
        val people = DebtLedger(debts, transactions.toList())
        val lent = Line(stableId("networth|lent"), "Lent to people", people.lentSen)
        val borrowed = Line(stableId("networth|borrowed"), "Borrowed from people", people.borrowedSen)
        own = (plus + listOf(lent).filter { it.sen > 0 }).sortedWith(order)
        owe = (minus.map { it.copy(sen = -it.sen) } + listOf(borrowed).filter { it.sen > 0 }).sortedWith(order)
        leftOut = out.map { Line(it.id, it.name, balance(it)) }.sortedWith(order)

        // Back from last month for as long as everything counted is known.
        val first = (transactions.filter { it.status == Status.CONFIRMED }.map { Ledger.day(it.occurredAt) } + purchases.map { Ledger.day(it.purchasedAt) } +
            assets.flatMap { a -> a.values.map { it.date } } + debts.map { Ledger.day(it.at) }).minOrNull()
        val past = generateSequence(ReportPeriod.of(ReportPeriod.Kind.MONTH, today).moved(-1)) { it.moved(-1) }.takeWhile { first != null && it.end > first }.take(monthsShown)
            .map { month -> total(month.end, counted, transactions, purchases, payments, payLaterIds, assets, debts)?.let { Point(month.lastDay, it) } }.takeWhile { it != null }.toList()
        points = past.filterNotNull().reversed() + Point(today, totalSen)
    }

    val ownSen get() = own.sumOf { it.sen }
    val oweSen get() = owe.sumOf { it.sen }
    val totalSen get() = ownSen - oweSen

    companion object {
        const val monthsShown = 24

        private fun total(end: LocalDate, accounts: List<Account>, transactions: Collection<Transaction>, purchases: List<Purchase>, payments: List<PayLaterPayment>,
            payLaterIds: Set<String>, assets: List<Asset>, debts: List<Debt>): Long? {
            val debt = PayLaterLedger(purchases.mapNotNull { it.asOf(end) }, payments.filter { it.at < end.startMs })
            val people = people(debts, transactions, end)
            var total = people.lentSen - people.borrowedSen + transactions.filter { it.occurredAt < end.startMs }.sumOf { it.billPositionSen }
            for (account in accounts) total += if (account.id in payLaterIds) (debt.creditSen[account.id] ?: 0) - debt.outstandingSen(account.id)
                else balanceSen(account, end, transactions) ?: return null
            for (asset in assets) if (asset.values.isNotEmpty()) total += (asset.valueSen(end) ?: return null) * if (asset.isDebt) -1 else 1
            return total
        }

        /** Who owed whom just before [end]. A loan starts on the day of its row, when it has one. */
        private fun people(debts: List<Debt>, transactions: Collection<Transaction>, end: LocalDate): DebtLedger {
            val all = DebtLedger(debts, transactions.toList())
            val started = debts.filter { debt -> all.history(listOf(debt)).any { !it.isPayment && it.at < end.startMs } }
                .map { debt -> debt.copy(payments = debt.payments.filter { it.at < end.startMs }) }
            return DebtLedger(started, transactions.filter { it.occurredAt < end.startMs })
        }

        /**
         * The balance just before [end], or null when it can't be known. A balance the user set says nothing about the time
         * before it, and neither does the amount a new account started with.
         */
        fun balanceSen(account: Account, end: LocalDate, transactions: Collection<Transaction>): Long? {
            if (account.baselineAt != null) { if (account.baselineAt >= end.startMs) return null }
            else if (account.startingSen != 0L && account.createdAt >= end.startMs) return null
            return Ledger.balanceSen(account, transactions.filter { it.occurredAt < end.startMs })
        }

        /** The plan as it stood just before [end]. Instalments paid outside Trekk count from their due date. */
        private fun Purchase.asOf(end: LocalDate): Purchase? {
            if (purchasedAt >= end.startMs) return null
            val due = schedule.filter { it.due < end }.map { it.number }.toSet()
            return copy(adjustments = adjustments.filter { it.at < end.startMs }, paidBeforeCount = minOf(paidBeforeCount, due.size), reminderPaidNumbers = reminderPaidNumbers.filter { it in due })
        }
    }
}
