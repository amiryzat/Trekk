package com.amiryzat.trekk

import com.amiryzat.trekk.domain.*
import org.junit.Assert.*
import org.junit.Test

/** The checks on the on-device model's answers. Every name and amount is synthetic. */
class AiReadingTest {
    private val names = listOf("Food", "Health")

    @Test fun categories() {
        val shop = "MAWAR BAKERY STUDIO"
        assertEquals("Food", AiReading.category(" BAKERY | food.\nMerchant: X", shop, names))
        // No category, one that isn't there, no word, a word that says nothing, and one the shop's name doesn't have.
        for (answer in listOf("BAKERY | Unknown", "BAKERY | Drinks", "", "Food", "- | Food", "STUDIO | Food", "CINEMA | Food", "BAKERY | Food or Health")) assertNull(answer, AiReading.category(answer, shop, names))
        val prompt = AiReading.categoryPrompt(shop, CategoryRules.spendingChoices(listOf(Category("p", "Personal Care", extra = CategoryExtra(listOf("Haircut", "Skincare", "Cosmetics", "Spa & Massage"))), Category("o", "Other"), Category("i", "Income"))))
        assertTrue(prompt, "Personal Care (Haircut, Skincare, Cosmetics, Spa & Massage, Toiletries)\nUnknown" in prompt && "ROSE HAIR STUDIO" in prompt && "KLINIK" !in prompt)
    }

    @Test fun onlyPaymentsReachTheModel() {
        for (text in listOf("You spent MYR 24.90 at KEDAI UJIAN", "Bayaran RM18.00 kepada WARUNG CONTOH telah berjaya", "Refund RM39.90 from TOKO UJIAN"))
            assertTrue(text, AiReading.mayHoldPayment(text))
        // The model read the first two as money moved (measured on a Xiaomi 15T).
        for (text in listOf("Your payment of RM60.00 to KEDAI CONTOH was unsuccessful.", "Your bill of RM120.00 is due on 28 Dec.", "Bayaran RM18.00 tidak berjaya",
            "RM45.00 to KLINIK CONTOH is pending your approval", "Pemindahan RM200.00 gagal", "RM50.00 TAC 123456", "Hello")) assertFalse(text, AiReading.mayHoldPayment(text))
    }

    @Test fun alerts() {
        val text = "You spent MYR 2,300.50 at KEDAI\nUJIAN. Balance RM812.33"
        assertEquals(AiRead(TransactionType.EXPENSE, 230_050, "KEDAI UJIAN"), AiReading.alert("OUT | 2,300.50 | KEDAI UJIAN\nNotification:", text))
        assertEquals(AiRead(TransactionType.INCOME, 230_050, null), AiReading.alert("IN | RM2300.50 | SOMEONE ELSE", text)) // a name that isn't there
        for (answer in listOf("NONE | - | -", "OUT | 23.50 | KEDAI UJIAN", "OUT | - | KEDAI UJIAN", "OUT", "", "I think it was a payment")) assertNull(answer, AiReading.alert(answer, text))
    }

    @Test fun explanations() {
        val facts = listOf("Last 30 days: RM1,612.40", "Change: +42%")
        assertNotNull(AiReading.explanation("You spent RM1,612.40, up 42%.", facts))
        for (answer in listOf("You spent about RM1,600.", "Up 43%.", " ")) assertNull(answer, AiReading.explanation(answer, facts))
    }
}
