package com.amiryzat.trekk.domain

import java.time.DayOfWeek
import java.time.LocalDate
import java.time.YearMonth
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit
import java.time.temporal.TemporalAdjusters
import java.util.Locale

// Port of Reports.swift; change both, words included. Reports and the Monthly Report.

private fun LocalDate.text(pattern: String) = format(DateTimeFormatter.ofPattern(pattern, Locale.ENGLISH))

/** A week, month, year or chosen days, in Kuala Lumpur time. [end] is the first day after it. */
@ConsistentCopyVisibility
data class ReportPeriod private constructor(val kind: Kind, val start: LocalDate, val end: LocalDate) {
    enum class Kind(val label: String) { WEEK("Week"), MONTH("Month"), YEAR("Year"), DATES("Dates") }

    val days get() = ChronoUnit.DAYS.between(start, end).toInt()
    val lastDay: LocalDate get() = end.minusDays(1)

    operator fun contains(day: LocalDate) = day >= start && day < end
    operator fun contains(ms: Long) = ms >= start.startMs && ms < end.startMs

    /** The period [count] later, or earlier when negative. Chosen days move by their own length. */
    fun moved(count: Int): ReportPeriod = when (kind) {
        Kind.WEEK -> of(kind, start.plusWeeks(count.toLong()))
        Kind.MONTH -> of(kind, start.plusMonths(count.toLong()))
        Kind.YEAR -> of(kind, start.plusYears(count.toLong()))
        Kind.DATES -> ReportPeriod(kind, start.plusDays(count.toLong() * days), end.plusDays(count.toLong() * days))
    }

    /**
     * What to compare: this period with the one before. While it is still running, only the days so far, with the same
     * number of days from the start of the one before.
     */
    fun comparison(today: LocalDate): Pair<ReportPeriod, ReportPeriod> {
        val before = moved(-1)
        val tomorrow = today.plusDays(1)
        if (start >= tomorrow || tomorrow >= end) return this to before
        val now = ReportPeriod(Kind.DATES, start, tomorrow)
        val until = before.start.plusDays(now.days.toLong())
        return now to if (until < before.end) ReportPeriod(Kind.DATES, before.start, until) else before
    }

    val title get() = when {
        kind == Kind.MONTH -> start.text("MMMM yyyy")
        kind == Kind.YEAR -> start.text("yyyy")
        days == 1 -> start.text("d MMM yyyy")
        else -> "${start.text(if (start.year == lastDay.year) "d MMM" else "d MMM yyyy")} – ${lastDay.text("d MMM yyyy")}"
    }

    companion object {
        fun of(kind: Kind, day: LocalDate): ReportPeriod = when (kind) {
            Kind.WEEK -> day.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY)).let { ReportPeriod(kind, it, it.plusWeeks(1)) }
            Kind.MONTH -> day.withDayOfMonth(1).let { ReportPeriod(kind, it, it.plusMonths(1)) }
            Kind.YEAR -> day.withDayOfYear(1).let { ReportPeriod(kind, it, it.plusYears(1)) }
            Kind.DATES -> ReportPeriod(kind, day, day.plusDays(1))
        }
        /** Both days are included, in either order. */
        fun of(from: LocalDate, to: LocalDate) = ReportPeriod(Kind.DATES, minOf(from, to), maxOf(from, to).plusDays(1))
    }
}

/** What a line of a report stands for. The rows behind it are looked up again, so an edit shows at once. */
sealed interface ReportKey {
    data class OfCategory(val id: String?) : ReportKey
    data class OfAccount(val id: String?) : ReportKey
    data class OfShop(val key: String) : ReportKey
}

/** [spendingSen]: net spending, refunds taken off. */
data class ReportLine(val key: ReportKey, val name: String, val spendingSen: Long, val incomeSen: Long, val count: Int)

data class ReportSection(val title: String, val lines: List<Pair<String, String>>)

val Transaction.incomeSen: Long get() = if (counts && type == TransactionType.INCOME) amountSen ?: 0 else 0

