package com.amiryzat.trekk

import androidx.test.platform.app.InstrumentationRegistry
import com.amiryzat.trekk.domain.*
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.*
import org.junit.Assume.assumeTrue
import org.junit.Test

/**
 * Emulator only: replaces the app's data. Runs with `-e usernames yes`, because it makes accounts on the live project
 * (and deletes them): the same rules as UsernameTests on the iPhone, with the real server. Synthetic names only.
 */
class UsernameLiveTest {
    private val context = InstrumentationRegistry.getInstrumentation().targetContext
    private val store get() = Store.get(context)
    private val data get() = SyncStore(store)
    private val sync = Sync.get(context)
    private val stamp = java.lang.Long.toString(System.currentTimeMillis(), 36)
    private val password = "synthetic-$stamp"
    private val made = mutableListOf<String>()
    private val shown get() = store.book().profile?.username

    /** Waits for what the worker was given, so the test sees the result. */
    private fun settle(): Sync.State {
        val field = Sync::class.java.getDeclaredField("worker").apply { isAccessible = true }
        (field.get(sync) as java.util.concurrent.ExecutorService).submit {}.get()
        return sync.state.value
    }
    private fun save(name: String) = runBlocking { sync.saveUsername(name) }
    private fun signOut(anyway: Boolean = true) = runBlocking { sync.signOut(anyway) }
    private fun freshPhone() { signOut(); sync.startWithoutAccount {}; settle() }
    private fun signUp(name: String): Sync.State { sync.signUp(name, password); return settle().also { if (it.email != null) made += name } }
    private fun logIn(name: String, with: String = password): Sync.State { sync.logIn(name, with); return settle() }

    private fun offline(on: Boolean) {
        InstrumentationRegistry.getInstrumentation().uiAutomation.executeShellCommand("cmd connectivity airplane-mode ${if (on) "enable" else "disable"}").close()
        for (i in 1..60) { if (runCatching { sync.cloud.isOn("email") }.isFailure == on) return; Thread.sleep(500) }
        fail("The emulator's connection didn't change")
    }
    private fun spend(sen: Long) = store.write {
        val now = System.currentTimeMillis()
        val account = book.accounts.firstOrNull() ?: createAccount("Synthetic", Provider.RYT, 10_000)
        saveTransaction(Transaction(newId(), TransactionType.EXPENSE, sen, now, account.id, merchant = "Synthetic $sen", createdAt = now, updatedAt = now))
    }
    private val amounts get() = store.book().transactions.map { it.amountSen ?: 0 }.sorted()

    @After fun deleteAccounts() {
        offline(false)
        for (name in made) { freshPhone(); if (logIn(name).email != null) { sync.deleteAccount(); settle() } }
        freshPhone()
    }

