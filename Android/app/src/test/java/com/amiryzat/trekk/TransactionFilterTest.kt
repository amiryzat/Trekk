package com.amiryzat.trekk

import com.amiryzat.trekk.domain.*
import org.junit.Assert.*
import org.junit.Test
import java.time.LocalDate

/** The same cases as the iPhone's TransactionFilterTests. All data is synthetic. */
class TransactionFilterTest {
    private fun day(y: Int, m: Int, d: Int) = LocalDate.of(y, m, d)
    private val today = day(2026, 12, 25)
    private val categories = listOf("Food", "Salary", "Transport").map { Category(it, it) }
    private val book: Book

    init {
        fun row(name: String, type: TransactionType, sen: Long, on: LocalDate, hour: Int, account: String, to: String? = null, category: String? = null, leftOut: Boolean? = null, status: Status = Status.CONFIRMED) =
            (on.startMs + hour * 3_600_000L).let { Transaction(name, type, sen, it, account, to, category, name, status = status, createdAt = it, updatedAt = it, extra = TransactionExtra(leftOut = leftOut)) }
        val rows = listOf(
            row("lunch", TransactionType.EXPENSE, 1_000, day(2026, 12, 25), 9, "bank", category = "Food"),
            row("dinner", TransactionType.EXPENSE, 5_000, day(2026, 12, 21), 0, "wallet", category = "Food"),
            row("train", TransactionType.EXPENSE, 2_000, day(2026, 12, 20), 23, "bank", category = "Transport"),
            row("lunch back", TransactionType.REFUND, 400, day(2026, 12, 22), 0, "bank", category = "Food"),
            row("salary", TransactionType.INCOME, 300_000, day(2026, 12, 1), 0, "bank", category = "Salary"),
            row("top up", TransactionType.TRANSFER, 5_000, day(2026, 12, 21), 0, "bank", "wallet"),
            row("withdrawal", TransactionType.TRANSFER, 10_000, day(2026, 11, 30), 23, "bank", "cash"),
            row("unknown", TransactionType.EXPENSE, 700, day(2026, 11, 2), 0, "cash"),
            row("deleted category", TransactionType.EXPENSE, 300, day(2026, 1, 5), 0, "cash", category = "gone"),
            row("lent", TransactionType.EXPENSE, 9_000, day(2026, 12, 3), 0, "bank", category = "Food", leftOut = true),
            row("fixed", TransactionType.BALANCE_INCREASE, 5_000, day(2026, 12, 2), 0, "cash"),
            row("not confirmed", TransactionType.EXPENSE, 5_000, day(2026, 12, 21), 0, "bank", category = "Food", status = Status.NEEDS_REVIEW))
        book = Book(mapOf(Kinds.accounts to listOf("bank", "wallet", "cash").associateWith { Account(it, "Synthetic $it", Provider.CASH, 0, 0) },
            Kinds.categories to categories.associateBy { it.id }, Kinds.transactions to rows.associateBy { it.id }))
    }

    private fun found(filter: TransactionFilter) = filter.apply(book, today)
    private fun names(filter: TransactionFilter) = found(filter).map { it.id }.toSet()

    @Test fun eachFilterByItself() {
        assertEquals(11, found(TransactionFilter()).size) // all but the one waiting in Review
        assertEquals(setOf("salary"), names(TransactionFilter(types = setOf(TransactionType.INCOME))))
        assertEquals(setOf("salary", "lunch back"), names(TransactionFilter(types = setOf(TransactionType.INCOME, TransactionType.REFUND))))
        assertEquals(setOf("lunch", "dinner", "lunch back", "lent"), names(TransactionFilter(categoryIds = setOf("Food"))))
        assertEquals(setOf("lunch", "dinner", "lunch back", "lent", "train"), names(TransactionFilter(categoryIds = setOf("Food", "Transport"))))
        // Transfers and corrections never have a category, so they aren't missing one.
        assertEquals(setOf("unknown", "deleted category"), names(TransactionFilter(noCategory = true)))
        assertEquals(setOf("unknown", "deleted category", "train"), names(TransactionFilter(categoryIds = setOf("Transport"), noCategory = true)))
        // Both sides of a transfer belong to it.
        assertEquals(setOf("dinner", "top up"), names(TransactionFilter(accountIds = setOf("wallet"))))
        assertEquals(setOf("lunch", "lunch back"), names(TransactionFilter(query = " LUNCH ")))
    }

