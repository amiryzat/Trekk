package com.amiryzat.trekk

import com.amiryzat.trekk.domain.*
import org.junit.Assert.*
import org.junit.Test

/** The filters at the bottom of Statistics and Transactions, moved with a finger. */
class PeriodPanelTest : PretendScreen() {
    /** From the panel's dots, which are always in the same place while it is closed. */
    private fun drag(x: Int, y: Int) {
        val at = android.graphics.Rect().also { sees("Kind of period").getBoundsInScreen(it) }
        phone.uiAutomation.executeShellCommand("input swipe ${at.centerX() - x / 2} ${at.top - 40} ${at.centerX() + x / 2} ${at.top - 40 + y} 200").close()
        Thread.sleep(1500)
    }

    @Test fun aSwipeChoosesDaysAndAPullOpensTheFilters() {
        server.add("a@example.com", password, "person_a"); logIn("a@example.com"); spend(1_000)
        store.write {
            val at = Ledger.today().minusMonths(3).startMs
            saveTransaction(Transaction(newId(), TransactionType.INCOME, 70_000, at, book.accounts.first().id, note = "Synthetic pay", createdAt = at, updatedAt = at))
        }
        settle(); open(); tap("Statistics"); sees("This month"); sees("-RM10.00")
        // Each kind of period keeps its own choice, and swiping to it shows that.
        drag(-500, 0); sees("From ${Ledger.today().withDayOfMonth(1).short}")
        drag(500, 0); sees("This month")
        drag(500, 0); tap("Last 12 months"); sees("+RM690.00")
        drag(-500, 0); sees("This month"); sees("-RM10.00"); drag(500, 0); sees("+RM690.00")

        drag(0, -900); sees("2 transactions"); assertNull("the page behind isn't read out", find("CASH FLOW"))
        tap("Income"); sees("1 transaction"); back(); sees("CASH FLOW"); sees("+RM700.00"); assertNull(find("1 transaction"))
        tap("Clear filters"); sees("+RM690.00")
        tap("SPENDING"); sees("Spent"); assertNull("no tab bar", find("Goals")); drag(-500, 0); sees("This month"); back(); sees("-RM10.00") // the same filter
        back(); sees("Spent this week")

        tap("More"); tap("Transactions"); sees("Synthetic 1000"); assertNull(find("Synthetic pay")); assertNull(find("Goals"))
        drag(500, 0); tap("Last 12 months"); sees("Synthetic pay")
        tap("Filters"); sees("2 transactions") // the handle at the top
        tap("Accounts"); sees("Synthetic"); tap("Sort"); sees("Oldest first"); assertNull("one kind at a time", find("Synthetic")); back(); sees("Synthetic pay"); assertNull(find("2 transactions")); back(); sees("Goals")
    }

    /** Another period before the rows of the last one have come to rest. */
    @Test fun rowsEndRightWhenTheirMovementIsInterrupted() {
        server.add("a@example.com", password, "person_a"); logIn("a@example.com"); spend(1_000)
        store.write {
            for (days in listOf(3L, 20L, 60L)) {
                val at = Ledger.today().minusDays(days).startMs
                saveTransaction(Transaction(newId(), TransactionType.INCOME, 1_000 * days, at, book.accounts.first().id, note = "Synthetic $days", createdAt = at, updatedAt = at))
            }
        }
        settle(); open(); tap("Statistics"); drag(500, 0); tap("INCOME"); sees("Earned")
        fun quickly(vararg periods: String) = periods.forEach { period ->
            var node: android.view.accessibility.AccessibilityNodeInfo? = sees(period)
            while (node != null && !node.isClickable) node = node.parent
            node!!.performAction(android.view.accessibility.AccessibilityNodeInfo.ACTION_CLICK); Thread.sleep(120)
        }
        fun down() { phone.uiAutomation.executeShellCommand("input swipe 500 1700 500 300 300").close(); Thread.sleep(1200) }
        fun rows() = nodes().mapNotNull { it.text?.toString() }.filter { it.startsWith("Synthetic ") }
        quickly("Last 12 months", "Last 7 days", "Last 12 months", "Last 30 days"); Thread.sleep(900)
        down()
        assertEquals(listOf("Synthetic 3", "Synthetic 20"), rows())
        quickly("Last 7 days", "Last 12 months"); Thread.sleep(900)
        down()
        assertEquals(listOf("Synthetic 3", "Synthetic 20", "Synthetic 60"), rows())
        val tops = listOf(3, 20, 60).map { days -> android.graphics.Rect().also { sees("Synthetic $days").getBoundsInScreen(it) }.top }
        assertEquals("evenly below each other", tops[1] - tops[0], tops[2] - tops[1])
    }
}
