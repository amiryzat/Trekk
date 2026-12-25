package com.amiryzat.trekk

import android.database.sqlite.SQLiteDatabase
import com.amiryzat.trekk.domain.*
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

/** Everybody's data is kept apart on one phone, and nothing is lost or mixed by signing in, out or switching. */
class SpacesTest : PretendPhone() {
    private val a by lazy { server.add("a@example.com", password, "person_a") }
    private val b by lazy { server.add("b@example.com", password, "person_b") }
    private fun sent(user: PretendServer.User) = user.tables["transactions"].orEmpty().values.map { it.getLong("amount_sen") }.sorted()
    private fun both() { a; b }

    @Test fun twoPeopleOnOnePhoneSeeOnlyTheirOwn() {
        both(); logIn("a@example.com")
        spend(1); val account = store.book().accounts.single().id
        store.write { linkApp("com.test", "Test", account); put(Kinds.settings, MoneySetting(MoneySetting.id(MoneySetting.buffer), MoneySetting.buffer, 700, now)) }
        store.settings.edit().putString("trekk.loanFormDraft.new", "synthetic").commit()
        // Without a connection: signed out all the same, and the change waits.
        server.offline = true; spend(2); signOut()
        assertTrue(state.signedOut && state.needsSignIn); assertNull(state.error); val waiting = state.unsaved; assertTrue(waiting > 0)
        server.offline = false
        val mine = store.id

        assertEquals("b@example.com", logIn("b@example.com").email)
        assertNotEquals(mine, store.id); assertEquals("person_b", shown)
        assertTrue(store.book().run { accounts.isEmpty() && apps.isEmpty() && transactions.isEmpty() && this[Kinds.settings].isEmpty() })
        assertFalse(store.settings.contains("trekk.loanFormDraft.new")); sync.now(); settle(); assertEquals(0, data.waiting); assertNull("a login isn't a guest", state.guest)
        spend(5); sync.now(); settle(); signOut()

        // After a restart these two values decide what opens, and the change that waits is in its own file.
        assertEquals(store.id, prefs.getString("trekk.space", null)); assertEquals(listOf(store.id, mine), prefs.getString("trekk.spaces", null)!!.split(',').take(2))
        val file = if (mine.isEmpty()) "trekk.db" else "trekk.$mine.db"
        SQLiteDatabase.openDatabase(context.getDatabasePath(file).path, null, SQLiteDatabase.OPEN_READWRITE).use { db -> assertEquals(waiting, db.all("SELECT 1 AS x FROM outbox") { true }.size) }

        logIn("a@example.com")
        assertEquals(mine, store.id); assertEquals(listOf(1L, 2L), amounts); assertEquals(0, data.waiting)
        assertEquals(listOf("com.test" to account), store.book().apps.map { it.packageName to it.accountId }); assertEquals("synthetic", store.settings.getString("trekk.loanFormDraft.new", null))
        assertEquals(700L, store.book()[Kinds.settings].values.single().sen)
        assertEquals(listOf(1L, 2L), sent(a)); assertEquals(listOf(5L), sent(b))
        assertEquals("one phone, whoever uses it", 1, Store.all(context).map { it.readableDatabase.meta("device") }.toSet().size)
    }

    @Test fun aPassThatIsStillRunningStaysWithItsOwner() {
        both(); logIn("a@example.com"); spend(1); sync.now(); settle()
        val other = store
        a.tables.getValue("transactions").values.single().let { row -> val id = newId(); a.tables.getValue("transactions")[id] = JSONObject(row.toString()).put("id", id).put("amount_sen", 77) }
        server.held = "rest/v1/transactions"; sync.now()
        val leaving = Thread { kotlinx.coroutines.runBlocking { sync.signOut() } }.apply { start() }
        Thread.sleep(200); sync.logIn("b@example.com", password); Thread.sleep(200)
        server.held = null; leaving.join(); settle()
        assertEquals("b@example.com", state.email); assertNull(state.error); assertNotSame(other, store)
        assertTrue(amounts.isEmpty()); assertEquals(listOf(1L, 77L), other.book().transactions.mapNotNull { it.amountSen }.sorted())
    }

