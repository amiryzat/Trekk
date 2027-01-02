package com.amiryzat.trekk

import org.junit.Test

class SplitScreenTest : PretendScreen() {
    @Test fun scannerAndLinkedExpense() {
        server.add("a@example.com", password, "person_a")
        logIn("a@example.com")
        spend(850)
        settle()
        open()
        sees("Spent this week")
        fun reveal(label: String) {
            repeat(8) {
                if (find(label) != null) return
                phone.uiAutomation.executeShellCommand("input swipe 450 1450 450 750 400").close()
                Thread.sleep(950)
            }
            sees(label)
        }
        org.junit.Assert.assertNull(find("Bill Splits"))
        reveal("Paybacks")
        tap("Paybacks")
        tap("Bill Splits")
        tap("Scan receipt")
        sees("Import Receipt Image")
        back()
        tap("Split existing transaction")
        tap("Synthetic 850")
        tap("Add person")
        type("Name", "Sam")
        tap("Save")
        sees("Awaiting RM4.25")
        reveal("Share breakdown")
        tap("Share breakdown")
        sees("WhatsApp")
        back()
        reveal("Record repayment")
        tap("Record repayment")
        sees("Everyone settled")
        tap("Save")
        settle()
        open()
        sees("Spent this week")
        org.junit.Assert.assertNull(find("Bill Splits"))
        reveal("Paybacks")
        tap("Paybacks")
        tap("Bill Splits")
        sees("Everyone settled")
    }
}
