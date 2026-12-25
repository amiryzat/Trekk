package com.amiryzat.trekk

import androidx.test.platform.app.InstrumentationRegistry
import com.amiryzat.trekk.domain.*
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Assume.assumeTrue
import org.junit.FixMethodOrder
import org.junit.Test
import org.junit.runners.MethodSorters

/**
 * Emulator only: these replace the app's data. Synthetic data, and a throwaway Supabase login passed in:
 * `am instrument -w -e email … -e password … com.amiryzat.trekk.test/androidx.test.runner.AndroidJUnitRunner`
 */
@FixMethodOrder(MethodSorters.NAME_ASCENDING)
class SyncLiveTest {
    private val context = InstrumentationRegistry.getInstrumentation().targetContext
    private val args = InstrumentationRegistry.getArguments()
    private val store get() = Store.get(context)
    private val data get() = SyncStore(store)
    private val sync get() = Sync.get(context)
    private fun arg(name: String) = args.getString(name).also { assumeTrue("needs -e $name", it != null) }!!
    private fun logIn() = sync.cloud.token("password", JSONObject().put("email", arg("email")).put("password", arg("password")))

    private fun <T> onWorker(block: () -> T): T {
        // Same thread as the app's own syncs, so they can't overlap.
        val field = Sync::class.java.getDeclaredField("worker").apply { isAccessible = true }
        return (field.get(sync) as java.util.concurrent.ExecutorService).submit(java.util.concurrent.Callable { block() }).get()
    }

    /** As on another phone: an empty space, with none of what the others know. */
    private fun wipe() { onWorker { context.getSharedPreferences("trekk", 0).edit().remove("trekk.spaces").commit(); Store.open(context, Store.create(context)) } }

    @Test fun b_roundTripAndMerge() {
        val session = logIn()
        wipe()
        val account = store.write { createAccount("Synthetic Android", Provider.RYT, 10_000) }
        val food = store.book().categories.first { it.name == "Food" }
        val now = System.currentTimeMillis()
        val mine = Transaction(newId(), TransactionType.EXPENSE, 1_234, now, account.id, categoryId = food.id, merchant = "Kedai “Ujian” ☕️", note = "n", createdAt = now, updatedAt = now)
        store.write {
            saveTransaction(mine)
            setBudget(food.id, 50_000)
            saveProfile("Synthetic", "cGljdHVyZQ==")
            saveGoal(null, "Synthetic goal", 100_000, 1_000)
            createRecurring(TransactionType.INCOME, 300_000, account.id, null, "Synthetic pay", null, Ledger.today())
            saveSubscription(Subscription(newId(), "Synthetic stream", 1_990, scheduled = Ledger.today(), showsInBills = true, payment = BillPayment.ON_CHECK, accountId = account.id), Ledger.today(), null)
            val provider = payLaterAccountId(PayLaterProvider.SPAYLATER, Ledger.today().plusMonths(1))
            savePurchase(Purchase(accountId = provider, item = "Synthetic phone", purchasedAt = now, originalPriceSen = 90_000, schedule = PayLaterMath.schedule(94_050, 3, Ledger.today().plusMonths(1)), paidFromAccountId = account.id, tracksInBills = true, createdAt = now, updatedAt = now))
        }
        onWorker { sync.accept(session) }
        assertTrue("kept apart until the user says so", store.book().transactions.isEmpty())
        assertNull(kotlinx.coroutines.runBlocking { sync.addGuest() })
        onWorker { sync.sync() }
        assertEquals(0, data.waiting)

        // A fresh phone gets the same back, including the same categories.
        val before = store.book()
        wipe()
        onWorker { sync.accept(logIn()) }
        val after = store.book()
        for (kind in Kinds.all) assertEquals(kind.table, before[kind].values.toSet(), after[kind].values.toSet())
        assertEquals(after.categories.size, after.categories.map { CategoryRules.categoryKey(it.name) }.toSet().size)

        // Delete, then make sure another fresh phone doesn't see it.
        store.write { deleteTransaction(mine.id) }
        onWorker { sync.sync() }
        wipe()
        onWorker { sync.accept(logIn()) }
        assertTrue(store.book().transactions.none { it.id == mine.id })
    }

    /** What the iPhone test run left in the cloud, read here. */
    @Test fun c_readsTheIPhonesData() {
        val expected = JSONObject(arg("balances"))
        wipe()
        onWorker { sync.accept(logIn()) }
        val rows = store.book()
        for (name in expected.keys()) {
            val account = rows.accounts.single { it.name == name }
            assertEquals(name, expected.getLong(name), rows.balances[account.id])
        }
    }

    @Test fun d_anotherLoginGetsItsOwnSpace() {
        arg("email")  // here, because a skip on the worker counts as a failure
        onWorker { sync.accept(logIn()) }
        val mine = store
        store.change { saveGoal(null, "Synthetic ${newId().take(8)}", 100, 0) }
        val waiting = SyncStore(mine).waiting
        runCatching { onWorker { sync.accept(Session("x", "x", Long.MAX_VALUE, newId(), "someone-else@example.com")) } } // the server refuses it
        assertNotSame(mine, store); assertTrue(store.book().transactions.isEmpty())
        assertEquals(waiting, SyncStore(mine).waiting)
        onWorker { sync.accept(logIn()) }
        assertSame(mine, store); assertEquals(0, SyncStore(mine).waiting)
    }

    @Test fun e_vaultEncryptsTheSession() {
        val vault = SessionVault(context)
        val session = Session("access-secret", "refresh-secret", 5, "u", "m")
        val real = vault.loadSession()
        vault.saveSession(session)
        assertEquals(session, vault.loadSession())
        assertFalse(context.getSharedPreferences("session", 0).all.toString().contains("secret"))
        vault.saveSession(real)
    }
}
