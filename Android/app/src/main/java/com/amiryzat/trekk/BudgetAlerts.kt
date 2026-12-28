package com.amiryzat.trekk

import android.content.Context
import com.amiryzat.trekk.domain.*
import org.json.JSONObject

/** Says when spending passes 80%, 100% or when the limit is exceeded of a budget. The rules are [BudgetPlan.check]; what was already said is kept on this phone only. */
object BudgetAlerts {
    private const val enabledKey = "trekk.budgetAlerts"
    private const val seenKey = "trekk.budgetAlerts.seen"
    private fun prefs(context: Context) = context.getSharedPreferences("trekk", Context.MODE_PRIVATE)

    fun isOn(context: Context) = prefs(context).getBoolean(enabledKey, true)
    fun turn(context: Context, on: Boolean) = prefs(context).edit().putBoolean(enabledKey, on).apply()

    /** After a change. A bank alert and the open app can both ask, so one at a time. */
    @Synchronized fun check(context: Context, store: Store = Store.get(context), now: Long = System.currentTimeMillis(), post: (Budget, Pair<String, String>) -> Unit = { b, text -> Notices.budget(context, b.id, text) }) {
        if (Sync.isSignedOut(context)) return
        val book = store.book()
        if (book.budgets.isEmpty()) return
        val seen = store.settings.getString(seenKey, null)?.let(::JSONObject) ?: JSONObject()
        val memory = JSONObject()
        for (budget in book.budgets) {
            val status = BudgetPlan.status(budget, Ledger.today(now), book.transactions)
            val old = seen.optJSONObject(budget.id)?.let { BudgetMemory(it.getString("setup"), it.day("start")!!, it.getInt("level")) }
            val (new, warns) = BudgetPlan.check(budget, status, old, now)
            memory.put(budget.id, JSONObject().put("setup", new.setup).put("start", time(new.start.startMs)).put("level", new.level))
            // Also remembered while switched off, so switching it on doesn't bring up old warnings.
            if (warns && isOn(context)) post(budget, BudgetPlan.warning(if (budget.categoryId == null) "Overall" else book.category(budget.categoryId)?.name ?: "Category", status))
        }
        store.settings.edit().putString(seenKey, memory.toString()).apply()
    }
}
