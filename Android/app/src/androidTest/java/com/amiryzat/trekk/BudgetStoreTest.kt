package com.amiryzat.trekk

import android.content.Context
import androidx.test.platform.app.InstrumentationRegistry
import com.amiryzat.trekk.domain.*
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

/** Budgets and goals with their details in a real store. Synthetic data, in memory. */
class BudgetStoreTest {
    private val context = InstrumentationRegistry.getInstrumentation().targetContext

    @Test fun savesDetailsAndSavesDueGoalsOnce() {
        val store = Store(context, null)
        val today = Ledger.today()
        store.write { setBudget(null, 3_000, budgetExtra(RepeatCycle.DAILY, listOf(1, 5))) }
        assertEquals("""{"perDay":true,"days":[1,5]}""", Kinds.budgets.encode(store.book().budgets.single()).getJSONObject("extra").toString())
        store.write { setBudget(null, 4_000) } // without details keeps them
        assertEquals(RepeatCycle.DAILY, store.book().budgets.single().extra.period)
        store.write { setBudget(null, 4_000, budgetExtra(RepeatCycle.MONTHLY)) }
        assertTrue(Kinds.budgets.encode(store.book().budgets.single()).isNull("extra"))

        val extra = GoalExtra(autoSen = 500, autoCycle = RepeatCycle.WEEKLY, autoNext = today.minusDays(7), autoDay = 31)
        store.write { saveGoal(null, "Synthetic Trip", 100_000, 1_000, extra) } // two dates are due already
        val goal = store.book().goals.single()
        assertEquals(2_000L to extra.copy(autoNext = today.plusDays(7)), goal.savedSen to goal.extra)
        assertEquals(goal, Kinds.goals.decode(JSONObject(Kinds.goals.encode(goal).toString())))
        val before = store.book()
        store.write { saveDueGoals() }
        assertSame("nothing due, nothing written", before, store.book())
        val later = System.currentTimeMillis() + 8 * 86_400_000L
        store.write(later) { saveDueGoals() }
        store.write(later) { saveDueGoals() }
        assertEquals(2_500L, store.book().goals.single().savedSen)
        store.close()
    }

    @Test fun warnsOnceAndNotForOldRows() {
        val prefs = context.getSharedPreferences("trekk", Context.MODE_PRIVATE)
        val keys = listOf("trekk.budgetAlerts", "trekk.budgetAlerts.seen")
        val saved = keys.associateWith { prefs.all[it] }
        prefs.edit().apply { keys.forEach(::remove) }.commit()
        val store = Store(context, null)
        val sent = mutableListOf<String>()
        fun check(): List<String> { sent.clear(); BudgetAlerts.check(context, store) { _, text -> sent += text.first }; return sent.toList() }
        try {
            val account = store.write { createAccount("Synthetic A", Provider.RYT) }.id
            fun pay(sen: Long, edited: Long = System.currentTimeMillis()) = store.write {
                put(Kinds.transactions, Transaction(newId(), TransactionType.EXPENSE, sen, System.currentTimeMillis(), account, createdAt = edited, updatedAt = edited)) }
            store.write { setBudget(null, 10_000) }
            assertEquals(emptyList<String>(), check())
            pay(8_200); assertEquals(listOf("Overall budget: 82% used"), check()); assertEquals(emptyList<String>(), check())
            BudgetAlerts.turn(context, false)
            pay(1_400); assertEquals(emptyList<String>(), check())
            BudgetAlerts.turn(context, true)
            assertEquals(emptyList<String>(), check())
            pay(1_000); assertEquals(listOf("Overall budget is over by RM6.00"), check())
        } finally {
            prefs.edit().apply { for ((key, value) in saved) when (value) { null -> remove(key); is Boolean -> putBoolean(key, value); else -> putString(key, value.toString()) } }.commit()
            store.close()
        }
    }
}
