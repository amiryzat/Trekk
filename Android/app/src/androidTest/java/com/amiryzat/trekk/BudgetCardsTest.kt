package com.amiryzat.trekk

import android.graphics.Rect
import android.os.SystemClock
import android.view.MotionEvent
import com.amiryzat.trekk.domain.*
import org.json.JSONArray
import org.junit.Assert.*
import org.junit.Test

class BudgetCardsTest : PretendScreen() {
    private fun tile(name: String) = nodes().firstOrNull { it.contentDescription?.startsWith("$name, ") == true }
    private fun bounds(name: String) = Rect().also { checkNotNull(tile(name)) { "Missing budget $name" }.getBoundsInScreen(it) }

    private fun touch(from: Rect, to: Rect = from, hold: Boolean = false) {
        val down = SystemClock.uptimeMillis()
        fun send(action: Int, fraction: Float) {
            val x = from.centerX() + (to.centerX() - from.centerX()) * fraction
            val y = from.centerY() + (to.centerY() - from.centerY()) * fraction
            val event = MotionEvent.obtain(down, SystemClock.uptimeMillis(), action, x, y, 0)
            try { assertTrue(phone.uiAutomation.injectInputEvent(event, true)) } finally { event.recycle() }
        }
        send(MotionEvent.ACTION_DOWN, 0f)
        if (hold) Thread.sleep(750)
        if (from != to) for (step in 1..16) { send(MotionEvent.ACTION_MOVE, step / 16f); Thread.sleep(16) }
        if (hold && from != to) Thread.sleep(500)
        send(MotionEvent.ACTION_UP, 1f)
        Thread.sleep(1000)
    }

    @Test fun movesExpandedBudgetIntoPreviewAndRestoresOrder() {
        val user = server.add("a@example.com", password, "person_a")
        logIn("a@example.com")
        store.write {
            setBudget(null, 10_000)
            for (name in listOf("Food", "Home", "Shopping", "Transport")) setBudget(book.categories.first { it.name == name }.id, 1_000)
            val bank = createAccount("Synthetic Bank", Provider.RYT)
            val food = book.categories.first { it.name == "Food" }
            saveTransaction(Transaction(newId(), TransactionType.EXPENSE, 2_000, now, bank.id, categoryId = food.id, createdAt = now, updatedAt = now))
            saveGoal(null, "Synthetic Goal", 10_000, 0)
        }
        open(); tap("Goals"); sees("Monthly Budgets"); sees("Show more")
        val width = bounds("Home").width()
        assertEquals(bounds("Overall budget").width(), bounds("Food").width(), 1)
        assertEquals(bounds("Food").top, bounds("Overall budget").top)
        assertTrue(bounds("Home").top > bounds("Food").top)
        assertNull(tile("Shopping")); assertNull(tile("Transport"))

        tap("Show more")
        touch(bounds("Home"), Rect(bounds("Home")).apply { offset(0, -500) })  // the last card is behind the tab bar
        sees("Show less")
        assertEquals(width, bounds("Transport").width(), 1)
        assertEquals(bounds("Home").top, bounds("Shopping").top)
        val before = store.book().orderedBudgets()
        // From the wide last card to the first place, then back: the others make room each time.
        val places = listOf("Overall budget", "Food", "Home", "Shopping", "Transport").map(::bounds)
        touch(places[4], places[0], hold = true)
        assertEquals(listOf(4, 0, 1, 2, 3).map { before[it].id }, store.book().orderedBudgets().map { it.id })
        touch(bounds("Transport"), bounds("Shopping"), hold = true)
        assertEquals(before.map { it.id }, store.book().orderedBudgets().map { it.id })
        assertEquals(places, listOf("Overall budget", "Food", "Home", "Shopping", "Transport").map(::bounds))
        val ids = listOf(before[3], before[0], before[1], before[2], before[4]).map { it.id }
        touch(bounds("Shopping"), bounds("Overall budget"), hold = true)
        assertEquals(ids, store.book().orderedBudgets().map { it.id })
        tap("Show less"); sees("Show more")
        assertEquals(bounds("Overall budget").top, bounds("Shopping").top)
        assertTrue(bounds("Shopping").left < bounds("Overall budget").left)
        assertNotNull(tile("Food")); assertNull(tile("Home")); assertNull(tile("Transport"))

        sync.now(); settle()
        val wire = user.tables.getValue("items").getValue(BudgetOrder.id)
        assertEquals("budgetOrder", wire.getString("kind"))
        assertEquals("2F5E8FE3-9D49-8BFC-B55B-CC5D467774AC", wire.getJSONObject("data").getString("id"))
        assertEquals(ids.map { it.uppercase() }, wire.getJSONObject("data").texts("ids"))
        val second = Store(context, null)
        try {
            val budgets = JSONArray(user.tables.getValue("budgets").values.toList())
            assertTrue(SyncStore(second).apply(mapOf("items" to JSONArray(listOf(wire)), "budgets" to budgets, "categories" to JSONArray(user.tables.getValue("categories").values.toList())), false))
            assertEquals(ids, second.book().orderedBudgets().map { it.id })
        } finally { second.close() }

        open(); tap("Goals"); sees("Show more")
        assertTrue(bounds("Shopping").left < bounds("Overall budget").left)
        assertNull(tile("Home")); assertNull(tile("Transport"))
        val actions = tile("Shopping")!!.actionList.map { it.label?.toString() }
        assertTrue("Shopping actions: $actions", "Move later" in actions)
        tap("Show more")
        val start = bounds("Shopping")
        touch(start, Rect(start).apply { offset(0, -350) })
        assertTrue("a quick swipe scrolls the page", bounds("Shopping").top < start.top)
        assertEquals(ids, store.book().orderedBudgets().map { it.id })
        touch(bounds("Shopping"))
        tap("Edit Budget")
        sees("Edit budget")
    }

    private fun assertEquals(expected: Int, actual: Int, tolerance: Int) = assertTrue("$actual within $tolerance of $expected", kotlin.math.abs(actual - expected) <= tolerance)
}
