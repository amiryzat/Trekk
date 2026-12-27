package com.amiryzat.trekk.domain

import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.YearMonth
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.temporal.TemporalAdjusters
import java.util.Locale

enum class TrendRange(val label: String) { WEEK("W"), MONTH("M"), YEAR("Y") }

/** One chart point. [day] is the start of the bucket: a day, or a month for [TrendRange.YEAR]. */
data class DailySpend(val day: LocalDate, val amountSen: Long)
/** [categoryIds] are the categories in it: several for "Other". Null is no category. */
data class CategorySpend(val name: String, val amountSen: Long, val categoryIds: Set<String?> = emptySet())
data class MonthTotals(val spendingSen: Long, val incomeSen: Long)

val LocalDate.startMs: Long get() = atStartOfDay(Ledger.zone).toInstant().toEpochMilli()
val LocalDate.epochSecond: Long get() = atStartOfDay(Ledger.zone).toEpochSecond()
private val shortDate = DateTimeFormatter.ofPattern("d MMM yyyy", Locale.ENGLISH)
val LocalDate.short: String get() = format(shortDate)

/** Port of Ledger.swift. Months and days use Kuala Lumpur time, whatever the phone is set to. */
object Ledger {
    val zone: ZoneId = ZoneId.of("Asia/Kuala_Lumpur")
    fun day(ms: Long): LocalDate = Instant.ofEpochMilli(ms).atZone(zone).toLocalDate()
    fun today(now: Long = System.currentTimeMillis()): LocalDate = day(now)

    /** Net effect on spending: expenses add, refunds subtract, nothing else counts. */
    fun spendingSen(t: Transaction): Long = if (!t.counts) 0 else when (t.type) {
        TransactionType.EXPENSE -> t.extra.personalSen?.takeIf { t.extra.groupId != null && it in 0..Money.maxSen } ?: t.amountSen ?: 0
        TransactionType.REFUND -> -(t.amountSen ?: 0)
        else -> 0
    }

    fun totals(transactions: List<Transaction>, month: YearMonth): MonthTotals {
        val from = month.atDay(1).startMs
        val to = month.plusMonths(1).atDay(1).startMs
        var spending = 0L
        var income = 0L
        for (t in transactions) {
            if (!t.counts || t.occurredAt < from || t.occurredAt >= to) continue
            spending += spendingSen(t)
            if (t.type == TransactionType.INCOME) income += t.amountSen ?: 0
        }
        return MonthTotals(spending, income)
    }