class Report(val period: ReportPeriod, transactions: Collection<Transaction>, accounts: List<Account>, categories: List<Category>, today: LocalDate) {
    /** Every confirmed row in the period, newest first, also transfers and rows left out of the totals. */
    val rows: List<Transaction>
    val totals: MonthTotals
    val compared: Pair<ReportPeriod, ReportPeriod> = period.comparison(today)
    val soFar: MonthTotals
    /** Null when nothing was recorded then. */
    val before: MonthTotals?
    /** Together they are exactly the spending total. */
    val categories: List<ReportLine>
    /** The same for what came in. */
    val incomeCategories: List<ReportLine>
    val accounts: List<ReportLine>
    val shops: List<ReportLine>
    val biggest: List<Transaction>
    /** Net spending per day, or per month for a long period. Every day is there, also the empty ones. */
    val bars: List<DailySpend>
    /** Income for the same days or months. */
    val incomeBars: List<DailySpend>
    /** The categories in each bar, by name. */
    val barParts: List<Map<String, Long>>
    val incomeBarParts: List<Map<String, Long>>
    val cashInBars: List<DailySpend>
    val cashOutBars: List<DailySpend>
    val cashInSen get() = cashInBars.sumOf { it.amountSen }
    val cashOutSen get() = cashOutBars.sumOf { it.amountSen }
    val barsAreMonths = period.days > 62

    init {
        val confirmed = transactions.filter { it.status == Status.CONFIRMED }
        rows = confirmed.filter { it.occurredAt in period }.sortedWith(compareByDescending<Transaction> { it.occurredAt }.thenByDescending { it.id })
        totals = totals(rows)
        soFar = totals(confirmed.filter { it.occurredAt in compared.first })
        before = confirmed.filter { it.occurredAt in compared.second }.takeIf { it.isNotEmpty() }?.let(::totals)

        val categoryNames = categories.associate { it.id to it.name }
        val accountNames = accounts.associate { it.id to it.name }
        val spending = rows.filter { Ledger.spendingSen(it) != 0L }
        val income = rows.filter { it.incomeSen != 0L }
        val category = { t: Transaction -> t.categoryId.takeIf { it in categoryNames }.let { ReportKey.OfCategory(it) to (categoryNames[it] ?: uncategorised) } }
        this.categories = lines(spending, category)
        incomeCategories = lines(income, category)
        this.accounts = lines(rows.filter { Ledger.spendingSen(it) != 0L || it.incomeSen != 0L }) { t ->
            t.accountId.takeIf { it in accountNames }.let { ReportKey.OfAccount(it) to (accountNames[it] ?: if (t.extra.groupId != null) "Paid by others" else "Unknown account") }
        }
        shops = lines(spending) { t -> t.shop?.let { (key, name) -> ReportKey.OfShop(key) to name } }.filter { it.spendingSen > 0 }
        biggest = rows.filter { Ledger.spendingSen(it) > 0 }.sortedWith(compareByDescending<Transaction> { Ledger.spendingSen(it) }.thenByDescending { it.occurredAt }).take(biggestCount)

        val bucket = { day: LocalDate -> if (barsAreMonths) day.withDayOfMonth(1) else day }
        val steps = generateSequence(bucket(period.start)) { if (barsAreMonths) it.plusMonths(1) else it.plusDays(1) }.takeWhile { it < period.end }.toList()
        fun bars(of: List<Transaction>, sen: (Transaction) -> Long) = of.groupBy { bucket(Ledger.day(it.occurredAt)) }.let { days -> steps.map { DailySpend(it, days[it]?.sumOf(sen) ?: 0) } }
        bars = bars(spending, Ledger::spendingSen)
        incomeBars = bars(income) { it.incomeSen }
        fun parts(of: List<Transaction>, sen: (Transaction) -> Long) = of.groupBy { bucket(Ledger.day(it.occurredAt)) }.let { days ->
            steps.map { day -> days[day].orEmpty().groupBy { category(it).second }.mapValues { (_, rows) -> rows.sumOf(sen) } }
        }
        barParts = parts(spending, Ledger::spendingSen)
        incomeBarParts = parts(income) { it.incomeSen }
        val groups = rows.filter { it.extra.groupId != null || it.extra.personId != null }
        cashInBars = if (groups.isEmpty()) incomeBars else bars(rows) {
            if ((it.extra.groupId != null || it.extra.personId != null) && it.type == TransactionType.INCOME) it.amountSen ?: 0 else it.incomeSen
        }
        cashOutBars = if (groups.isEmpty()) this.bars else bars(rows) {
            if (it.extra.groupId != null || it.extra.personId != null) it.amountSen?.takeIf { _ -> it.type == TransactionType.EXPENSE && it.accountId.isNotEmpty() } ?: 0 else Ledger.spendingSen(it)
        }
    }

