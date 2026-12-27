package com.amiryzat.trekk

import com.amiryzat.trekk.domain.*
import org.junit.Assert.*
import org.junit.Test
import java.time.LocalDate

/** The same cases as the iPhone's SearchTests. All data is synthetic. */
class SearchTest {
    private val bank = Account("bank", "Main", Provider.RYT, 0, 0)
    private val other = Account("other", "Tabung", Provider.AEON, 0, 0)
    private val life = Category("life", "Life & Entertainment", extra = CategoryExtra(details = listOf("Haircut", "Skincare"), starters = 1))
    private val food = Category("food", "Food")
    private fun row(id: Int, type: TransactionType, sen: Long, month: Int, day: Int, hour: Int, minute: Int, merchant: String?, note: String? = null, to: String? = null, category: String? = null,
        method: PaymentMethod? = null, extra: TransactionExtra = TransactionExtra()) = (LocalDate.of(2026, month, day).startMs + (hour * 60 + minute) * 60_000L).let {
        Transaction("$id", type, sen, it, "bank", to, category, merchant, note, method = method, createdAt = it, updatedAt = it, extra = extra) }
    private val rows = listOf(
        row(0, TransactionType.EXPENSE, 3_000, 12, 25, 14, 11, "Kedai Ujian", "Potong rambut", category = "life", extra = TransactionExtra(detail = "Haircut")),
        row(1, TransactionType.EXPENSE, 12_500, 12, 20, 9, 5, "McContoh’s Café", category = "food", method = PaymentMethod.DEBIT_CARD,
            extra = TransactionExtra(items = listOf(ReceiptLine("Teh ais", 300)), detected = "MCCONTOHS SDN BHD")),
        row(2, TransactionType.TRANSFER, 123_456, 11, 25, 0, 30, null, to = "other"),
        row(3, TransactionType.EXPENSE, 700, 11, 2, 12, 0, "7-Contoh"),
        row(4, TransactionType.BALANCE_INCREASE, 5_000, 10, 1, 8, 0, null))

    private fun found(query: String) = Ledger.filter(rows, query, null, listOf(bank, other), listOf(life, food)).map { it.id.toInt() }

    @Test fun findsEveryDetail() {
        assertEquals("Wellness, beauty", life.subcategory(rows[0].extra)?.name)
        val all = listOf(0, 1, 2, 3, 4)
        for ((query, places) in listOf(
            // The subcategory as the row shows it, as it was stored, and its category.
            "wellness" to listOf(0), "beauty" to listOf(0), "Wellness, beauty" to listOf(0), "wellness beauty" to listOf(0), "haircut" to listOf(0), "life & entertainment" to listOf(0),
            "rambut" to listOf(0), "ujian" to listOf(0), "teh ais" to listOf(1), "sdn bhd" to listOf(1), "debit card" to listOf(1), "uncategorised" to listOf(3), "adjustment" to listOf(4),
            // Accounts by their name and their bank.
            "tabung" to listOf(2), "aeon" to listOf(2), "ryt bank" to all, "transfer" to listOf(2),
            // Amounts as typed or as shown.
            "30.00" to listOf(0), "RM30" to listOf(0), "-RM30.00" to listOf(0), "1234.56" to listOf(2), "1,234.56" to listOf(2),
            // Spelling.
            "mccontoh's cafe" to listOf(1), "MCCONTOHS" to listOf(1), "7 contoh" to listOf(3), "7-contoh" to listOf(3),
            // Several details at once, in any order.
            "ryt wellness" to listOf(0), "food wellness" to emptyList(), "rambut december" to listOf(0),
            // Dates and times. A day beside a month isn't an amount.
            "december" to listOf(0, 1), "dec" to listOf(0, 1), "25 december" to listOf(0), "nov 25" to listOf(2), "25 december 2026" to listOf(0), "friday" to listOf(0), "25/12" to listOf(0),
            "25/12/2026" to listOf(0), "25/12/25" to emptyList(), "2:11 pm" to listOf(0), "14:11" to listOf(0), "12:30 am" to listOf(2),
            "" to all, "   " to all, "&" to listOf(0), "not there" to emptyList())) assertEquals(query, places, found(query))
    }
}
