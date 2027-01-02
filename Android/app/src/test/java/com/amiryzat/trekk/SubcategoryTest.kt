package com.amiryzat.trekk

import com.amiryzat.trekk.domain.*
import com.amiryzat.trekk.ui.symbolIcon
import org.junit.Assert.*
import org.junit.Test

/** The same cases as the iPhone's SubcategoryTests; those that need a store are in StoreTest. Synthetic data. */
class SubcategoryTest {
    private val id = "11111111-2222-4333-8444-55555555aaaa"
    private fun category(name: String, vararg details: String) = Category(id, name, extra = CategoryExtra(details.toList().ifEmpty { null }))
    private fun entry(detail: String?, sub: String? = null) = CategoryPick(id, sub, detail)

    @Test fun idsAreTheSameOnEveryPhone() {
        // The iPhone's test holds the same id.
        assertEquals("1c6c1049-029f-888c-bdac-bcf030b9d140", Subcategory.id("fuel", id))
        assertEquals(Subcategory(Subcategory.id("fuel", id), "Fuel"), category("Transport", "Fuel").subcategories[0])
    }

    @Test fun newOnesAreOfferedOnceAndNeverComeBack() {
        val old = category("Transport", "Fuel", "Mine")
        assertEquals(listOf("Fuel", "Mine", "Road Tax & Insurance", "Car Loan", "Car Rental"), old.choices.map { it.name })
        assertEquals(listOf("Fuel", "Mine"), old.ownSubcategories.map { it.name })
        // A category without subcategories stays without; one of the user's own gets none.
        assertTrue(category("Transport").choices.isEmpty())
        assertEquals(listOf("Mine"), category("Synthetic", "Mine").choices.map { it.name })
        val edited = old.copy(extra = old.extra.keep(old.subcategories(old.choices.filter { it.name != "Car Loan" }.map { SubcategoryLine(it.id, it.name, it.symbol) })))
        assertTrue(edited.choices.none { it.name == "Car Loan" } && edited.choices.size == old.choices.size - 1)
        assertEquals(edited.choices.map { it.name }, edited.extra.details)
    }

    @Test fun oldEntriesStayReadable() {
        val start = category("Transport", "Fuel", "Toll")
        val fuel = start.choices[0]
        // Fuel becomes Petrol, Toll goes, a new Fuel arrives.
        val lines = listOf(SubcategoryLine(fuel.id, "Petrol", "drop.fill"), SubcategoryLine(null, "Fuel"), SubcategoryLine(null, " fuel "), SubcategoryLine(null, " "))
        val edited = start.copy(extra = start.extra.keep(start.subcategories(lines)))
        assertEquals(listOf("Petrol", "Fuel"), edited.choices.map { it.name })
        assertEquals(edited.subcategories.size, edited.subcategories.map { it.id }.toSet().size)
        assertEquals("Petrol", edited.subcategory(entry("Fuel", fuel.id))?.name)
        assertEquals("drop.fill", edited.symbol(entry("Fuel", fuel.id)))
        assertEquals(false, edited.subcategory(entry("Toll"))?.isOffered)
        assertEquals("Toll", edited.label(entry("Toll")))
        assertEquals("Never seen", edited.label(entry("Never seen", "x")))
        assertNull(edited.subcategory(entry(null)))
        assertEquals("Transport", edited.label(entry(null)))
        // Adding a removed one again brings the same one back.
        assertEquals(Subcategory(Subcategory.id("toll", id), "toll"), edited.subcategories(listOf(SubcategoryLine(null, "toll")))[0])
    }

