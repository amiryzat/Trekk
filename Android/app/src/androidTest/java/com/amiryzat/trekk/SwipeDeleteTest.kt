package com.amiryzat.trekk

import android.graphics.Rect
import com.amiryzat.trekk.domain.*
import org.junit.Assert.*
import org.junit.Test

/** A payment swiped to the left is deleted once the question is answered, and the keyboard of its form closes. */
class SwipeDeleteTest : PretendScreen() {
    private fun row(note: String) = nodes().firstOrNull { it.isClickable && (0 until it.childCount).any { i -> it.getChild(i)?.text?.toString() == note } || it.text?.toString() == note }
    private fun place(note: String) = Rect().also { checkNotNull(row(note)) { "No $note. There is: ${nodes().mapNotNull { n -> n.text }}" }.getBoundsInScreen(it) }
    /** Waits until the command is done. */
    private fun shell(command: String) { phone.uiAutomation.executeShellCommand(command).use { android.os.ParcelFileDescriptor.AutoCloseInputStream(it).readBytes() }; Thread.sleep(1200) }
    private fun swipe(note: String) { val y = place(note).centerY(); shell("input swipe 900 $y 200 $y 500") }
    private fun left() = store.book().confirmed.mapNotNull { it.note }.sorted()

    @Test fun aSwipeAsksAndThenDeletesOnlyThatPayment() {
        server.add("a@example.com", password, "person_a"); logIn("a@example.com")
        store.write {
            val bank = createAccount("Synthetic", Provider.RYT)
            listOf("one", "two", "three").forEachIndexed { i, name -> saveTransaction(Transaction(newId(), TransactionType.EXPENSE, 1_000, now + i, bank.id, note = "Test $name", createdAt = now, updatedAt = now)) }
        }
        settle(); open()
        tap("More"); tap("Transactions"); sees("Test two"); Thread.sleep(1000)
        swipe("Test two"); sees("Delete Test two?"); tap("Cancel"); assertEquals(3, left().size)
        swipe("Test two"); sees("Delete Test two?"); tap("Delete"); assertEquals(listOf("Test one", "Test three"), left()); assertNull(row("Test two"))
        // A tap still opens it.
        tap("Test three"); sees("Payment method")

        fun field(words: String) = nodes().first { it.isEditable && (it.says(words) || it.hintText?.toString() == words) }
        fun typing() = nodes().any { it.isEditable && it.isFocused }
        fun press(node: android.view.accessibility.AccessibilityNodeInfo) { val at = Rect().also(node::getBoundsInScreen); shell("input tap ${at.centerX()} ${at.centerY()}") }
        press(field("Test three")); assertTrue(typing())
        press(sees("Details")); assertFalse("a tap on the page closes it", typing())
        press(field("Test three")); assertTrue(typing())
        val y = Rect().also(sees("Details")::getBoundsInScreen).centerY()
        shell("input swipe 900 $y 900 ${y + 300} 400"); assertFalse("a drag closes it", typing())
        shell("input swipe 900 1700 900 500 400"); shell("input swipe 900 1700 900 500 400");
        press(sees("Split this transaction")); sees("New split")
    }
}
