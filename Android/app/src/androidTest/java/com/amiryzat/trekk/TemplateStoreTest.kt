package com.amiryzat.trekk

import androidx.test.platform.app.InstrumentationRegistry
import com.amiryzat.trekk.domain.*
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

/** Subcategories and templates in a store of their own. Synthetic data, as in the iPhone's TemplateTests. */
class TemplateStoreTest {
    private val store = Store(InstrumentationRegistry.getInstrumentation().targetContext, null)

    @Test fun subcategoriesFollowTheirRows() {
        val account = store.write { createAccount("Synthetic", Provider.CASH) }.id
        store.write { saveCategory(null, "Synthetic car", "tag", 1, CategoryExtra(listOf("Petrol", "Toll"), true)); saveCategory(null, "Synthetic travel", "tag", 1, CategoryExtra(listOf("Toll", "Hotel"))) }
        val old = store.book().categories.first { it.name == "Synthetic car" }.id
        val new = store.book().categories.first { it.name == "Synthetic travel" }.id
        fun row(id: String, category: String) = store.write { saveTransaction(Transaction(id, TransactionType.EXPENSE, 100, now, account, categoryId = category, createdAt = now, updatedAt = now,
            extra = TransactionExtra(true, "Petrol", splitId = old, items = listOf(ReceiptLine("Synthetic", 100))))) }
        val mine = newId(); val other = newId()
        row(mine, old); row(other, new)
        store.write { saveItem(TemplateType, Template(newId(), "Synthetic", TransactionType.EXPENSE, categoryId = old, detail = "Petrol")) }
        fun extra(id: String) = store.book()[Kinds.transactions][id]!!.extra

        store.write { val car = book.category(old)!!; saveCategory(old, "Synthetic car", "tag", 1, car.extra.keep(car.subcategories(car.choices.map { SubcategoryLine(it.id, if (it.name == "Petrol") "Fuel" else it.name) }))) }
        val petrol = Subcategory.id("petrol", old)
        assertEquals("only the name changes", TransactionExtra(true, "Fuel", splitId = old, items = listOf(ReceiptLine("Synthetic", 100)), subcategoryId = petrol), extra(mine))
        assertEquals("Petrol", extra(other).detail)
        assertEquals("Fuel", store.book().items(TemplateType).single().detail)

        store.write { deleteCategory(old, true, new) }
        assertEquals(listOf("Toll", "Hotel", "Fuel"), store.book().category(new)!!.let { target -> assertEquals(petrol, target.subcategory(extra(mine))!!.id); target.choices.map { it.name } })
        assertEquals("Fuel", extra(mine).detail)
        assertEquals(new, store.book().items(TemplateType).single().categoryId)

        store.write { deleteCategory(new, true, null) }
        assertEquals(TransactionExtra(true, null, splitId = old, items = listOf(ReceiptLine("Synthetic", 100))), extra(mine))
    }

    /** The same text is in the iPhone's test. */
    @Test fun templateJson() {
        val id = "11111111-2222-4333-8444-55555555aaaa"
        val template = Template(id, "Synthetic", TransactionType.EXPENSE, 1_250, id, categoryId = id, detail = "Fuel", merchant = "Synthetic shop", method = PaymentMethod.BANK_TRANSFER)
        val wire = """{"accountID":"11111111-2222-4333-8444-55555555AAAA","amountSen":1250,"categoryID":"11111111-2222-4333-8444-55555555AAAA","detail":"Fuel","id":"11111111-2222-4333-8444-55555555AAAA","merchant":"Synthetic shop","name":"Synthetic","paymentMethod":"bankTransfer","type":"expense"}"""
        store.write { saveItem(TemplateType, template) }
        val saved = JSONObject(store.book()[Kinds.items][id]!!.data)
        val expected = JSONObject(wire)
        assertEquals(expected.keys().asSequence().toSet(), saved.keys().asSequence().toSet())
        for (key in expected.keys()) assertEquals(key, expected[key].toString(), saved[key].toString())
        assertEquals(template, TemplateType.read(expected, id))
    }

    /** The same text is in the iPhone's TransactionFilterTests. */
    @Test fun filterJson() {
        val id = "11111111-2222-4333-8444-555555550000"
        fun other(end: String) = "11111111-2222-4333-8444-55555555$end"
        val wire = """{"accountIDs":["11111111-2222-4333-8444-55555555AAAA"],"categoryIDs":["11111111-2222-4333-8444-55555555BBBB","11111111-2222-4333-8444-55555555CCCC"],"id":"11111111-2222-4333-8444-555555550000","maxSen":5000,"minSen":1000,"name":"Synthetic","noCategory":true,"period":"lastMonth","query":"kopi","sort":"highest","types":["expense","refund"]}"""
        val filter = TransactionFilter(id, "Synthetic", "kopi", setOf(TransactionType.REFUND, TransactionType.EXPENSE), setOf(other("cccc"), other("bbbb")), true, setOf(other("aaaa")), 1_000, 5_000,
            DatePeriod.LAST_MONTH, sort = TransactionSort.HIGHEST)
        store.write { saveItem(FilterType, filter) }
        val saved = JSONObject(store.book()[Kinds.items][id]!!.data)
        val expected = JSONObject(wire)
        assertEquals(expected.keys().asSequence().toSet(), saved.keys().asSequence().toSet())
        for (key in expected.keys()) assertEquals(key, expected[key].toString(), saved[key].toString())
        assertEquals(filter, FilterType.read(expected, id))
        // Saved by iPhone build 90 or Android 0.9.14 or older.
        val old = JSONObject("""{"accountID":"11111111-2222-4333-8444-55555555AAAA","categoryID":"11111111-2222-4333-8444-55555555BBBB","from":819820800,"id":"11111111-2222-4333-8444-555555550000","name":"Old","to":819820800,"type":"expense"}""")
        val day = java.time.LocalDate.of(2026, 12, 25)
        assertEquals(TransactionFilter(id, "Old", null, setOf(TransactionType.EXPENSE), setOf(other("bbbb")), accountIds = setOf(other("aaaa")), from = day, to = day), FilterType.read(old, id))
        // The periods of Statistics keep their names on both phones.
        for ((period, wire) in listOf(DatePeriod.TODAY to "today", DatePeriod.LAST_12_WEEKS to "last12Weeks")) assertEquals(period, FilterType.read(JSONObject().apply { FilterType.write(this, TransactionFilter(id, period = period)); assertEquals(wire, getString("period")) }, id).period)
        // Something a later version adds must not lose the whole filter.
        val later = FilterType.read(JSONObject("""{"name":"Later","period":"nextCentury","sort":"random","types":["expense","barter"]}"""), id)
        assertEquals(TransactionFilter(id, "Later", types = setOf(TransactionType.EXPENSE)), later)
    }
}
