package com.amiryzat.trekk

import com.amiryzat.trekk.domain.*
import org.junit.Assert.*
import org.junit.Test
import java.time.LocalDate

/** Made-up statements in no bank's layout, the same samples as the iPhone's StatementImportTests. All synthetic. */
class StatementImportTest {
    /** "2026-11-01 -1250 NAME", with "?" when the direction is a guess. */
    private fun read(text: String, today: LocalDate = LocalDate.of(2026, 12, 23)) =
        StatementParser.read(text, today).rows.map { "${it.day} ${if (it.incoming) "+" else "-"}${it.amountSen}${if (it.guess) "?" else ""} ${it.text}" }

    @Test fun runningBalanceProvesAmountAndDirection() {
        assertEquals(listOf("2026-11-01 -1250 SYNTHETIC CAFE CARD PAYMENT 1234", "2026-11-02 -700 99 SPEEDTEST MART",
            "2026-11-03 +200000 SYNTHETIC PAY", "2026-11-03 -1000 TOPUP"), read("""
            Statement date: 30/11/2026
            Date Description Debit Credit Balance
            Opening balance 1,000.00
            01/11 SYNTHETIC CAFE 12.50 987.50
            CARD PAYMENT 1234
            02/11 99 SPEEDTEST MART 7.00 980.50
            03/11 SYNTHETIC PAY 2,000.00 2,980.50
            03/11 TOPUP RM10 10.00 2,970.50
            Closing balance 2,970.50
            Total debit 29.50
            """.trimIndent()))
        assertEquals(listOf("2026-12-12 -500 SYNTHETIC B", "2026-12-11 +4000 SYNTHETIC A", "2026-12-10 -100? SYNTHETIC C"),
            read("12 Dec 2026 SYNTHETIC B 5.00 95.00\n11 Dec 2026 SYNTHETIC A 40.00 100.00\n10 Dec 2026 SYNTHETIC C 1.00 60.00"))
    }

    @Test fun missingYearsScreenshotsAndWrappedLines() {
        assertEquals(listOf("2026-12-28 -4590 99 SYNTHETIC", "2026-12-25 -500 SYNTHETIC MARKET ST", "2027-01-02 +50000 PAYMENT THANK YOU", "2027-01-03 -2350 SYNTHETIC"),
            read("Statement date 05 Jan 2027\n28 Dec 30 Dec 99 SYNTHETIC 45.90\n25 Dec 26 Dec SYNTHETIC MARKET ST 5.00\n02 Jan 03 Jan PAYMENT THANK YOU 500.00 CR\n03 Jan 03 Jan SYNTHETIC USD 5.00 23.50", LocalDate.of(2027, 1, 6)))
        assertEquals(listOf("2025-12-24 -100? SYNTHETIC"), read("24/12 SYNTHETIC 1.00"))
        assertEquals(listOf("2026-12-12 -1200 SYNTHETIC CAFE", "2026-12-12 +500 SYNTHETIC FRIEND", "2026-12-11 -120000 SYNTHETIC SHOP"),
            read("Balance RM 1,000.00\n12 Disember 2026\nSYNTHETIC CAFE -RM12.00\nSYNTHETIC FRIEND +RM 5\nFriday, 11 Dec 2026\nSYNTHETIC SHOP - RM 1,200.00"))
        assertEquals(listOf("2026-12-12 -1200? SYNTHETIC A", "2026-12-11 -100 SYNTHETIC B"), read("SYNTHETIC A RM12.00\n12 Dec 2026, 2:14 PM\nSYNTHETIC B RM1.00-\n11/12/2026 14:02"))
        val wrapped = StatementParser.read("01/12/2026 PAYMENT TO\nSYNTHETIC HOLDINGS 12.00\nLOOSE LINE\nNO DATE 5.00\n31/02/2026 BAD DATE 5.00", LocalDate.of(2026, 12, 23))
        assertEquals(listOf("PAYMENT TO SYNTHETIC HOLDINGS LOOSE LINE"), wrapped.rows.map { it.text })
        assertEquals(2, wrapped.undated)
    }