    /** The iPhone's SubcategoryTests have the same cases. */
    @Test fun nearlyTheSameOnesBecomeOne() {
        fun sub(name: String, own: String? = null, archived: Boolean? = null) = Subcategory(own ?: Subcategory.id(CategoryRules.normalized(name), id), name, archived = archived)
        var life = Category(id, CategoryRules.life, extra = CategoryExtra(subs = listOf(sub("Wellness, beauty"), sub("Hobbies"), sub("TV, Streaming"), sub("Clinic", archived = true), sub("Haircut"),
            sub("Barber", "own"), sub("Games"), sub("Fees"), sub("Own one")), starters = 1))
        assertEquals(listOf("Wellness, beauty", "Hobbies, games", "Movies, TV", "Barber", "Education, development", "Own one"), life.choices.map { it.name })
        assertEquals(life.subcategories.size, life.subcategories.map { it.id }.toSet().size)
        for (old in listOf(entry("Haircut"), entry("Haircut", Subcategory.id("haircut", id)), entry("Skincare"))) assertEquals(life.choices[0].id, life.subcategory(old)?.id)
        // Its own one was removed before, so nothing takes its place.
        assertEquals("Clinic", life.label(entry("Clinic"))); assertEquals("Barber", life.label(entry("Barber")))
        // Stored with the next change. What the user adds again later stays, and older entries have it back.
        life = life.copy(extra = life.extra.keep(life.subcategories(life.choices.map { SubcategoryLine(it.id, it.name, it.symbol) } + SubcategoryLine(null, "Haircut"))))
        assertEquals(listOf("Own one", "Haircut"), life.choices.map { it.name }.takeLast(2))
        assertEquals("Haircut", life.label(entry("Haircut"))); assertEquals("Hobbies, games", life.label(entry("Games")))

        assertEquals(listOf("Fuel", "Parking", "Toll", "Ride-hailing", "Public Transport", "Maintenance", "Road Tax & Insurance", "Car Loan", "Car Rental"),
            category("Transport", *CategoryRules.starters.getValue("Transport").toTypedArray()).choices.map { it.name })
        // Renamed, also where the category was changed before; its entries follow.
        val before = Category(id, "Transport", extra = CategoryExtra(subs = listOf(sub("Fuel"), sub("Car Maintenance")), starters = 2))
        assertEquals(listOf("Fuel", "Maintenance"), before.choices.map { it.name })
        for (old in listOf(entry("Car Maintenance"), entry("Car Maintenance", before.choices[1].id))) assertEquals("Maintenance", before.label(old))
        for ((key, all) in CategoryRules.merged) all.flatMap { it.second }.let { old ->
            assertTrue(key, old.toSet().size == old.size && old.all { it == CategoryRules.normalized(it) } && all.none { CategoryRules.normalized(it.first) in old })
        }
    }

    @Test fun everySubcategoryHasItsOwnIcon() {
        for ((name, details) in CategoryRules.starters) {
            val one = category(name, *details.toTypedArray())
            val icons = one.choices.map { it.symbol(one) }
            assertTrue("$name: ${one.choices.map { it.name }.zip(icons)}", icons.toSet().size == icons.size && one.symbol !in icons)
            assertTrue("$name $icons", CategoryRules.detailSymbols.containsAll(icons))
        }
        for ((key, names) in CategoryRules.newDetails.toList() + CategoryRules.laterDetails.toList()) {
            assertTrue(key, CategoryRules.starters.keys.any { CategoryRules.categoryKey(it) == key } || CategoryRules.grouped.any { it.key == key })
            assertEquals(names.size, names.toSet().size)
        }
        // On Android every one needs a picture, and no two may share it.
        assertEquals(emptyList<String>(), CategoryRules.detailSymbols.filter { it != "tag" && symbolIcon(it) == symbolIcon("tag") })
        assertEquals(PaymentMethod.entries.size, PaymentMethod.entries.map { symbolIcon(it.symbol) }.filter { it != symbolIcon("tag") }.toSet().size)
        assertEquals(emptyList<List<String>>(), CategoryRules.detailSymbols.groupBy(::symbolIcon).values.filter { it.size > 1 })
    }

    @Test fun theFilterTakesACategoryOrItsParts() {
        val transport = category("Transport", "Fuel", "Toll")
        val food = Category("food", "Food")
        val fuel = Subcategory.id("fuel", id)
        val rows = listOf(id to "Fuel", id to "Toll", id to null, "food" to null, null to null).mapIndexed { i, (category, detail) ->
            Transaction("$i", TransactionType.EXPENSE, 100, 0, "a", categoryId = category, extra = TransactionExtra(detail = detail), createdAt = 0, updatedAt = 0) }
        val book = Book(mapOf(Kinds.categories to listOf(transport, food).associateBy { it.id }))
        fun found(filter: TransactionFilter) = filter.apply(book, java.time.LocalDate.of(2026, 1, 1), rows).map { it.id }.toSet()
        assertEquals(setOf("0"), found(TransactionFilter(subcategoryIds = setOf(fuel))))
        assertEquals(setOf("0", "3"), found(TransactionFilter(subcategoryIds = setOf(fuel), categoryIds = setOf("food"))))
        assertEquals(setOf("0", "1", "2"), found(TransactionFilter(categoryIds = setOf(id))))
        assertEquals(setOf("1"), found(TransactionFilter(query = "toll")))
        val filter = TransactionFilter(subcategoryIds = setOf(fuel, "gone"))
        assertEquals(listOf("Transport: Fuel"), filter.parts(book).map { it.second })
        assertEquals(setOf(fuel), filter.known(book).subcategoryIds)
        // Totals: the category counts everything once, its parts add up to it.
        val parts = Report.details(rows.take(3), transport)
        assertEquals(listOf("Fuel" to 100L, "No subcategory" to 100L, "Toll" to 100L), parts.map { it.name to it.amountSen }.sortedBy { it.first })
    }
}
