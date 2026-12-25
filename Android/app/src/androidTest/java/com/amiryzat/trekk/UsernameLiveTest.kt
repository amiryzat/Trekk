package com.amiryzat.trekk

import androidx.test.platform.app.InstrumentationRegistry
import com.amiryzat.trekk.domain.Provider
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
    private fun freshPhone() { sync.logOut(); settle(); data.eraseForSwitch(); data.restoreStarterCategories() }
    private fun signUp(name: String): Sync.State { sync.signUp(name, password); return settle().also { if (it.email != null) made += name } }
    private fun logIn(name: String, with: String = password): Sync.State { sync.logIn(name, with); return settle() }

    @After fun deleteAccounts() {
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

        // Someone else's login on this phone still has to be confirmed.
        sync.logOut(); settle()
        assertNotNull(logIn(b).switching); assertEquals(a, shown)
        sync.cancelSwitch()

        // A deleted account gives its name back.
        assertEquals("", logIn(a).email)
        sync.deleteAccount(); settle(); made -= a
        freshPhone()
        assertEquals("", signUp(a).email)
    }
}