    @Test fun anExpiredTokenNeverSendsOnePersonsRowsAsAnother() {
        both(); logIn("a@example.com"); spend(1)
        server.expireTokens(); signOut(); assertEquals("refreshed as the same person", listOf(1L), sent(a))
        logIn("a@example.com"); server.expireTokens(); server.next["auth/v1/token"] = 503 to ""; spend(2); signOut()
        server.expireTokens(); logIn("b@example.com"); spend(5); sync.now(); settle()
        assertEquals(listOf(5L), sent(b)); assertEquals(listOf(1L), sent(a))
        // The login is gone for good: Trekk stays open, asks nothing, and nobody else is signed out by it.
        server.users -= b; server.expireTokens(); sync.now(); settle()
        assertNull(state.email); assertTrue(state.linked); assertFalse(state.needsSignIn); assertEquals(listOf(5L), amounts)
    }

    @Test fun anAccountMadeAgainTakesTheOpenDataOnly() {
        both(); logIn("a@example.com"); spend(1); sync.now(); settle()
        server.users -= a; server.expireTokens(); sync.now(); settle(); assertNull(state.email)
        val again = server.add("a@example.com", password, "a_again")
        logIn("a@example.com"); assertEquals(listOf(1L), sent(again)); assertEquals(again.id, data.userId)
        signOut(); server.users -= again
        val later = server.add("a@example.com", password, "a_later")
        logIn("a@example.com"); assertTrue("signed out, so it may be anyone", amounts.isEmpty()); assertTrue(sent(later).isEmpty())
    }

    @Test fun whatWasRecordedBeforeIsCopiedOnceAndOnlyWhenAsked() {
        both()
        spend(1); val guest = store; val account = guest.book().accounts.single().id
        guest.write {
            put(Kinds.transactions, Transaction(newId(), TransactionType.EXPENSE, 2, now, account, merchant = "Synthetic alert", source = Source.NOTIFICATION, rawText = "synthetic alert", createdAt = now, updatedAt = now))
            linkApp("com.test", "Test", account)
            for ((name, sen) in listOf(MoneySetting.buffer to 100L, MoneySetting.essential to 200L)) put(Kinds.settings, MoneySetting(MoneySetting.id(name), name, sen, now))
            saveProfile("guest_name", null)
        }
        logIn("a@example.com")
        assertEquals(Sync.Guest(guest.id, 2), state.guest); assertTrue(state.offering); assertNotSame(guest, store); assertTrue(amounts.isEmpty()); assertTrue(sent(a).isEmpty())
        assertTrue("not before the question is answered", store.book().categories.isEmpty()); assertTrue(a.tables["categories"].isNullOrEmpty())
        sync.keepSeparate(); assertFalse(state.offering); sync.now(); settle(); assertEquals("still offered in Backup & Sync", 2, state.guest?.payments); assertTrue(sent(a).isEmpty())
        assertEquals(CategoryRules.defaultCategories.size, store.book().categories.size)

        store.write { put(Kinds.settings, MoneySetting(MoneySetting.id(MoneySetting.buffer), MoneySetting.buffer, 900, now)) }
        val before = guest.book()
        // Saving fails halfway: nothing changed on either side.
        store.writableDatabase.execSQL("CREATE TRIGGER fail BEFORE INSERT ON records WHEN NEW.tbl='transactions' BEGIN SELECT RAISE(ABORT, 'full'); END")
        assertEquals("That didn't work. Your data is still on this phone.", run { sync.addGuest() })
        assertTrue(store.book().accounts.isEmpty() && amounts.isEmpty()); assertEquals(before.transactions, guest.book().transactions); assertEquals(before.accounts, guest.book().accounts)
        store.writableDatabase.execSQL("DROP TRIGGER fail")

        assertNull(run { sync.addGuest() }); sync.now(); settle()
        assertEquals(listOf(1L, 2L), amounts); assertEquals(listOf(1L, 2L), sent(a)); assertEquals(account, store.book().accounts.single().id)
        assertEquals(store.readableDatabase.meta("device"), store.book().transactions.single { it.source == Source.NOTIFICATION }.loggedBy)
        assertEquals(setOf(900L, 200L), store.book()[Kinds.settings].values.map { it.sen }.toSet()); assertEquals("person_a", shown); assertEquals("com.test", store.book().apps.single().packageName)
        assertEquals(CategoryRules.defaultCategories.size, store.book().categories.size)
        assertNull(state.guest); assertTrue(guest.book().run { transactions.isEmpty() && accounts.isEmpty() && apps.isEmpty() }); assertNull("nothing left to add", run { sync.addGuest() }); assertEquals(2, amounts.size)

        // Without an account again: the same space, now empty, and none of the account's data.
        signOut(); asGuest(); assertSame(guest, store); assertTrue(amounts.isEmpty()); assertFalse(state.needsSignIn)
    }

