package com.amiryzat.trekk.domain

import com.amiryzat.trekk.*
import org.json.JSONArray
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.temporal.TemporalAdjusters

/** Port of TransactionFilter.swift. A stretch of days that moves along with today. The wire names are stored. */
enum class DatePeriod(val wire: String, val title: String) {
    THIS_WEEK("thisWeek", "This week"), THIS_MONTH("thisMonth", "This month"), LAST_MONTH("lastMonth", "Last month"), LAST_90_DAYS("last90Days", "Last 90 days"), THIS_YEAR("thisYear", "This year"),
    /** Since Android 0.11. Older versions skip them. */
    TODAY("today", "Today"), LAST_7_DAYS("last7Days", "Last 7 days"), LAST_30_DAYS("last30Days", "Last 30 days"), LAST_12_WEEKS("last12Weeks", "Last 12 weeks"),
    LAST_6_MONTHS("last6Months", "Last 6 months"), LAST_12_MONTHS("last12Months", "Last 12 months");

    /** The first and the last day. */
    fun days(today: LocalDate): Pair<LocalDate, LocalDate> = when (this) {
        THIS_WEEK -> today.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY)).let { it to it.plusDays(6) }
        THIS_MONTH -> today.withDayOfMonth(1) to today.with(TemporalAdjusters.lastDayOfMonth())
        LAST_MONTH -> today.minusMonths(1).let { it.withDayOfMonth(1) to it.with(TemporalAdjusters.lastDayOfMonth()) }
        LAST_90_DAYS -> today.minusDays(89) to today
        THIS_YEAR -> today.withDayOfYear(1) to today.with(TemporalAdjusters.lastDayOfYear())
        TODAY -> today to today
        LAST_7_DAYS -> today.minusDays(6) to today
        LAST_30_DAYS -> today.minusDays(29) to today
        LAST_12_WEEKS -> today.minusDays(83) to today
        LAST_6_MONTHS -> today.minusMonths(6).plusDays(1) to today
        LAST_12_MONTHS -> today.minusYears(1).plusDays(1) to today
    }

    companion object {
        /** The first page of the period bar. They end today. */
        val rolling = listOf(LAST_7_DAYS, LAST_30_DAYS, LAST_12_WEEKS, LAST_6_MONTHS, LAST_12_MONTHS)
    }
}

/** The wire names are stored. By amount, days no longer keep rows together. */
enum class TransactionSort(val wire: String, val title: String) {
    NEWEST("newest", "Newest first"), OLDEST("oldest", "Oldest first"), HIGHEST("highest", "Highest amount"), LOWEST("lowest", "Lowest amount");
    val isByAmount get() = this == HIGHEST || this == LOWEST
}

/** What the card above the list breaks down by category. */
enum class Breakdown { SPENDING, INCOME }

/** One thing that is on, and can be switched off by itself. */
sealed interface FilterPart {
    data class Type(val type: TransactionType) : FilterPart
    data class InCategory(val id: String) : FilterPart
    data class InSubcategory(val id: String) : FilterPart
    data class InAccount(val id: String) : FilterPart
    data object NoCategory : FilterPart
    data object Amount : FilterPart
    data object Query : FilterPart
    data object Dates : FilterPart
    data object Sort : FilterPart
}

/**
 * What Transactions and Statistics show. Several choices of one kind add up ("Food or Transport"); different kinds narrow it down
 * ("and paid with this account"). Saved ones have a name. [period] wins over [from] and [to]. Dates and amounts are both included.
 */
