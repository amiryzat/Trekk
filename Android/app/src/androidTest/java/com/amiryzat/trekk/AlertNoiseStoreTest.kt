package com.amiryzat.trekk

import androidx.test.platform.app.InstrumentationRegistry
import com.amiryzat.trekk.domain.*
import org.junit.Assert.*
import org.junit.Test

/** What happens to alerts that are no payments. Made-up alerts, own database. */
class AlertNoiseStoreTest {
    private val store = Store(InstrumentationRegistry.getInstrumentation().targetContext, null)
    private fun post(text: String, at: Long) = store.handle("test.bank", "Test", text, at, at)
    private fun rows() = store.book().transactions.associateBy { it.rawText?.removePrefix("Test\n") }

    @Test fun advertsArePutAwayAndDismissingTeaches() {
        val account = store.write { createAccount("Synthetic", Provider.BANK_ISLAM, 0) }.id
        store.write { linkApp("test.bank", "Test", account, since = 0) }
        assertNull(post("Get RM3 OFF your next ride", 1_000_000))
        assertNull(post("Your statement is ready", 2_000_000))
        val plan = post("Your plan renews on 3 May for RM5.00 a month", 3_000_000)!!
        val payment = post("You spent RM5.00 at KEDAI UJIAN", 4_000_000)!!
        assertEquals("a notice without an amount isn't stored", 3, store.book().transactions.size)
        assertEquals(Status.DISCARDED to AlertNoise.advert, rows()["Get RM3 OFF your next ride"]!!.let { it.status to it.reviewReason })
        assertEquals(setOf(plan.id, payment.id), store.book().review.map { it.id }.toSet())

        store.write { put(Kinds.transactions, plan.copy(id = "older", rawText = "Your plan renews on 1 April for RM5.00 a month")) }
        store.write { dismissReview(plan.id) }
        assertEquals("ones like it go too", listOf(payment.id), store.book().review.map { it.id })
        assertNull("and new ones stay out", post("Your plan renews on 9 June for RM7.00 a month", 5_000_000))

        val advert = rows()["Get RM3 OFF your next ride"]!!
        store.write { keepAlert(advert.id) }
        store.write { filterReview() }
        assertEquals("the user has the last word", Status.NEEDS_REVIEW, store.book()[Kinds.transactions][advert.id]!!.status)
        assertNotNull(post("Get RM4 OFF your next ride", 6_000_000))
        assertTrue("nothing counts as spent", store.book().confirmed.isEmpty())
        store.close()
    }
}
