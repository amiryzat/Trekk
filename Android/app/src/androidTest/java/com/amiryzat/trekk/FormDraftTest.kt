package com.amiryzat.trekk

import com.amiryzat.trekk.domain.*
import com.amiryzat.trekk.ui.FormDraft
import org.junit.Assert.*
import org.junit.Test
import java.time.LocalDate

/** What was typed into a form comes back after Android ended Trekk, once, for the same person and the same record. Synthetic data. */
class FormDraftTest : PretendScreen() {
    private val name = "e.g. Netflix, Spotify, Gym"

    @Test fun everyFieldComesBackForTheSameRecordOnly() {
        val prefs = context.getSharedPreferences("draft.test", 0).also { it.edit().clear().commit() }
        val bill = Subscription("BILL", "Test Power", 100, scheduled = LocalDate.of(2026, 1, 5), extra = SubscriptionExtra(isBill = true, endsOn = LocalDate.of(2027, 1, 5)))
        fun draft(of: Subscription = bill) = FormDraft(prefs, "bill", bill.id, of)
        draft().run {
            write("s", bill.copy(name = "Changed")); write("amount", "5"); write("category", null); write("days", setOf(1, 7))
            write("asset", Asset("A", values = listOf(AssetValue(LocalDate.of(2026, 1, 1), 5)))); write("extra", AccountExtra(note = "x"))
            write("t", Template("T", "Test", TransactionType.EXPENSE)); write("entry", QuickDraft(amountSen = 1)); write("cycle", 21 to 1)
        }
        val again = draft()
        assertEquals(bill.copy(name = "Changed"), again["s"]); assertEquals("5", again["amount"]); assertEquals(setOf(1, 7), again["days"])
        assertTrue("category" in again); assertNull(again["category"]); assertFalse("note" in again)
        // Paid in the meantime: the old date must not come back with the draft.
        assertFalse("amount" in draft(bill.copy(scheduled = LocalDate.of(2026, 2, 5))))
        assertFalse("amount" in FormDraft(prefs, "bill"))
        again.clear(); again.write("amount", "6") // a late change must not bring it back
        assertFalse("amount" in draft())
    }

    @Test fun aSubscriptionSurvivesARestartAndIsSavedOnce() {
        server.add("a@example.com", password, "person_a"); logIn("a@example.com"); spend(1_000)
        fun form() { open(); tap("Goals"); tap("Add Subscription") }
        form(); type(name, "Draft check"); type("Amount in ringgit", "12.9")
        form() // a new activity knows nothing of the old page, as after Android ended Trekk
        sees("Draft check"); sees("12.9")
        back(); tap("Add Subscription"); sees(name); assertNull(find("Draft check")) // left on purpose
        type(name, "Draft check"); type("Amount in ringgit", "12.9")
        form(); sees("Draft check")
        repeat(3) { nodes().filter { it.isScrollable }.forEach { it.performAction(android.view.accessibility.AccessibilityNodeInfo.ACTION_SCROLL_FORWARD) }; Thread.sleep(400) }
        tap("Add Subscription")
        assertEquals(1, Store.get(context).book().subscriptions.count { it.name == "Draft check" })
        form(); sees(name); assertNull(find("Draft check")); back()
    }

    @Test fun aTransactionStaysWithThePersonWhoTypedIt() {
        server.add("a@example.com", password, "person_a"); server.add("b@example.com", password, "person_b")
        logIn("a@example.com"); spend(1_000)
        open(); tap("Add"); type("Amount in ringgit", "8.5"); type("Merchant (optional)", "Draft shop")
        open(); tap("Add"); sees("Draft shop"); sees("8.5")
        close(); signOut(); logIn("b@example.com"); spend(2_000)
        open(); tap("Add"); sees("Merchant (optional)"); assertNull(find("Draft shop"))
    }
}
