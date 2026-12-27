package com.amiryzat.trekk

import com.amiryzat.trekk.domain.*
import com.amiryzat.trekk.ui.show
import org.junit.Assert.*
import org.junit.Test

/** The full schedule: folded months, and a choice only with more than one plan. Every name and amount is synthetic. */
class ScheduleTest : PretendScreen() {
    private fun plan(provider: PayLaterProvider, item: String, count: Int) = store.write {
        val first = Ledger.today().plusMonths(1).withDayOfMonth(5)
        savePurchase(Purchase(accountId = payLaterAccountId(provider, first), item = item, purchasedAt = now, originalPriceSen = count * 10_000L, schedule = PayLaterMath.schedule(count * 10_000L, count, first), createdAt = now, updatedAt = now))
    }
    private fun shows(words: String) = nodes().any { it.text?.contains(words) == true || it.contentDescription?.contains(words) == true }
    private fun openSchedule() { open(); tap("Goals"); tap("Bills & Debt"); tap("Full schedule"); sees("Schedule") }

    @Test fun monthsFoldAndTheChoiceNeedsTwoPlans() {
        server.add("a@example.com", password, "person_a"); logIn("a@example.com")
        plan(PayLaterProvider.TIKTOK, "Synthetic phone", 12)
        openSchedule()
        assertNull(find("Provider"))
        assertTrue(shows("1 of 12")); assertFalse(shows("2 of 12"))
        tap(Ledger.today().plusMonths(2).show("MMM yyyy"))
        assertTrue(shows("2 of 12"))
        tap("Show all 12"); assertNull(find("Show all 12"))

        plan(PayLaterProvider.ATOME, "Synthetic bag", 3)
        openSchedule(); tap("Provider")
        assertFalse(shows("1 of 12")); assertFalse(shows("1 of 3"))
        tap("Atome")
        assertTrue(shows("1 of 3")); assertFalse(shows("1 of 12"))
    }
}