    @Test fun oneNamePerPersonFromSignUpToDeletion() {
        assumeTrue("needs -e usernames yes", InstrumentationRegistry.getArguments().getString("usernames") == "yes")
        val a = "zz_a.$stamp"; val b = "zz_b.$stamp"; val c = "zz_c.$stamp"
        freshPhone()

        // Signing up on a phone with data and another name: the new account's name is the one that counts.
        assertNull(save("typed_before"))
        store.write { createAccount("Synthetic", Provider.RYT, 10_000) }
        var state = signUp(a)
        assertEquals(null, state.error)
        assertEquals("", state.email); assertEquals("Signed in with your username", state.account)
        assertNull(state.asking); assertEquals(a, shown)

        // A name can change, and frees the old one. It can't be removed while logged in.
        assertNull(save(c)); assertEquals(c, shown)
        assertNotNull(save("")); assertNotNull(save("has space")); assertEquals(c, shown)
        assertNull(save(a))
        sync.now(); settle()

        // The second person can't have it, whatever the capitals, and stays logged out.
        freshPhone()
        state = signUp(a.uppercase())
        assertNull(state.email); assertEquals("That username is taken. Choose another one.", state.error)

        // Typed on a phone before an account: reserved at sign-up if free. Here the account has its own.
        state = signUp(b)
        assertEquals(b, shown)
        assertEquals("That username is taken. Choose another one.", save(a.uppercase())); assertEquals(b, shown)

        // Another phone of the first person gets their data and name back.
        freshPhone()
        assertNull(logIn(a, "wrong-$stamp").email)
        assertEquals("Wrong username, email or password. No password yet? Use Google.", sync.state.value.error)
        state = logIn(" ${a.uppercase()} ")
        assertEquals("", state.email); assertEquals(a, shown)
        assertEquals(listOf("Synthetic"), store.book().accounts.map { it.name })

        // Someone else's login is held back while a change would be lost.
        offline(true)
        val account = store.write { linkApp("com.synthetic.bank", "Synthetic", book.accounts.single().id); book.accounts.single().id }
        spend(5)
        assertEquals(0, signOut(anyway = true))
        offline(false)
        assertNotNull(logIn(b).switching); assertEquals(a, shown); assertEquals(listOf(5L), amounts)
        sync.cancelSwitch()

        // With everything backed up it just opens, with nothing of the first person's. Their bank app link comes back with them.
        assertEquals("", logIn(a).email); assertEquals(0, signOut(anyway = false))
        state = logIn(b)
        assertNull(state.switching); assertEquals("", state.email); assertEquals(b, shown)
        assertTrue(store.book().accounts.isEmpty() && store.book().apps.isEmpty() && amounts.isEmpty())
        assertEquals(0, signOut(anyway = false))
        assertNull(logIn(a).switching); assertEquals(a, shown); assertEquals(listOf(5L), amounts)
        assertEquals(listOf(account), store.book().apps.map { it.accountId })
        assertEquals(0, signOut(anyway = false))

        // A deleted account gives its name back.
        assertEquals("", logIn(a).email)
        sync.deleteAccount(); settle(); made -= a
        freshPhone()
        assertEquals("", signUp(a).email)
    }

    /** The same rules as SignOutTests on the iPhone. */
    @Test fun signingOutLosesNothing() {
        assumeTrue("needs -e usernames yes", InstrumentationRegistry.getArguments().getString("usernames") == "yes")
        val name = "zz_o.$stamp"
        freshPhone()
        assertEquals("", signUp(name).email)
        for (sen in 1L..20L) spend(sen)

        // Backed up first. The data stays on the phone, behind the login page.
        assertEquals(0, signOut(anyway = false))
        var state = sync.state.value
        assertTrue(state.signedOut && state.email == null && state.lastSynced == null && Sync.isSignedOut(context))
        assertEquals(0, data.waiting); assertEquals((1L..20L).toList(), amounts)
        assertNull(SessionVault(context).loadSession())

        // A payment logged while signed out waits, and nothing is sent.
        spend(21); sync.now(); settle()
        assertTrue(data.waiting > 0)
        state = logIn(name)
        assertTrue(!state.signedOut && !Sync.isSignedOut(context) && state.lastSynced != null)
        assertEquals(0, data.waiting)

        // Without a connection nobody is signed out unless they insist, and then the change still waits.
        offline(true)
        spend(22)
        val waiting = data.waiting
        assertEquals(waiting, signOut(anyway = false))
        assertTrue(sync.state.value.email != null && !sync.state.value.signedOut)
        assertEquals(0, signOut(anyway = true))
        assertTrue(sync.state.value.signedOut && data.waiting == waiting && sync.state.value.unsaved == waiting)
        offline(false)
        assertEquals("", logIn(name).email); assertEquals(0, data.waiting)

        // Removed from this phone, then back from the account: every payment.
        signOut(anyway = false)
        sync.startWithoutAccount {}; settle()
        assertTrue(!Sync.isSignedOut(context) && store.book().transactions.isEmpty() && data.userId == null)
        logIn(name)
        assertEquals((1L..22L).toList(), amounts); assertEquals(name, shown)
    }
}
