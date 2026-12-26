package com.amiryzat.trekk

import org.junit.Assert.*
import org.junit.Test

/** Choosing a category in the transaction form. */
class CategoryPickerTest : PretendScreen() {
    @Test fun aCategoryFromTheIconsAndASubcategoryFromTheSearch() {
        server.add("a@example.com", password, "person_a"); logIn("a@example.com"); spend(1_000)
        open(); tap("Add"); tap("Category")
        tap("Personal Care"); sees("Haircut"); tap("Haircut")
        tap("Category"); type("Search", "maint"); sees("Transport"); tap("Car Maintenance")
        sees("Transport"); assertTrue(sees("Car Maintenance").let { it.isSelected || it.parent.isSelected || it.parent.isChecked }); assertNull(find("Haircut"))
        // The other category doesn't have it.
        tap("Category"); tap("Food"); assertNull(find("Car Maintenance")); sees("Restaurant")
        tap("Category"); tap("None"); assertNull(find("Restaurant"))
    }
}