    private fun tx(type: TransactionType, sen: Long, at: Long, account: String, to: String? = null, shop: String? = null, items: List<ReceiptLine>? = null) =
        Transaction(newId(), type, sen, at, account, to, merchant = shop, createdAt = at, updatedAt = at, extra = TransactionExtra(items = items))

    /** Two equal payments on the statement and one in Trekk: only one of them is already there. */
    @Test fun eachRecordExplainsOneRow() {
        val day = LocalDate.of(2026, 12, 10)
        val at = day.startMs + 3_600_000
        val rows = listOf(StatementRow(0, day, "A", 500), StatementRow(1, day, "A", 500), StatementRow(2, day, "B", 700, true), StatementRow(3, day, "C", 900))
        val saved = listOf(tx(TransactionType.EXPENSE, 500, at, "mine"), tx(TransactionType.TRANSFER, 700, at, "other", "mine"), tx(TransactionType.EXPENSE, 900, at, "other"),
            tx(TransactionType.INCOME, 900, at, "mine"), tx(TransactionType.EXPENSE, 900, at + 2 * 86_400_000L, "mine"))
        assertEquals(setOf(0, 2), StatementParser.known(rows, saved, "mine"))
    }

    @Test fun receiptLines() {
        val receipt = ReceiptParser.read("""
            SYNTHETIC MART
            30/11/2026 14:22
            9551234567890 SYNTHETIC MILK 2 6.50 13.00 SR
            2 x Teh Ais 5.00
            100 PLUS 2.50
            BREAD
            2 X 3.20 6.40
            EGGS
            9551234 2 x 6.00
            RICE 10.00
            2 x 5.00
            CARROT
            0.525 kg x 8.00 4.20
            Member discount 1.00
            SST 6% 1.20
            TOTAL RM 60.40
            CASH 100.00
            """.trimIndent())!!
        assertEquals(6040L, receipt.amountSen)
        assertEquals(listOf(ReceiptLine("SYNTHETIC MILK", 1300, 2), ReceiptLine("Teh Ais", 500, 2), ReceiptLine("100 PLUS", 250), ReceiptLine("BREAD", 640, 2),
            ReceiptLine("EGGS", 1200, 2), ReceiptLine("RICE", 1000, 2), ReceiptLine("CARROT", 420), ReceiptLine("Member discount", -100)), receipt.items)
    }

    @Test fun pricesPerPieceAndCopies() {
        fun bought(days: Int, shop: String, line: ReceiptLine, type: TransactionType = TransactionType.EXPENSE) =
            tx(type, 100, LocalDate.of(2026, 12, 1).plusDays(days.toLong()).startMs, "a", shop = shop, items = listOf(line))
        val price = ItemPrices.list(listOf(bought(0, "Synthetic A", ReceiptLine("Milk ", 1000, 3)), bought(2, "Synthetic B", ReceiptLine("MILK", 400)),
            bought(1, "Synthetic C", ReceiptLine("milk", 300)), bought(3, "Synthetic D", ReceiptLine("milk", 1), TransactionType.REFUND))).single()
        assertEquals("MILK", price.name)
        assertEquals(listOf(400L, 300L, 333L), price.purchases.map { it.unitSen })
        assertEquals("Synthetic C", price.lowest.shop)
        assertEquals("Synthetic B", price.highest.shop)

        val lent = bought(0, "Synthetic A", ReceiptLine("Synthetic", 1)).copy(source = Source.NOTIFICATION, rawText = "synthetic",
            extra = TransactionExtra(leftOut = true, detail = "Fuel", debtId = "d", splitId = "s", matchedPayment = 1))
        val copy = lent.duplicate(5)
        assertEquals(Source.MANUAL, copy.source)
        assertEquals(5L, copy.occurredAt)
        assertNull(copy.rawText)
        assertEquals(TransactionExtra(detail = "Fuel"), copy.extra)
    }
}
