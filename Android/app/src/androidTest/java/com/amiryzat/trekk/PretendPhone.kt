package com.amiryzat.trekk

import android.content.Context
import android.net.Uri
import androidx.test.platform.app.InstrumentationRegistry
import com.amiryzat.trekk.domain.*
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Before

/** Emulator only: replaces the app's data. The app on a new phone, with [PretendServer] instead of the real one. All data is synthetic. */
open class PretendPhone {
    val context: Context = InstrumentationRegistry.getInstrumentation().targetContext
    val server = PretendServer
    val sync = Sync.get(context)
    val prefs = context.getSharedPreferences("trekk", Context.MODE_PRIVATE)!!
    val store get() = Store.get(context)
    val data get() = SyncStore(store)
    val state get() = sync.state.value
    val shown get() = store.book().profile?.username
    val amounts get() = store.book().transactions.mapNotNull { it.amountSen }.sorted()
    val password = "synthetic words only"

    fun <T> onWorker(block: () -> T): T {
        val field = Sync::class.java.getDeclaredField("worker").apply { isAccessible = true }
        return (field.get(sync) as java.util.concurrent.ExecutorService).submit(java.util.concurrent.Callable { block() }).get()
    }
    /** Twice: what was given to the worker may have given it more. */
    fun settle(): Sync.State { repeat(2) { onWorker {} }; return state }
    fun <T> run(block: suspend () -> T): T = runBlocking { block() }.also { settle() }
    fun send(email: String, recovering: Boolean = false) = run { sync.sendCode(email, recovering) }
    fun verify(email: String, code: String = PretendServer.code, recovering: Boolean = false) = run { sync.verify(code, email, recovering) }
    fun logIn(name: String): Sync.State { sync.logIn(name, password); return settle() }
    fun signOut() = run { sync.signOut() }

    /** Nobody was ever here. The app itself never erases anything, so the tests do. */
    fun newPhone() {
        signOut(); sync.dropUnfinished(); sync.closeReset(); sync.forgetCode()
        onWorker {
            for (space in Store.all(context)) {
                space.change { eraseEverything(); db.delete("meta", "key<>'device'", null); for (name in CategoryRules.defaultCategories) put(Kinds.categories, CategoryRules.starter(name, now)) }
                if (space.id.isNotEmpty()) space.settings.edit().clear().commit()
            }
            Store.open(context, Store.space(context, ""))
            prefs.edit().remove("trekk.spaces").remove("trekk.space").remove("trekk.signedOut").remove("trekk.verify.sent").commit()
            sync.state.value = Sync.State(options = state.options, passwords = state.passwords)
        }
    }
    /** The server doesn't know this login any more. Trekk stays open. */
    fun expire(user: PretendServer.User) { server.users -= user; server.expireTokens(); sync.now(); settle() }
    fun spend(sen: Long, at: Store = store) = at.write {
        val now = System.currentTimeMillis()
        val account = book.accounts.firstOrNull() ?: createAccount("Synthetic", Provider.RYT, 10_000)
        saveTransaction(Transaction(newId(), TransactionType.EXPENSE, sen, now, account.id, merchant = "Synthetic $sen", createdAt = now, updatedAt = now))
    }
    /** What the browser or the link in an email comes back with. */
    fun comeBack(answer: String) { sync.finishLogin(Uri.parse("${Cloud.redirect}$answer")); settle() }

    @Before fun pretend() { server.start(); newPhone(); sync.checkOptions(); settle() }
    @After fun stop() {
        server.offline = false; server.held = null
        newPhone(); server.on = false
        // The emulator must not keep the pretended answer for the next start.
        prefs.edit().remove("trekk.login.emailCodes").remove("trekk.login.linking").remove("trekk.login.apple").commit()
    }
}