data class TransactionFilter(override val id: String = newId(), val name: String = "", val query: String? = null, val types: Set<TransactionType> = emptySet(),
    val categoryIds: Set<String> = emptySet(), /** Payments without a category, together with [categoryIds]. */ val noCategory: Boolean = false, val accountIds: Set<String> = emptySet(),
    val minSen: Long? = null, val maxSen: Long? = null, val period: DatePeriod? = null, val from: LocalDate? = null, val to: LocalDate? = null,
    val sort: TransactionSort = TransactionSort.NEWEST,
    /** Subcategories, together with [categoryIds]. Not needed for one whose category is chosen. */ val subcategoryIds: Set<String> = emptySet()) : Record {
    val search get() = query.orEmpty().trim()

    /** Whether anything is left out. Sorting leaves nothing out. */
    val isOn get() = types.isNotEmpty() || categoryIds.isNotEmpty() || subcategoryIds.isNotEmpty() || noCategory || accountIds.isNotEmpty() || minSen != null || maxSen != null || search.isNotEmpty() || period != null || from != null

    fun days(today: LocalDate): Pair<LocalDate, LocalDate>? = period?.days(today) ?: from?.let { minOf(it, to ?: it) to maxOf(it, to ?: it) }

    /** Nothing to break down when only transfers are shown: they are neither spending nor income. */
    val breakdown get() = when {
        types.isEmpty() || TransactionType.EXPENSE in types || TransactionType.REFUND in types -> Breakdown.SPENDING
        TransactionType.INCOME in types -> Breakdown.INCOME
        else -> null
    }

    /**
     * Every list and total of Transactions, its calendar and Statistics comes from here, so they always agree.
     * A transfer is one row, also when both of its accounts are chosen.
     */
    fun apply(book: Book, today: LocalDate, transactions: List<Transaction> = book.transactions): List<Transaction> {
        val on = known(book)
        val limits = listOfNotNull(on.minSen, on.maxSen)
        val least = if (on.minSen == null) 0 else limits.min()
        val most = if (on.maxSen == null) Long.MAX_VALUE else limits.max()
        val found = mutableMapOf<CategoryPick, Boolean>()
        fun isChosen(t: Transaction) = on.subcategoryIds.isNotEmpty() && found.getOrPut(t.pick) { book.category(t.categoryId)?.subcategory(t.extra)?.id in on.subcategoryIds }
        return Ledger.filter(transactions, on.search, on.days(today), book.accounts, book.categories).filter { t ->
            (on.types.isEmpty() || t.type in on.types) && (on.accountIds.isEmpty() || t.accountId in on.accountIds || t.destinationId in on.accountIds) &&
                (limits.isEmpty() || (t.amountSen ?: -1) in least..most) && when {
                    !on.noCategory && on.categoryIds.isEmpty() && on.subcategoryIds.isEmpty() -> true
                    book.category(t.categoryId) != null -> t.categoryId in on.categoryIds || isChosen(t)
                    else -> on.noCategory && t.type != TransactionType.TRANSFER && t.type?.isAdjustment != true // those never have one
                }
        }
    }

    /** Everything that is on, in words. */
    fun parts(book: Book): List<Pair<FilterPart, String>> = buildList {
        Companion.types.filter { it in types }.forEach { add(FilterPart.Type(it) to it.label) }
        book.categories.filter { it.id in categoryIds }.forEach { add(FilterPart.InCategory(it.id) to it.name) }
        if (subcategoryIds.isNotEmpty()) for (category in book.categories) category.subcategories.filter { it.id in subcategoryIds }
            .forEach { add(FilterPart.InSubcategory(it.id) to "${category.name}: ${it.name}") }
        if (noCategory) add(FilterPart.NoCategory to "No category")
        book.accounts.filter { it.id in accountIds }.forEach { add(FilterPart.InAccount(it.id) to it.name) }
        if (minSen != null && maxSen != null) add(FilterPart.Amount to "${Money.format(minOf(minSen, maxSen))} – ${Money.format(maxOf(minSen, maxSen))}")
        else if (minSen != null) add(FilterPart.Amount to "${Money.format(minSen)} or more")
        else if (maxSen != null) add(FilterPart.Amount to "${Money.format(maxSen)} or less")
        if (search.isNotEmpty()) add(FilterPart.Query to "“$search”")
        if (period != null) add(FilterPart.Dates to period.title) else from?.let { add(FilterPart.Dates to words(minOf(it, to ?: it) to maxOf(it, to ?: it))) }
        if (sort != TransactionSort.NEWEST) add(FilterPart.Sort to sort.title)
    }

    fun removing(part: FilterPart) = when (part) {
        is FilterPart.Type -> copy(types = types - part.type)
        is FilterPart.InCategory -> copy(categoryIds = categoryIds - part.id)
        is FilterPart.InSubcategory -> copy(subcategoryIds = subcategoryIds - part.id)
        is FilterPart.InAccount -> copy(accountIds = accountIds - part.id)
        FilterPart.NoCategory -> copy(noCategory = false)
        FilterPart.Amount -> copy(minSen = null, maxSen = null)
        FilterPart.Query -> copy(query = null)
        FilterPart.Dates -> copy(period = null, from = null, to = null)
        FilterPart.Sort -> copy(sort = TransactionSort.NEWEST)
    }

    /** "Expense · Food · Synthetic Bank · This month". */
    fun summary(book: Book) = parts(book).joinToString(" · ") { it.second }

    /** "24 transactions · Income RM2,000.00 · Transfers RM300.00": how much was found, and the money the card doesn't show. */
    fun result(rows: List<Transaction>): String {
        val income = if (breakdown == Breakdown.INCOME) 0L else rows.sumOf { it.incomeSen }
        val moved = rows.sumOf { if (it.type == TransactionType.TRANSFER) it.amountSen ?: 0L else 0L }
        return listOfNotNull(count(rows.size), if (income == 0L) null else "Income ${Money.format(income)}", if (moved == 0L) null else "Transfers ${Money.format(moved)}").joinToString(" · ")
    }

    /** A deleted account or category leaves nothing to filter by. */
    fun known(book: Book) = copy(categoryIds = categoryIds.filterTo(mutableSetOf()) { book.category(it) != null }, accountIds = accountIds.filterTo(mutableSetOf()) { book.account(it) != null },
        subcategoryIds = if (subcategoryIds.isEmpty()) subcategoryIds else subcategoryIds intersect book.categories.flatMap { it.subcategories }.mapTo(mutableSetOf()) { it.id })

    companion object {
        /** The types to choose from. Balance adjustments aren't payments. */
        val types = listOf(TransactionType.EXPENSE, TransactionType.INCOME, TransactionType.TRANSFER, TransactionType.REFUND)
        fun count(rows: Int) = if (rows == 1) "1 transaction" else "$rows transactions"
        fun words(days: Pair<LocalDate, LocalDate>) = if (days.first == days.second) days.first.short else "${days.first.short} – ${days.second.short}"
    }
}

