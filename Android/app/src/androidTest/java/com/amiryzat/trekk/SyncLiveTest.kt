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

    private fun wipe() { data.eraseForSwitch(); data.restoreStarterCategories() }

    /** A 0.1 database with data in it, opened by this version. */
    @Test fun a_upgradeKeepsEverything() {
        assumeTrue(args.getString("upgrade") != null)
        val rows = store.snapshot()
        assertEquals(2, store.readableDatabase.version)
        assertEquals(args.getString("upgrade"), "${rows.accounts.size},${rows.categories.size},${rows.transactions.size},${rows.apps.size}")
    }

    @Test fun b_roundTripAndMerge() {
        val session = logIn()
        wipe()
        assertNull(store.saveAccount(null, "Synthetic Android", Provider.RYT, 10_000))
        val account = store.snapshot().accounts.single { it.name == "Synthetic Android" }
        val food = store.snapshot().categories.first { it.name == "Food" }
        val now = System.currentTimeMillis()
        val mine = Transaction(newId(), TransactionType.EXPENSE, 1_234, now, account.id, categoryId = food.id, merchant = "Kedai “Ujian” ☕️", note = "n", createdAt = now, updatedAt = now)
        assertNull(store.save(mine))
        onWorker { sync.accept(session) }
        assertEquals(0, data.waiting)

        // A fresh phone gets the same back, including the same categories.
        val before = store.snapshot()
        wipe()
        onWorker { sync.accept(logIn()) }
        val after = store.snapshot()
        assertEquals(before.accounts.filter { it.provider != Provider.PAYLATER }.toSet(), after.accounts.filter { it.provider != Provider.PAYLATER }.toSet())
        assertEquals(before.categories.toSet(), after.categories.toSet())
        assertEquals(before.transactions.map { it.copy(updatedAt = 0) }.toSet(), after.transactions.map { it.copy(updatedAt = 0) }.toSet())
        assertEquals(after.categories.size, after.categories.map { CategoryRules.categoryKey(it.name) }.toSet().size)

        // Delete, then make sure another fresh phone doesn't see it.
        assertNull(store.delete(after.transactions.first { it.id == mine.id }))
        onWorker { sync.sync() }
        wipe()
        onWorker { sync.accept(logIn()) }
        assertTrue(store.snapshot().transactions.none { it.id == mine.id })
    }

    /** What the iPhone test run left in the cloud, read here. */
    @Test fun c_readsTheIPhonesData() {
        val expected = JSONObject(arg("balances"))
        wipe()
        onWorker { sync.accept(logIn()) }
        val rows = store.snapshot()
        for (name in expected.keys()) {
            val account = rows.accounts.single { it.name == name }
            assertEquals(name, expected.getLong(name), Ledger.balanceSen(account, rows.transactions))
        }
        assertTrue("plan and subscription payments are locked", rows.transactions.any { it.locked })
        val locked = rows.transactions.first { it.locked }
        assertNotNull(store.save(locked)); assertNotNull(store.delete(locked))
    }

    @Test fun d_anotherLoginIsHeldBack() {
        onWorker { sync.accept(logIn()) }
        val count = store.snapshot().transactions.size
        val other = Session("x", "x", Long.MAX_VALUE, newId(), "someone-else@example.com")
        onWorker { sync.accept(other) }
        assertEquals(other, sync.state.value.switching)
        assertEquals(count, store.snapshot().transactions.size)
        sync.cancelSwitch()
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
