package com.amiryzat.trekk

import org.junit.Test

class SplitScreenTest : PretendScreen() {
    @Test fun scannerAndLinkedExpense() {
        server.add("a@example.com", password, "person_a")
        logIn("a@example.com")
        spend(850)
        settle()
        open()
        sees("Spending Trend")
        if (find("Bill Splits") == null) {
            phone.uiAutomation.executeShellCommand("input swipe 450 1500 450 800 400").close()
            Thread.sleep(1100)
        }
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
        fun reveal(label: String) {
            repeat(4) {
                if (find(label) != null) return
                phone.uiAutomation.executeShellCommand("input swipe 450 1450 450 750 400").close()
                Thread.sleep(950)
            }
            sees(label)
        }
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
        sees("Spending Trend")
        reveal("Bill Splits")
        tap("Bill Splits")
        sees("Everyone settled")
    }
}
