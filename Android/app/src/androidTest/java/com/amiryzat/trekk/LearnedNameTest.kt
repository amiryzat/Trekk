package com.amiryzat.trekk

import androidx.test.platform.app.InstrumentationRegistry
import com.amiryzat.trekk.domain.*
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

/** The same cases as LearnedNameTests in SmartNameTests.swift, in a real store in memory. Two phones are in StoreTest. All data is synthetic. */
class LearnedNameTest {
    private val shop = "KEDAI SYNTHETIC SDN BHD"
    private val store = Store(InstrumentationRegistry.getInstrumentation().targetContext, null)
    private var clock = 1_800_000_000_000L
    private val account = store.write(1_000) { createAccount("Synthetic Ryt", Provider.RYT, 100_000).also { linkApp("com.test.ryt", "Ryt Bank", it.id) } }

    private fun <T> write(block: Edit.() -> T): T { clock += 3_600_000; return store.write(clock) { block() } }
    /** Through the bank's alert, as on the phone. */
    private fun log(name: String): Transaction { clock += 3_600_000; return store.handle("com.test.ryt", "Synthetic", "RM5.00 paid at $name using your Main Account.", clock, clock)!! }
    private fun row(t: Transaction) = store.book()[Kinds.transactions].getValue(t.id)
    private fun name(t: Transaction) = row(t).merchant
    private fun call(t: Transaction, name: String?) = write { saveTransaction(row(t).copy(merchant = name)) }

    @Test fun aRenameIsUsedForTheNextPayments() {
        val first = log(shop); val second = log(shop); val other = log("KEDAI SYNTHETIC PLT")
        assertEquals("Kedai Synthetic" to shop, first.merchant to first.extra.detected)
        assertEquals("Logged RM 5.00" to "Kedai Synthetic · Synthetic Ryt", Notices.text(store.book(), first))
        call(first, "Uncle")
        assertEquals(listOf("Uncle", "Uncle", "Kedai Synthetic"), listOf(first, second, other).map(::name))
        val third = log("Kedai Synthetic (M) Sdn Bhd")
        assertEquals("Uncle" to "Kedai Synthetic (M) Sdn Bhd", third.merchant to third.extra.detected)

        // Another name takes its place, also on the row that taught the first.
        call(third, "Corner shop")
        assertEquals(List(3) { "Corner shop" }, listOf(first, second, third).map(::name))
        assertEquals("Corner shop", store.book().learnedNames.single().name)

        // Reset: only rows the user named keep it.
        write { forgetLearnedNames(book.learnedNames.map { it.id }) }
        assertEquals(listOf("Corner shop", "Kedai Synthetic", "Corner shop"), listOf(first, second, third).map(::name))
        assertEquals("Kedai Synthetic", log(shop).merchant)
    }

    @Test fun theOriginalAndTheBuiltInNameCanBeChosen() {
        val row = log(shop)
        call(row, shop)
        assertEquals(shop, log(shop).merchant)
        call(row, "Kedai Synthetic")
        assertEquals(emptyList<Any>(), store.book().learnedNames)
        assertEquals("Kedai Synthetic", log(shop).merchant)
        // Without a name it stays without, and teaches nothing.
        call(row, null)
        write { tidyNames() }
        assertNull(name(row))
        assertEquals(emptyList<Any>(), store.book().learnedNames)
    }

    @Test fun fromTheListOfLearnedNames() {
        val taught = log(shop); val follows = log(shop)
        call(taught, "Uncle")
        write { changeLearnedName(book.learnedNames.single(), "Aunty") }
        assertEquals("Aunty" to "Aunty", name(taught) to name(follows))
        assertThrows(Problem::class.java) { write { changeLearnedName(book.learnedNames.single(), " ") } }
        write { changeLearnedName(book.learnedNames.single(), "Kedai Synthetic") }
        assertEquals(emptyList<Any>(), store.book().learnedNames)
        assertEquals("Kedai Synthetic", name(follows))
    }