    /** First day of the Monday to Sunday week, month or year, and the first day after it. */
    fun period(range: TrendRange, day: LocalDate): Pair<LocalDate, LocalDate> = when (range) {
        TrendRange.WEEK -> day.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY)).let { it to it.plusDays(7) }
        TrendRange.MONTH -> day.withDayOfMonth(1).let { it to it.plusMonths(1) }
        TrendRange.YEAR -> day.withDayOfYear(1).let { it to it.plusYears(1) }
    }

    /** Net spending per bucket up to today, or up to the last bucket with spending if that is later. Empty ones are 0. */
    fun spendingTrend(transactions: List<Transaction>, range: TrendRange, today: LocalDate): List<DailySpend> {
        val (start, end) = period(range, today)
        val bucket = { d: LocalDate -> if (range == TrendRange.YEAR) d.withDayOfMonth(1) else d }
        val net = mutableMapOf<LocalDate, Long>()
        for (t in transactions) {
            if (spendingSen(t) == 0L) continue
            if (t.occurredAt < start.startMs || t.occurredAt >= end.startMs) continue
            net.merge(bucket(day(t.occurredAt)), spendingSen(t), Long::plus)
        }
        val last = maxOf(bucket(today), net.keys.maxOrNull() ?: start)
        return generateSequence(start) { if (range == TrendRange.YEAR) it.plusMonths(1) else it.plusDays(1) }
            .takeWhile { it <= last }.map { DailySpend(it, net[it] ?: 0) }.toList()
    }

    fun balanceSen(account: Account, transactions: Collection<Transaction>): Long = account.startingSen + transactions.sumOf { change(account, it) }

    /** What one transaction does to an account's balance. */
    fun change(account: Account, t: Transaction): Long {
        val sen = t.amountSen
        if (t.status != Status.CONFIRMED || sen == null) return 0
        // Already part of the balance the user entered, as is the record of that change itself.
        if (account.baselineAt != null && (t.createdAt < account.baselineAt || (t.createdAt == account.baselineAt && t.type?.isAdjustment == true))) return 0
        return if (t.accountId == account.id) when (t.type) {
            TransactionType.EXPENSE, TransactionType.TRANSFER, TransactionType.BALANCE_DECREASE -> -sen
            TransactionType.INCOME, TransactionType.REFUND, TransactionType.BALANCE_INCREASE -> sen
            null -> 0
        } else if (t.destinationId == account.id && t.type == TransactionType.TRANSFER) sen else 0
    }

    /** Confirmed transactions inside the dates (both included) that match the search. */
    fun filter(transactions: List<Transaction>, query: String, dates: Pair<LocalDate, LocalDate>?, accounts: List<Account>,
        categories: List<Category>): List<Transaction> {
        val from = dates?.first?.startMs
        val to = dates?.second?.plusDays(1)?.startMs
        val inTime = transactions.filter { it.status == Status.CONFIRMED && (from == null || (it.occurredAt >= from && it.occurredAt < to!!)) }
        val search = SearchText(query)
        if (search.isEmpty) return inTime
        // Everything a row or its form shows about the payment. A subcategory under the name it has now, and the one it was stored with.
        val owners = accounts.associate { it.id to SearchText.fold(if (it.provider == Provider.OTHER) it.name else "${it.name}\n${it.provider.label}") }
        val known = categories.associateBy { it.id }
        val picks = mutableMapOf<CategoryPick, String>()
        fun kind(t: Transaction): String {
            val category = known[t.categoryId] ?: return if (t.type == TransactionType.TRANSFER || t.type?.isAdjustment == true) "" else "uncategorised"
            return picks.getOrPut(t.pick) { SearchText.fold(listOfNotNull(category.name, category.label(t.extra), t.extra.detail).joinToString("\n")) }
        }
        return inTime.filter { t ->
            val typed = listOfNotNull(t.merchant, t.extra.detected, t.note, t.method?.label, t.type?.label) + t.extra.items.orEmpty().map { it.name }
            val amounts = listOfNotNull(t.amountSen, t.extra.personalSen).flatMap { listOf(Money.plain(it), Money.format(it)) }
            search.findsFolded(listOf(SearchText.fold((typed + amounts).joinToString("\n")), kind(t), owners[t.accountId].orEmpty(), owners[t.destinationId].orEmpty()).joinToString("\n")) {
                Instant.ofEpochMilli(t.occurredAt).atZone(zone).toLocalDateTime()
            }
        }
    }

    /** Categories shown on their own in the spending card; the rest fold into "Other". */
    const val visibleCategoryCount = 4

    /** Sorted by amount, whatever the kind of transaction. The newest comes first among equals. */
    fun byAmount(transactions: List<Transaction>, highestFirst: Boolean): List<Transaction> =
        transactions.sortedWith((if (highestFirst) compareByDescending { it.amountSen ?: 0 } else compareBy<Transaction> { it.amountSen ?: 0 }).thenByDescending { it.occurredAt })

    /** Net spending, or income, by category, most first, and the net total. One extra category is never hidden behind "Other". */
    fun categorySpending(transactions: List<Transaction>, categories: List<Category>, of: Breakdown = Breakdown.SPENDING): Pair<List<CategorySpend>, Long> {
        val names = categories.associate { it.id to it.name }
        val totals = mutableMapOf<String, CategorySpend>()
        var net = 0L
        for (t in transactions) {
            val sen = if (of == Breakdown.INCOME) t.incomeSen else spendingSen(t)
            if (sen == 0L) continue
            net += sen
            val known = names[t.categoryId]
            totals.merge(known ?: "Uncategorised", CategorySpend(known ?: "Uncategorised", sen, setOf(if (known == null) null else t.categoryId))) { a, b -> CategorySpend(a.name, a.amountSen + b.amountSen, a.categoryIds + b.categoryIds) }
        }
        val positive = totals.values.filter { it.amountSen > 0 }.sortedWith(compareByDescending<CategorySpend> { it.amountSen }.thenBy { it.name })
        if (positive.size <= visibleCategoryCount + 1) return positive to net
        val top = positive.take(visibleCategoryCount)
        val rest = positive.drop(visibleCategoryCount)
        val other = CategorySpend("Other", rest.sumOf { it.amountSen }, rest.flatMapTo(mutableSetOf()) { it.categoryIds })
        return (if (top.any { it.name == "Other" }) top.map { if (it.name == "Other") it.copy(amountSen = it.amountSen + other.amountSen, categoryIds = it.categoryIds + other.categoryIds) else it }
            else top + other) to net
    }

    /** What stops a transaction from being confirmed, or null. Any date is allowed. */
    fun problem(t: Transaction): String? = when {
        t.type == null -> "Choose a type."
        t.amountSen == null -> "Enter an amount."
        t.amountSen <= 0 -> "Amount must be above RM0.00."
        t.amountSen > Money.maxSen -> "Amount is too large."
        t.accountId.isEmpty() -> "Choose an account."
        t.type == TransactionType.TRANSFER && t.destinationId == null -> "Choose the account the money goes to."
        t.type == TransactionType.TRANSFER && t.destinationId == t.accountId -> "A transfer needs two different accounts."
        t.type == TransactionType.TRANSFER && t.categoryId != null -> "Transfers don't have a category."
        t.type != TransactionType.TRANSFER && t.destinationId != null -> "Only transfers have a second account."
        else -> null
    }
}

/** Cash advanced less my spending, reduced by money received back. Positive is a receivable. */
val Transaction.billPositionSen: Long get() {
    if (status != Status.CONFIRMED || extra.groupId == null) return 0
    val cash = if (accountId.isEmpty()) 0 else amountSen ?: 0
    return (if (type == TransactionType.INCOME) -cash else cash) - (extra.personalSen ?: 0)
}