    val leftSen get() = totals.incomeSen - totals.spendingSen

    /** The rows a line adds up. */
    fun rows(key: ReportKey, accounts: List<Account>, categories: List<Category>): List<Transaction> = rows.filter { t ->
        val spends = Ledger.spendingSen(t) != 0L
        when (key) {
            is ReportKey.OfCategory -> spends && if (key.id != null) t.categoryId == key.id else categories.none { it.id == t.categoryId }
            is ReportKey.OfAccount -> (spends || t.incomeSen != 0L) && if (key.id != null) t.accountId == key.id else accounts.none { it.id == t.accountId }
            is ReportKey.OfShop -> spends && t.shop?.first == key.key
        }
    }

    /** "RM20.00 more than 1 Nov – 23 Nov 2026". */
    fun change(now: Long, earlier: Long): String = if (now == earlier) "The same as ${compared.second.title}"
        else "${Money.format(Math.abs(now - earlier))} ${if (now > earlier) "more" else "less"} than ${compared.second.title}"

    /** The summary as plain lines, for the PDF. Long lists end in one line for the rest, so it fits on two pages. */
    val summary: List<ReportSection> get() {
        fun section(title: String, lines: List<ReportLine>, limit: Int): ReportSection {
            val rest = lines.drop(limit)
            return ReportSection(title, lines.take(limit).map { it.name to Money.format(it.spendingSen) } +
                if (rest.isEmpty()) emptyList() else listOf("${rest.size} more" to Money.format(rest.sumOf { it.spendingSen })))
        }
        val changes = before?.let { listOf("Spending" to change(soFar.spendingSen, it.spendingSen), "Income" to change(soFar.incomeSen, it.incomeSen)) }.orEmpty()
        return listOf(ReportSection("Overview", listOf("Spent" to Money.format(totals.spendingSen), "Earned" to Money.format(totals.incomeSen), "Left" to Money.format(leftSen)) + changes),
            section("Spending by category", categories, 12), section("Spending by account", accounts, 8), section("Top shops", shops, shopCount),
            ReportSection("Biggest payments", biggest.map { "${Ledger.day(it.occurredAt).text("d MMM")}  ${it.merchant ?: it.note ?: "Expense"}" to Money.format(Ledger.spendingSen(it)) })
        ).filter { it.lines.isNotEmpty() }
    }

    /** "Trekk 2026-12-01 to 2026-12-31". */
    val fileName get() = "Trekk ${period.start} to ${period.lastDay}"

    companion object {
        const val shopCount = 10
        const val biggestCount = 5
        const val uncategorised = "Uncategorised"

        /** "+12%", or null when there is nothing to compare with. */
        fun percent(now: Long, earlier: Long?): String? {
            if (earlier == null || earlier <= 0) return null
            val change = Math.round(Math.abs(now - earlier) * 100.0 / earlier).coerceAtMost(999)
            return if (change == 0L) "0%" else "${if (now > earlier) "+" else "-"}$change%"
        }

        fun totals(rows: List<Transaction>) = MonthTotals(rows.sumOf(Ledger::spendingSen), rows.sumOf { it.incomeSen })

        /** Most spent first. The name is the newest row's, because rows start with the newest. */
        private fun lines(rows: List<Transaction>, by: (Transaction) -> Pair<ReportKey, String>?): List<ReportLine> =
            rows.mapNotNull { t -> by(t)?.let { it to t } }.groupBy { it.first.first }.map { (key, all) ->
                val sum = totals(all.map { it.second })
                ReportLine(key, all[0].first.second, sum.spendingSen, sum.incomeSen, all.size)
            }.sortedWith(compareByDescending<ReportLine> { it.spendingSen }.thenByDescending { it.incomeSen }.thenBy { it.name })

        /** Spending under a category by its subcategories. Empty when no row has one. */
        fun details(rows: List<Transaction>, category: Category): List<CategorySpend> {
            val names = mutableMapOf<CategoryPick, String>()
            val totals = rows.groupBy { t -> names.getOrPut(CategoryPick.of(category.id, t.extra)) { category.subcategory(t.extra)?.name.orEmpty() } }.mapValues { (_, all) -> all.sumOf(Ledger::spendingSen) }
            if (totals.keys.all { it.isEmpty() }) return emptyList()
            return totals.filter { it.value != 0L }.map { CategorySpend(it.key.ifEmpty { "No subcategory" }, it.value) }
                .sortedWith(compareByDescending<CategorySpend> { it.amountSen }.thenBy { it.name })
        }
    }
}

