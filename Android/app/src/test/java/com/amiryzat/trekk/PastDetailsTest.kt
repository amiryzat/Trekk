package com.amiryzat.trekk

import com.amiryzat.trekk.domain.*
import org.junit.Assert.*
import org.junit.Test

/** The same cases as TransactionRowTitleTests.swift and PastDetailsTests.swift. All names and notes are synthetic. */
class PastDetailsTest {
    private var count = 0
    private fun row(merchant: String?, note: String? = null, day: Int = 0, type: TransactionType = TransactionType.EXPENSE, status: Status = Status.CONFIRMED) =
        (day * 86_400_000L).let { Transaction("t${count++}", type, 100, it, "bank", merchant = merchant, note = note, status = status, createdAt = it, updatedAt = it) }

    @Test fun titleShowsOnlyWhatTheUserKept() {
        assertEquals("Test note - Test merchant", row("Test merchant", "Test note").title("Test category"))
        assertEquals("mIxEd CASE - Test merchant", row("Test merchant", "  mIxEd CASE  ").title(null))
        for (empty in listOf(null, "", " \n ")) assertEquals("Test merchant", row("Test merchant", empty).title(null))
        assertEquals("Test note", row("  ", "Test note").title("Test category"))
        assertEquals("Test category", row("  ").title("Test category"))
        assertEquals("Test note", row(null, "Test note", type = TransactionType.TRANSFER).title(null))
        assertEquals("Transfer", row(null, type = TransactionType.TRANSFER).title(null))
        assertEquals("Balance adjustment", row(null, "Test audit reason", type = TransactionType.BALANCE_INCREASE).title(null))
    }

    @Test fun listsEachOnceNewestFirstFromTheSameKind() {
        val rows = listOf(row("KEDAI A", day = 1), row(" Kedai A ", day = 5), row("Kedai B", day = 3, type = TransactionType.REFUND), row("  ", day = 6), row(null, "Test note", 7),
            row("Test person", day = 8, type = TransactionType.TRANSFER), row("Test salary", day = 9, type = TransactionType.INCOME), row("Unread", day = 9, status = Status.NEEDS_REVIEW))
        assertEquals(listOf("Kedai A", "Kedai B"), PastDetails.list(rows, TransactionType.EXPENSE) { it.merchant })
        assertEquals(listOf("Kedai A", "Kedai B"), PastDetails.list(rows, TransactionType.REFUND) { it.merchant })
        assertEquals(listOf("Test salary"), PastDetails.list(rows, TransactionType.INCOME) { it.merchant })
        assertEquals(listOf("Test note"), PastDetails.list(rows, TransactionType.EXPENSE) { it.note })
    }

    @Test fun matchesStartThenWordThenAnywhere() {
        val past = listOf("Iced milk", "Almilky", "Milk tea", "Café milo", "Roti")
        assertEquals(listOf("Milk tea", "Iced milk", "Café milo", "Almilky"), PastDetails.matches("mil", past))
        assertEquals(listOf("Café milo"), PastDetails.matches("CAFE", past))
        assertEquals(listOf("Milk tea"), PastDetails.matches("milk tea", past)) // to fix the capitals
        assertTrue(PastDetails.matches("Milk tea ", past).isEmpty())
        assertTrue(PastDetails.matches("zzz", past).isEmpty())
        assertEquals(past, PastDetails.matches(" ", past + "Sixth"))
    }
}
