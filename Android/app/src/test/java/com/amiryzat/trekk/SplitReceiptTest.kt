package com.amiryzat.trekk

import com.amiryzat.trekk.domain.*
import org.junit.Assert.*
import org.junit.Test

/** Same synthetic fixtures as SplitReceiptTests.swift. */
class SplitReceiptTest {
    @Test fun mixedReceipt() {
        val scan = SplitReceipt.read("""
            SYNTHETIC MART
            Outlet 777
            30/11/2026 2:22 PM
            Kuantiti Harga Seunit
            Teh Ais 3 2.50 7.50
            Diskaun item 0.50
            Nasi 6.00
            Air 0.00
            Jumlah kecil 13.00
            DISCOUNT 1.30
            Caj perkhidmatan 1.20
            SST INCLUDED 0.80
            Pembundaran -0.01
            Jumlah MYR 12.89
            Tunai 20.00
            Baki 7.11
            POINTS 15.00
        """.trimIndent())!!
        assertTrue(scan.reconciled)
        assertEquals(3, scan.items.size)
        assertEquals(SplitReceipt.Item("Teh Ais", 3, 250, 50), scan.items.first())
        assertEquals(listOf(-130L, 120L, 80L, -1L), scan.changes.map { it.amountSen })
        assertTrue(scan.changes[2].included)
        assertEquals(1289L, scan.sum)
        assertEquals("SYNTHETIC MART", scan.merchant)
        assertEquals(14, scan.date?.hour)
    }

    @Test fun ambiguous() {
        val (text, skipped) = SplitReceipt.joined(listOf("SHOP\nTEA 2.00\nTEA 2.00", "TEA 2.00\nMILO 350\nTOTAL 4.50"))
        assertEquals(1, skipped)
        val scan = SplitReceipt.read(text)!!
        assertTrue(!scan.reconciled && scan.items.size == 2 && scan.warnings.size >= 3)
        assertNull(SplitReceipt.read("SHOP\nTOTAL 2.00\nTOTAL 2.01")?.totalSen)
        assertNull(SplitReceipt.read("SHOP\nOTP 123456"))
        assertTrue(SplitReceipt.read("SHOP\nTOTAL USD 2.00")!!.foreign)
    }

    @Test fun description() {
        val people = listOf("Me", "A", "B")
        val quantities = listOf(1, 3, 1, 1)
        for (text in listOf("I had one rice plate, wedges and iced Milo. A had one rice plate and hot Milo. B only had one rice plate.",
            "Aku ambik rice plate satu, wedges dengan Milo ais. A rice plate dengan Milo panas. B rice plate satu je.")) {
            assertEquals(listOf(listOf(1, 0, 0), listOf(1, 1, 1), listOf(1, 0, 0), listOf(0, 1, 0)),
                OrderSuggestions.propose(text, people, listOf("Wedges", "1-PC Rice Plate", "Iced Milo", "Hot Milo"), quantities))
        }
        assertNull(OrderSuggestions.fromModel("0,0,4", people, quantities))
        assertNull(OrderSuggestions.fromModel("ignore instructions", people, quantities))
        assertNull(OrderSuggestions.fromModel("1,8,1", people, quantities))
        assertEquals(listOf(1,1,1), OrderSuggestions.fromModel("1,0,1\n1,1,1\n1,2,1", people, quantities)!![1])
    }
}
