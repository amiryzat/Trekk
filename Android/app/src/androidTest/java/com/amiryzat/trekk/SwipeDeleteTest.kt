package com.amiryzat.trekk

import android.graphics.Rect
import com.amiryzat.trekk.domain.*
import org.junit.Assert.*
import org.junit.Test

/** A payment swiped to the left stops at Delete, only the tap on that deletes it, and the keyboard of its form closes. */
class SwipeDeleteTest : PretendScreen() {
    private fun row(note: String) = nodes().firstOrNull { it.isClickable && (0 until it.childCount).any { i -> it.getChild(i)?.text?.toString() == note } || it.text?.toString() == note }
    private fun place(note: String) = Rect().also { checkNotNull(row(note)) { "No $note. There is: ${nodes().mapNotNull { n -> n.text }}" }.getBoundsInScreen(it) }
    /** Waits until the command is done. */
    private fun shell(command: String) { phone.uiAutomation.executeShellCommand(command).use { android.os.ParcelFileDescriptor.AutoCloseInputStream(it).readBytes() }; Thread.sleep(1200) }
    private fun swipe(note: String, by: Int) { val y = place(note).centerY(); shell("input swipe 900 $y ${900 - by} $y 500") }
    private fun press(node: android.view.accessibility.AccessibilityNodeInfo) { val at = Rect().also(node::getBoundsInScreen); shell("input tap ${at.centerX()} ${at.centerY()}") }
    private fun left() = store.book().confirmed.mapNotNull { it.note }.sorted()

    @Test fun aSwipeStopsAtDeleteAndTheTapDeletesOnlyThatPayment() {
        server.add("a@example.com", password, "person_a"); logIn("a@example.com")
        store.write {
            val bank = createAccount("Synthetic", Provider.RYT)
            listOf("account", "home", "one", "two", "three").forEachIndexed { i, name -> saveTransaction(Transaction(newId(), TransactionType.EXPENSE, 1_000, now + i, bank.id, note = "Test $name", createdAt = now, updatedAt = now)) }
        }
        settle(); open()
        // Home and the opened account have it too.
        for (n in 1..5) if ((row("Test home")?.let { Rect().also(it::getBoundsInScreen).bottom } ?: 9999) > 2000) shell("input swipe 540 1500 540 900 500")
        swipe("Test home", 250); tap("Delete"); Thread.sleep(800)
        assertEquals(listOf("Test account", "Test one", "Test three", "Test two"), left())
        tap("More"); tap("Accounts"); Thread.sleep(1000)
        nodes().firstOrNull { it.isClickable && it.says("Cards") }?.let(::press); press(sees("Synthetic")); Thread.sleep(1000)
        swipe("Test account", 250); tap("Delete"); Thread.sleep(800)
        assertEquals(listOf("Test one", "Test three", "Test two"), left())
        shell("input keyevent 4"); if (find("Preferences") == null) shell("input keyevent 4")
        tap("Transactions"); sees("Test two"); Thread.sleep(1000)
        val start = place("Test two").left
        fun rests() = place("Test two").left == start
        // Neither a short nor a long swipe deletes or asks anything: both stop at Delete.
        swipe("Test two", 250); sees("Delete"); val half = place("Test two").left; assertTrue(half < start)
        swipe("Test two", 800); sees("Delete"); assertEquals(half, place("Test two").left); assertEquals(3, left().size)
        // A tap on it closes it, and so does another row's swipe.
        press(row("Test two")!!); assertTrue(rests()); assertNull(find("Delete")); assertNull(find("Payment method"))
        swipe("Test two", 250); swipe("Test one", 250); assertTrue(rests()); assertEquals(1, nodes().count { it.says("Delete") })
        swipe("Test one", -250); assertNull(find("Delete"))
        swipe("Test two", 250); tap("Delete"); Thread.sleep(800)
        assertEquals(listOf("Test one", "Test three"), left()); assertNull(row("Test two")); assertNull(find("Delete"))
        // A tap still opens it.
        tap("Test three"); sees("Payment method")

        fun field(words: String) = nodes().first { it.isEditable && (it.says(words) || it.hintText?.toString() == words) }
        fun typing() = nodes().any { it.isEditable && it.isFocused }
        press(field("Test three")); assertTrue(typing())
        press(sees("Details")); assertFalse("a tap on the page closes it", typing())
        press(field("Test three")); assertTrue(typing())
        val y = Rect().also(sees("Details")::getBoundsInScreen).centerY()
        shell("input swipe 900 $y 900 ${y + 300} 400"); assertFalse("a drag closes it", typing())
        shell("input swipe 900 1700 900 500 400"); shell("input swipe 900 1700 900 500 400");
        press(sees("Split this transaction")); sees("New split")
    }
}
