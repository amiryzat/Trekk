package com.amiryzat.trekk

import androidx.test.platform.app.InstrumentationRegistry
import com.amiryzat.trekk.domain.*
import org.junit.Assert.*
import org.junit.Test

/** What the on-device model may change. Synthetic data, own database. */
class AiStoreTest {
    @Test fun onlyFillsWhatNobodyTouched() {
        val store = Store(InstrumentationRegistry.getInstrumentation().targetContext, null)
        val account = store.write { createAccount("Synthetic", Provider.RYT, 0) }.id
        val categories = store.book().categories
        val other = categories.first { it.name == "Other" }.id
        val food = categories.first { it.name == "Food" }.id
        fun alert(id: String, category: String?, updated: Long = 1_000) = Transaction(id, TransactionType.EXPENSE, 500, 1_000, account, categoryId = category, merchant = "QX $id",
            source = Source.NOTIFICATION, autoCategory = category?.let { true }, createdAt = 1_000, updatedAt = updated)
        fun review(id: String, text: String, why: String = "Unrecognised Ryt Bank notification") = Transaction(id, null, null, 1_000, account,
            source = Source.NOTIFICATION, status = Status.NEEDS_REVIEW, rawText = text, reviewReason = why, createdAt = 1_000, updatedAt = 1_000)
        store.write {
            for (t in listOf(alert("auto", other), alert("edited", other, 2_000), alert("sorted", food), review("paid", "You spent RM5.00 at KEDAI UJIAN"),
                review("declined", "Payment of RM5.00 to KEDAI UJIAN was declined"), review("pair", "RM5.00 to KEDAI UJIAN", "Ambiguous internal transfer match"))) put(Kinds.transactions, t)
        }
        assertEquals(listOf("auto"), store.book().unsorted().map { it.id })
        assertEquals(listOf("paid"), store.book().unread().map { it.id })

        store.write { sortLogged("auto", CategoryPick(other)) }
        assertEquals("Other is no answer", 1, store.book().unsorted().size)
        store.write { sortLogged("auto", CategoryPick(food)); sortLogged("edited", CategoryPick(food)); fillReview("paid", AiRead(TransactionType.EXPENSE, 500, "Kedai Ujian")); fillReview("declined", AiRead(TransactionType.EXPENSE, 500, null)) }
        val book = store.book()
        val rows = book.transactions.associateBy { it.id }
        assertEquals(food to true, rows["auto"]!!.let { it.categoryId to it.autoCategory })
        assertEquals("an edited row is the user's", other, rows["edited"]!!.categoryId)
        assertEquals(listOf(Status.NEEDS_REVIEW, 500L, "Kedai Ujian", AiReading.reason), rows["paid"]!!.let { listOf(it.status, it.amountSen, it.merchant, it.reviewReason) })
        assertNull(rows["declined"]!!.amountSen)
        assertTrue("never teaches the shop's history", AlertPipeline.suggestCategory("QX auto", book.transactions, categories)?.categoryId == other)
        assertEquals("a review item counts nowhere until confirmed", listOf("auto", "edited", "sorted"), book.confirmed.map { it.id }.sorted())
        store.close()
    }
}