    @Test fun typedNamesAreNeverTouched() {
        val typed = Transaction(newId(), TransactionType.EXPENSE, 500, clock, account.id, merchant = shop, createdAt = clock, updatedAt = clock)
        write { saveTransaction(typed) }
        write { tidyNames() }
        assertEquals(shop to TransactionExtra(), row(typed).let { it.merchant to it.extra })
        call(typed, "KEDAI LAIN")
        write { tidyNames() }
        assertEquals("KEDAI LAIN", name(typed))
        assertEquals(emptyList<Any>(), store.book().learnedNames)
    }

    /** Rows from before Trekk kept the detected name. */
    @Test fun olderRowsAreTidiedAndNothingElseChanges() {
        fun old(name: String, edited: Boolean, source: Source = Source.NOTIFICATION): Transaction {
            clock += 3_600_000
            return Transaction(newId(), TransactionType.EXPENSE, 1234, clock, account.id, categoryId = store.book().categories[0].id, merchant = name, note = "Note", source = source,
                method = PaymentMethod.CARD, createdAt = clock, updatedAt = if (edited) clock + 60_000 else clock, loggedBy = "phone").also { t -> write { put(Kinds.transactions, t) } }
        }
        val rows = listOf(old("Kedai synthetic", false), old("RESTORAN UJIAN", true), old("Lunch with K", true), old("Kedai synthetic", true), old("TYPED NAME", true, Source.MANUAL))
        val before = store.book()
        write { tidyNames() }
        assertEquals(listOf("Kedai Synthetic", "Restoran Ujian", "Lunch with K", "Kedai Synthetic", "TYPED NAME"), rows.map(::name))
        assertEquals(before.transactions, store.book().transactions.map { it.copy(merchant = before[Kinds.transactions].getValue(it.id).merchant, extra = TransactionExtra()) })
        assertEquals(before.balances, store.book().balances)
        val tidied = store.book()
        write { tidyNames() }
        assertEquals(tidied.transactions, store.book().transactions)
        // Found under both names.
        for (query in listOf("ujian", "RESTORAN UJIAN")) assertEquals(1, Ledger.filter(store.book().transactions, query, null, listOf(account), emptyList()).size)
        // A capital name the user gives such a row stays.
        call(rows[2], "LUNCH BOX")
        write { tidyNames() }
        assertEquals("LUNCH BOX", name(rows[2]))
    }

    @Test fun anExportedFileIsNotImportedTwice() {
        val row = log(shop)
        val asBefore = store.book().exportCsv().replace("Kedai Synthetic", "KEDAI SYNTHETIC")
        call(row, "Uncle")
        val file = store.book().exportCsv()
        assertEquals(listOf(0, 0, 1), listOf(file, asBefore, file.replace("Uncle", "")).map { store.book().previewCsv(WalletCsv.parse(it)).rows.size })
    }

    @Test fun peopleWithTheSameShortNameStayTwo() {
        val rows = listOf(log("HARIZ DANIAL BIN KAMARUL"), log("HARIZ DANIAL BIN OSMAN"))
        assertEquals(listOf("Hariz Danial", "Hariz Danial"), rows.map { it.merchant })
        assertNotEquals(rows[0].shop!!.first, rows[1].shop!!.first)
        call(rows[0], "Hariz (work)")
        assertEquals("Hariz Danial", name(rows[1]))
        // All branches of a chain are one shop.
        assertEquals(log("KFC TAPAH").shop!!.first, log("KFC IPOH").shop!!.first)
    }

    /** As the iPhone writes them. */
    @Test fun theNamesAreStoredAsOnTheIPhone() {
        val row = log(shop)
        call(row, "Uncle")
        val extra = Kinds.transactions.encode(row(row)).getJSONObject("extra")
        assertEquals(shop to true, extra.getString("detected") to extra.getBoolean("renamed"))
        val item = store.book()[Kinds.items].values.single()
        val data = JSONObject(item.data)
        assertEquals(listOf("name", LearnedName.id(shop).uppercase(), shop, "Uncle"), listOf(item.kind, data.getString("id"), data.getString("original"), data.getString("name")))
    }
}