    @Test fun amountsAreIncludedOnBothEnds() {
        assertEquals(setOf("dinner", "top up", "withdrawal", "lent", "fixed"), names(TransactionFilter(minSen = 5_000, maxSen = 10_000)))
        assertEquals(names(TransactionFilter(minSen = 5_000, maxSen = 10_000)), names(TransactionFilter(minSen = 10_000, maxSen = 5_000)))
        assertEquals(setOf("lunch back", "deleted category"), names(TransactionFilter(maxSen = 400)))
        assertEquals(setOf("salary"), names(TransactionFilter(minSen = 300_000)))
    }

    @Test fun periodsFollowTheCalendar() {
        assertEquals(day(2026, 12, 21) to day(2026, 12, 27), DatePeriod.THIS_WEEK.days(today))
        assertEquals(day(2026, 12, 1) to day(2026, 12, 31), DatePeriod.THIS_MONTH.days(today))
        assertEquals(day(2027, 2, 1) to day(2027, 2, 28), DatePeriod.LAST_MONTH.days(day(2027, 3, 31)))
        assertEquals(day(2026, 12, 1) to day(2026, 12, 31), DatePeriod.LAST_MONTH.days(day(2027, 1, 1)))
        assertEquals(day(2026, 9, 27) to today, DatePeriod.LAST_90_DAYS.days(today))
        assertEquals(day(2026, 1, 1) to day(2026, 12, 31), DatePeriod.THIS_YEAR.days(today))
        // The last hour of a day belongs to it.
        assertEquals(setOf("lunch", "dinner", "lunch back", "top up"), names(TransactionFilter(period = DatePeriod.THIS_WEEK)))
        assertEquals(setOf("withdrawal", "unknown"), names(TransactionFilter(period = DatePeriod.LAST_MONTH)))
        assertEquals(setOf("train"), names(TransactionFilter(from = day(2026, 12, 20), to = day(2026, 12, 20))))
        assertEquals(3, found(TransactionFilter(from = day(2026, 12, 21), to = day(2026, 12, 20))).size) // the wrong way round
        // The moving period wins.
        assertEquals(setOf("withdrawal", "unknown"), names(TransactionFilter(period = DatePeriod.LAST_MONTH, from = day(2026, 12, 20), to = day(2026, 12, 20))))
    }

    @Test fun combinedFiltersAllHold() {
        val filter = TransactionFilter(types = setOf(TransactionType.EXPENSE, TransactionType.TRANSFER), categoryIds = setOf("Food"), accountIds = setOf("bank", "wallet"),
            minSen = 1_000, maxSen = 5_000, period = DatePeriod.THIS_MONTH)
        assertEquals(setOf("lunch", "dinner"), names(filter))
        // The same rows as each filter alone, intersected.
        val alone = listOf(TransactionFilter(types = filter.types), TransactionFilter(categoryIds = filter.categoryIds), TransactionFilter(accountIds = filter.accountIds),
            TransactionFilter(minSen = 1_000, maxSen = 5_000), TransactionFilter(period = DatePeriod.THIS_MONTH)).map(::names)
        assertEquals(alone.reduce { a, b -> a intersect b }, names(filter))
        assertTrue(found(TransactionFilter(types = setOf(TransactionType.INCOME), categoryIds = setOf("Food"))).isEmpty())
    }