    /** "Continue, sync later": what is added before the account's data came must not get lost. */
    @Test fun whatIsAddedBeforeTheFirstSyncStays() {
        both(); logIn("a@example.com"); val theirs = store.book().categories.associate { it.name to it.id }
        store.write { deleteCategory(theirs.getValue("Transport")) }; sync.now(); settle(); run { sync.saveUsername("person_a") }; sync.now(); settle()
        newPhone(); run { sync.saveUsername("typed_here") }
        server.broken = "rest/v1/items"; logIn("a@example.com"); assertNotNull(state.error)
        val food = store.book().categories.first { it.name == "Food" }
        store.write { put(Kinds.categories, Category(newId(), "Made here", now)) }
        val account = store.write { createAccount("Synthetic", Provider.RYT, 0) }
        store.write { saveTransaction(Transaction(newId(), TransactionType.EXPENSE, 9, now, account.id, categoryId = food.id, createdAt = now, updatedAt = now)) }
        server.broken = null; sync.now(); settle(); assertNull(state.error)
        val book = store.book(); val names = book.categories.map { it.name }
        assertTrue("Made here" in names); assertFalse("the account deleted it", "Transport" in names); assertEquals(names.distinct(), names)
        assertEquals("Food", book.category(book.transactions.single().categoryId)?.name); assertEquals("person_a", shown); assertEquals(0, data.waiting)
    }

    @Test fun aDeletedStarterCategoryStaysDeleted() {
        both(); spend(1); val guest = store
        val gone = guest.book().categories.first(); guest.write { deleteCategory(gone.id) }; guest.write { saveProfile("guest_name", null) }
        logIn("a@example.com"); assertNull(run { sync.addGuest() }); sync.now(); settle()
        assertEquals(guestNames(gone), store.book().categories.map { it.name }.toSet()); assertEquals("the account's own name counts", "person_a", shown)
    }
    private fun guestNames(without: Category) = CategoryRules.defaultCategories.toSet() - without.name

    @Test fun anAlertsTextGoesUpOnlyWhileItWaits() {
        both(); logIn("a@example.com"); spend(1)
        val account = store.book().accounts.single().id
        store.write {
            put(Kinds.transactions, Transaction("read", TransactionType.EXPENSE, 2, now, account, source = Source.NOTIFICATION, rawText = "synthetic read", createdAt = now, updatedAt = now))
            put(Kinds.transactions, Transaction("unread", null, null, now, account, source = Source.NOTIFICATION, status = Status.NEEDS_REVIEW, rawText = "synthetic unread", reviewReason = "Unrecognised", createdAt = now, updatedAt = now))
        }
        sync.now(); settle()
        val rows = a.tables.getValue("transactions")
        assertTrue(rows.getValue("read").isNull("raw_notification_text")); assertEquals("synthetic unread", rows.getValue("unread").getString("raw_notification_text"))
        sync.now(); settle() // the pretend server sends every row again
        assertEquals("synthetic read", store.book()[Kinds.transactions].getValue("read").rawText)
        rows["read"] = JSONObject(rows.getValue("read").toString()).put("merchant", "Changed elsewhere").put("edited_at", time(System.currentTimeMillis() + 1000)); sync.now(); settle()
        store.book()[Kinds.transactions].getValue("read").let { assertEquals("Changed elsewhere" to "synthetic read", it.merchant to it.rawText) }
    }

    /** Until 0.9.20 one file served everybody. */
    @Test fun linksSetAsideByAnOlderVersionComeBack() {
        both(); logIn("a@example.com"); spend(1); sync.now(); settle(); val account = store.book().accounts.single().id; signOut()
        onWorker { Store.all(context).first { it !== store || Store.all(context).size == 1 }.writableDatabase.setMeta("apps.${a.id}", """[{"package":"com.old","label":"Old","account":"$account"}]""") }
        logIn("a@example.com"); assertEquals(listOf("com.old" to account), store.book().apps.map { it.packageName to it.accountId })
    }

    @Test fun deletingTheAccountLeavesTheDataAsAGuests() {
        both(); logIn("a@example.com"); spend(1); sync.now(); settle()
        sync.deleteAccount(); settle()
        assertNull(state.email); assertFalse(state.linked || state.needsSignIn); assertTrue(state.asGuest); assertEquals(listOf(1L), amounts)
        logIn("b@example.com"); assertTrue(state.offering); assertEquals(1, state.guest?.payments); assertTrue(sent(b).isEmpty())
    }
}