// MARK: Monthly Report

/** One part of the health score. No [points]: there is nothing to measure it with, so it doesn't count. [figures]: what is behind it, or missing. */
data class HealthPart(val title: String, val weight: Int, val points: Int?, val figures: String, val rule: String)

data class CategoryChange(val id: String?, val name: String, val nowSen: Long, val beforeSen: Long) { val changeSen get() = nowSen - beforeSen }

data class BudgetOutcome(val id: String, val name: String, val limitSen: Long, val spentSen: Long) { val kept get() = spentSen <= limitSen }

/** How one finished month went. Everything comes from the records, so the same records always give the same report. */
class MonthlyReport(month: ReportPeriod, transactions: Collection<Transaction>, accounts: List<Account>, categories: List<Category>, budgets: Collection<Budget>,
    subscriptions: List<Subscription>, ledger: PayLaterLedger, plansInBills: Set<String>, today: LocalDate) {
    val report = Report(month, transactions, accounts, categories, today)
    /** Biggest change first. */
    val changes: List<CategoryChange>
    val budgets: List<BudgetOutcome>
    /** Weekly, daily and other budgets aren't checked here. */
    val otherBudgets: Int
    val billCount: Int
    val billsPaid: Int
    val billsSen: Long
    val billsPaidSen: Long
    val parts: List<HealthPart>
    /** 0 to 100. Null with fewer than [partsNeeded] parts to go by. */
    val score: Int?

    init {
        val now = report.categories.associateBy { it.key }
        val old = Report(month.moved(-1), transactions, accounts, categories, today).categories.associateBy { it.key }
        changes = if (report.before == null) emptyList() else (now.keys + old.keys).map { key ->
            CategoryChange((key as ReportKey.OfCategory).id, (now[key] ?: old.getValue(key)).name, now[key]?.spendingSen ?: 0, old[key]?.spendingSen ?: 0)
        }.filter { it.changeSen != 0L }.sortedWith(compareByDescending<CategoryChange> { Math.abs(it.changeSen) }.thenBy { it.name })

        // Only budgets that existed then. Their limits are the ones set now: older ones aren't kept.
        val existing = budgets.filter { it.createdAt < month.end.startMs }
        val monthly = existing.filter { it.extra.period == RepeatCycle.MONTHLY }
        otherBudgets = existing.size - monthly.size
        this.budgets = monthly.map { budget ->
            val name = budget.categoryId?.let { id -> categories.find { it.id == id }?.name ?: "Deleted category" } ?: "Overall budget"
            BudgetOutcome(budget.id, name, budget.limitSen, BudgetPlan.status(budget, month.start, report.rows).spentSen)
        }.sortedWith(compareBy({ it.name }, { it.id }))

        val bills = BillsMonth(YearMonth.from(month.start), subscriptions, transactions.toList())
        val due = ledger.lines.filter { it.due in month }
        val plans = due.filter { it.purchaseId in plansInBills }
        billCount = bills.bills.size + plans.size
        billsPaid = bills.bills.count { it.isPaid } + plans.count { it.remainingSen == 0L }
        billsSen = bills.totalSen + plans.sumOf { it.amountSen }
        billsPaidSen = bills.paidSen + plans.sumOf { it.paidSen }

        parts = parts(month, report.totals, this.budgets, due.sumOf { it.amountSen }, transactions, accounts)
        score = score(parts)
    }

    /** Plain sentences, for the optional on-device wording. */
    val facts: List<String> get() = listOf("Month: ${report.period.title}", "Spent: ${Money.format(report.totals.spendingSen)}", "Earned: ${Money.format(report.totals.incomeSen)}",
        "Left: ${Money.format(report.leftSen)}") +
        listOfNotNull(report.before?.let { "Spending: " + report.change(report.totals.spendingSen, it.spendingSen) }) +
        changes.take(3).map { "${it.name}: ${Money.format(it.nowSen)}, ${Money.format(it.beforeSen)} the month before" } +
        parts.map { "${it.title}: ${it.figures}" } + (score?.let { "Health score: $it of 100" } ?: "Not enough data for a health score")

    companion object {
        const val partsNeeded = 2

        /** The months that can be reported on: from the first record's to the last finished one. Oldest first. */
        fun months(transactions: Collection<Transaction>, today: LocalDate): List<ReportPeriod> {
            val first = transactions.filter { it.status == Status.CONFIRMED }.minOfOrNull { it.occurredAt } ?: return emptyList()
            return generateSequence(ReportPeriod.of(ReportPeriod.Kind.MONTH, Ledger.day(first))) { it.moved(1) }.takeWhile { it.end <= today }.toList()
        }

        fun score(parts: List<HealthPart>): Int? {
            val counted = parts.filter { it.points != null }
            if (counted.size < partsNeeded) return null
            val weight = counted.sumOf { it.weight }
            return (counted.sumOf { it.weight * it.points!! } * 2 + weight) / (weight * 2)
        }

        private fun parts(month: ReportPeriod, totals: MonthTotals, budgets: List<BudgetOutcome>, dueSen: Long, transactions: Collection<Transaction>, accounts: List<Account>): List<HealthPart> {
            fun points(value: Long) = value.coerceIn(0, 100).toInt()
            val income = totals.incomeSen
            val kept = income - totals.spendingSen
            val noIncome = "No income was recorded."

            // Money at the end of the month against the daily spending of up to three months.
            var cover: Pair<Int?, String> = null to "Not enough days of spending yet: it needs four weeks."
            val from = month.moved(-2).start
            val first = transactions.filter { it.status == Status.CONFIRMED }.minOfOrNull { it.occurredAt }
            if (first != null) {
                val days = ReportPeriod.of(maxOf(Ledger.day(first), from), month.lastDay).days
                val spent = transactions.filter { it.occurredAt >= from.startMs && it.occurredAt < month.end.startMs }.sumOf(Ledger::spendingSen)
                val holding = accounts.filter { it.provider != Provider.PAYLATER && it.provider != Provider.CREDIT_CARD && it.extra.leftOutOfNetWorth != true }
                val balances = holding.map { NetWorth.balanceSen(it, month.end, transactions) }
                if (days >= 28 && spent > 0) cover = when {
                    holding.isEmpty() -> null to "There is no bank, cash or e-wallet account."
                    balances.any { it == null } -> null to "Your balance at the end of the month isn't known, because a balance was set after it."
                    else -> {
                        val cash = balances.sumOf { it!! }
                        val covered = maxOf(cash, 0) * days / spent
                        points(covered * 100 / 90) to "${Money.format(cash)} at the end of the month covered $covered day${if (covered == 1L) "" else "s"} at ${Money.format(spent / days)} a day."
                    }
                }
            }

            val won = budgets.count { it.kept }
            return listOf(
                HealthPart("Spent less than earned", 30, if (income > 0) points(kept * 500 / income) else null,
                    if (income <= 0) noIncome else if (kept < 0) "Spending was ${Money.format(-kept)} more than the ${Money.format(income)} earned."
                    else "${Money.format(kept)} of ${Money.format(income)} was left (${kept * 100 / income}%).",
                    "Full points when 20% of income or more is left, none when nothing is."),
                HealthPart("Days covered", 25, cover.first, cover.second,
                    "Money in bank, cash and e-wallet accounts divided by average daily spending over up to three months. Full points at 90 days."),
                HealthPart("Budgets kept", 25, if (budgets.isEmpty()) null else won * 100 / budgets.size,
                    if (budgets.isEmpty()) "There was no monthly budget." else "$won of ${budgets.size} kept.",
                    "The share of monthly budgets that weren't passed."),
                HealthPart("Loan repayments", 20, if (dueSen > 0 && income > 0) points(100 - dueSen * 250 / income) else null,
                    if (dueSen == 0L) "No instalments were due." else if (income > 0) "${Money.format(dueSen)} of instalments was ${dueSen * 100 / income}% of income." else noIncome,
                    "Full points with nothing due, none when instalments take 40% of income or more."))
        }
    }
}
