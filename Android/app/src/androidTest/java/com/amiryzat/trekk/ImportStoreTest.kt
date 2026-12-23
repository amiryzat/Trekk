package com.amiryzat.trekk

import androidx.test.platform.app.InstrumentationRegistry
import com.amiryzat.trekk.domain.*
import org.junit.Assert.*
import org.junit.Test

/** Saving statement rows, in a store of its own. Synthetic data, as in the iPhone's StatementImportTests. */
class ImportStoreTest {
    private val store = Store(InstrumentationRegistry.getInstrumentation().targetContext, null)

    @Test fun savesEveryRowOrNone() {
        val account = store.write { createAccount("Synthetic", Provider.CASH, 10_000) }.id
        val day = Ledger.today().minusDays(5)
        val rows = listOf(StatementRow(0, day, "SYNTHETIC PARKING", 500), StatementRow(1, day, "SYNTHETIC PARKING", 500), StatementRow(2, day.plusDays(1), "SYNTHETIC", 300, true))
        store.write { importStatement(rows, account) }
        assertEquals(listOf(300L, 500L, 500L), store.book().transactions.map { it.amountSen!! }.sorted())
        assertThrows(Problem::class.java) { store.write { importStatement(listOf(rows[0], rows[1].copy(amountSen = Money.maxSen + 1)), account) } }
        assertEquals(3, store.book().transactions.size)
    }
}
