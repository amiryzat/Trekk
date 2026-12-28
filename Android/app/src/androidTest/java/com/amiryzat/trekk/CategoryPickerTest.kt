package com.amiryzat.trekk

import android.graphics.Bitmap
import java.io.File
import org.junit.Assert.*
import org.junit.Test

/** Choosing a category in the transaction form. */
class CategoryPickerTest : PretendScreen() {
    @Test fun aCategoryOrOneOfItsSubcategories() {
        server.add("a@example.com", password, "person_a"); logIn("a@example.com"); spend(1_000)
        open(); tap("Add"); tap("Category")
        val picture = File(context.getExternalFilesDir(null), "shared-category-icons.png")
        val screenshot = phone.uiAutomation.takeScreenshot()
        picture.outputStream().use { screenshot.compress(Bitmap.CompressFormat.PNG, 100, it) }
        tap("Life & Entertainment"); sees("Use Life & Entertainment"); tap("Wellness, beauty")
        // The form shows the subcategory with its category below.
        sees("Wellness, beauty"); sees("Life & Entertainment")
        tap("Category"); type("Search", "maint"); sees("Transport"); tap("Maintenance")
        sees("Transport"); assertNull(find("Wellness, beauty"))
        tap("Category"); tap("Food"); assertNull(find("Maintenance")); tap("Use Food")
        sees("Food"); assertNull(find("Transport"))
        tap("Category"); tap("None"); assertNull(find("Food"))
    }
}