/** Nothing empty is written. "type", "categoryID" and "accountID" are from before there could be several (iPhone build 90, Android 0.9.14). */
val FilterType = ItemType<TransactionFilter>("filter", {
    put("name", it.name); putOpt("query", it.search.ifEmpty { null })
    fun some(key: String, values: List<String>) { if (values.isNotEmpty()) put(key, JSONArray(values.sorted())) }
    some("types", it.types.map { type -> type.wire }); some("categoryIDs", it.categoryIds.map(String::uppercase)); some("subcategoryIDs", it.subcategoryIds.map(String::uppercase)); some("accountIDs", it.accountIds.map(String::uppercase))
    if (it.noCategory) put("noCategory", true)
    putOpt("minSen", it.minSen); putOpt("maxSen", it.maxSen); putOpt("period", it.period?.wire)
    if (it.period == null) { putDay("from", it.from); putDay("to", it.to) }
    if (it.sort != TransactionSort.NEWEST) put("sort", it.sort.wire)
}, { id ->
    fun several(key: String, one: String) = (texts(key) ?: listOfNotNull(text(one)))
    TransactionFilter(id, text("name").orEmpty(), text("query"), several("types", "type").mapNotNullTo(mutableSetOf()) { fromWire<TransactionType>(it) },
        several("categoryIDs", "categoryID").mapTo(mutableSetOf(), String::lowercase), bool("noCategory") == true, several("accountIDs", "accountID").mapTo(mutableSetOf(), String::lowercase),
        long("minSen"), long("maxSen"), DatePeriod.entries.find { it.wire == text("period") }, appleDay("from"), appleDay("to"),
        TransactionSort.entries.find { it.wire == text("sort") } ?: TransactionSort.NEWEST,
        texts("subcategoryIDs").orEmpty().mapTo(mutableSetOf(), String::lowercase))
})

/** The same payment again, as typed in now: nothing of where it came from or what it was linked to. */
fun Transaction.duplicate(now: Long) = Transaction(newId(), type, amountSen, now, accountId, destinationId, categoryId, merchant, note, method = method, createdAt = now, updatedAt = now,
    // Left out because it was a debt; the copy isn't one.
    extra = extra.copy(leftOut = extra.leftOut.takeIf { !extra.isBetweenPeople }, debtId = null, personId = null, person = null, linkedPerson = null, before = null, notPayback = null, splitId = null, matchedPayment = null, plans = null, groupId = null, personalSen = null, detected = null, renamed = null))