    @Test fun totalsFollowTheRowsAndCountTransfersOnce() {
        // Both accounts of the transfer are chosen: one row, once, and neither spending nor income.
        val both = TransactionFilter(accountIds = setOf("bank", "wallet"), period = DatePeriod.THIS_MONTH)
        val rows = found(both)
        assertEquals(1, rows.count { it.type == TransactionType.TRANSFER })
        assertEquals("7 transactions · Income RM3,000.00 · Transfers RM50.00", both.result(rows))
        val (slices, net) = Ledger.categorySpending(rows, categories)
        assertEquals(1_000L + 5_000 + 2_000 - 400, net) // without what was lent
        assertEquals(rows.sumOf(Ledger::spendingSen), net)
        assertEquals(listOf(5_600L, 2_000L), slices.map { it.amountSen })

        val income = TransactionFilter(types = setOf(TransactionType.INCOME, TransactionType.TRANSFER))
        assertEquals(Breakdown.INCOME, income.breakdown)
        assertEquals("3 transactions · Transfers RM150.00", income.result(found(income)))
        val (received, total) = Ledger.categorySpending(found(income), categories, of = Breakdown.INCOME)
        assertEquals(300_000L, total)
        assertEquals(listOf("Salary"), received.map { it.name })
        assertNull(TransactionFilter(types = setOf(TransactionType.TRANSFER)).breakdown)
        assertEquals(Breakdown.SPENDING, TransactionFilter().breakdown)
        assertEquals(Breakdown.SPENDING, TransactionFilter(types = setOf(TransactionType.REFUND)).breakdown)
        assertEquals("1 transaction", TransactionFilter(types = setOf(TransactionType.INCOME)).let { it.result(found(it)) })
    }

    /** Tapping a part of the ring has to find exactly the money it stands for, also in "Other". */
    @Test fun everyPartOfTheRingFindsItsOwnMoney() {
        val many = (0..7).map { Category("$it", "Synthetic $it") }
        fun spent(id: String, sen: Long, category: String?) = Transaction(id, TransactionType.EXPENSE, sen, today.startMs, "bank", categoryId = category, createdAt = 0, updatedAt = 0)
        val rows = many.mapIndexed { i, category -> spent("s$i", 100L * (i + 1), category.id) } + spent("none", 50, null)
        val book = Book(mapOf(Kinds.categories to many.associateBy { it.id }, Kinds.transactions to rows.associateBy { it.id }))
        val (slices) = Ledger.categorySpending(rows, many)
        assertEquals(5, slices.size)
        assertEquals("Other", slices.last().name)
        for (slice in slices) assertEquals(slice.name, slice.amountSen,
            TransactionFilter(categoryIds = slice.categoryIds.filterNotNull().toSet(), noCategory = null in slice.categoryIds).apply(book, today).sumOf(Ledger::spendingSen))
    }

    @Test fun sortedByAmount() {
        val expenses = found(TransactionFilter(types = setOf(TransactionType.EXPENSE), period = DatePeriod.THIS_MONTH))
        assertEquals(listOf("lent", "dinner", "train", "lunch"), Ledger.byAmount(expenses, true).map { it.id })
        assertEquals(listOf("lunch", "train", "dinner", "lent"), Ledger.byAmount(expenses, false).map { it.id })
        // Among equals the newest is first, both ways.
        val equals = found(TransactionFilter(minSen = 5_000, maxSen = 5_000)).filter { it.id != "top up" }
        for (way in listOf(true, false)) assertEquals(listOf("dinner", "fixed"), Ledger.byAmount(equals, way).map { it.id })
    }

    @Test fun partsNameWhatIsOnAndSwitchOffAlone() {
        val filter = TransactionFilter(query = "lunch", types = setOf(TransactionType.REFUND, TransactionType.EXPENSE), categoryIds = setOf("Food"), noCategory = true, accountIds = setOf("bank"),
            minSen = 1_000, period = DatePeriod.THIS_MONTH, sort = TransactionSort.HIGHEST)
        val parts = filter.parts(book)
        assertEquals(listOf("Expense", "Refund", "Food", "No category", "Synthetic bank", "RM10.00 or more", "“lunch”", "This month", "Highest amount"), parts.map { it.second })
        for ((part, label) in parts) assertEquals(parts.map { it.second } - label, filter.removing(part).parts(book).map { it.second })
        val empty = parts.fold(filter) { left, part -> left.removing(part.first) }
        assertFalse(empty.isOn)
        assertEquals("", empty.summary(book))
        assertFalse(empty.copy(sort = TransactionSort.LOWEST).isOn) // sorting hides nothing
        assertEquals("RM50.00 or less", TransactionFilter(maxSen = 5_000).summary(book))
        assertEquals("RM10.00 – RM50.00", TransactionFilter(minSen = 5_000, maxSen = 1_000).summary(book))
        // A deleted account must not leave an empty list behind.
        assertEquals(11, found(TransactionFilter(accountIds = setOf("gone"))).size)
    }
}
