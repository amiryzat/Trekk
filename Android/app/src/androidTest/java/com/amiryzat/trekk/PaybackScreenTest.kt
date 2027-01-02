package com.amiryzat.trekk

import android.view.accessibility.AccessibilityNodeInfo
import org.junit.Assert.*
import org.junit.Test

/** Paybacks from the Home card: paid for a friend, paid back with a payment that is in Transactions already, and taken back. */
class PaybackScreenTest : PretendScreen() {
    private fun starts(words: String) = nodes().firstOrNull { (it.text ?: it.contentDescription)?.startsWith(words) == true }
    private fun scroll() { phone.uiAutomation.executeShellCommand("input swipe 450 1450 450 750 400").close(); Thread.sleep(950) }
    private fun reveal(words: String): AccessibilityNodeInfo { repeat(8) { find(words)?.let { return it }; scroll() }; return sees(words) }

    @Test fun aFriendIsPaidForAndPaysBack() {
        server.add("a@example.com", password, "person_a")
        logIn("a@example.com")
        spend(850)
        settle()
        open()
        sees("All settled")
        tap("Paybacks")
        sees("No paybacks yet")
        tap("Add")
        sees("New payback")
        tap("Save"); sees("Enter an amount.")
        type("Amount in ringgit", "20")
        tap("Save"); sees("Choose or type a name.")
        // The keyboard's own key makes a chip, and the next name can be typed.
        tap("Name"); type("Name", "Synthetic Abu"); phone.uiAutomation.executeShellCommand("input keyevent 66").close()
        sees("Add someone"); tap("Synthetic Abu")
        type("Name", "Synthetic Ali")
        tap("Split equally")
        reveal("RM10.00")
        // The account is asked for, never guessed.
        tap("Save"); sees("Choose the account you paid from.")
        tap("They paid"); sees("YOUR SHARE")
        tap("Save")
        sees("you owe"); assertNotNull(find("To pay"))

        // Somebody known is a chip, and the account row that is there already settles it.
        tap("Synthetic Ali"); sees("You owe"); sees("History")
        tap("Paid back"); sees("I paid them"); sees("Settled")
        reveal("No account"); tap("Save")
        sees("All settled"); sees("You paid them back")
        back()
        sees("Settled")
        tap("Settled"); tap("Synthetic Ali"); sees("All settled")
        tap("Options"); tap("Rename"); type("Name", "Synthetic Abu"); tap("Save")
        sees("Synthetic Abu")
    }
}
