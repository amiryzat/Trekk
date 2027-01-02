package com.amiryzat.trekk

import com.amiryzat.trekk.domain.*
import org.junit.Assert.*
import org.junit.Test

/** The same cases as the iPhone's PaybacksTests. All names and amounts are made up. */
class PaybacksTest {
    private val start = (819_820_800L + 978_307_200L) * 1000
    private fun day(n: Int) = start + n * 86_400_000L
    private val none = emptyList<Transaction>()

    private fun paidFor(name: String, sen: Long, mine: Long = 0, at: Long) = SharedBill(title = "Synthetic lunch", at = at, totalSen = sen + mine, method = BillMethod.UNEVEN,
        people = listOf(BillPerson(name = "Me", isMe = true, amountSen = mine, paidSen = sen + mine), BillPerson(name = name, amountSen = sen)))
    private fun paidBy(name: String, sen: Long, at: Long) = SharedBill(title = "Synthetic dinner", at = at, totalSen = sen, method = BillMethod.UNEVEN,
        people = listOf(BillPerson(name = "Me", isMe = true, amountSen = sen), BillPerson(name = name, paidSen = sen)))
    private fun paid(name: String, sen: Long, incoming: Boolean = true, at: Long) = PersonPayment(personId = PaybackLedger.idOf(name), person = name, incoming = incoming, amountSen = sen, at = at)

    @Test fun everythingBetweenTwoPeopleIsOneBalance() {
        val loan = Debt("loan", "Synthetic Ali", Direction.LENT, 1_000, day(0))
        val lunch = paidFor("synthetic ali ", 1_200, 800, day(1))
        val dinner = paidBy("Synthetic Ali", 500, day(2))
        val ledger = PaybackLedger(listOf(loan), listOf(lunch, dinner), emptyList(), none)
        val ali = ledger.people.single()
        assertEquals(1_700L to "Synthetic Ali", ali.netSen to ali.name)
        assertEquals(1_700L to 0L, ledger.collectSen to ledger.oweSen)
        // What they paid comes off the oldest.
        assertEquals(listOf(0L, 1_200L, 500L), ali.entries.map { it.leftSen })
        assertEquals(500L, ledger.leftSen(loan))
        assertEquals(emptyList<BillDue>(), ledger.dues(dinner))
        assertEquals(listOf(1_200L), ledger.dues(lunch)?.map { it.amountSen })
    }

    @Test fun oneTransferSettlesSeveralAndTooMuchIsCredit() {
        val bills = listOf(paidFor("Synthetic Ali", 1_200, at = day(0)), paidFor("Synthetic Ali", 800, at = day(1)))
        fun ledger(vararg payments: PersonPayment) = PaybackLedger(emptyList(), bills, payments.toList(), none)
        assertEquals(listOf(0L, 500L, 0L), ledger(paid("Synthetic Ali", 1_500, at = day(2))).people[0].entries.map { it.leftSen })
        val settled = ledger(paid("Synthetic Ali", 2_000, at = day(2)))
        assertTrue(settled.people[0].isSettled && settled.open.isEmpty() && settled.dues(bills[0])!!.isEmpty())
        val more = ledger(paid("Synthetic Ali", 2_500, at = day(2)))
        assertEquals(0L to 500L, more.collectSen to more.oweSen)
        assertTrue(more.people[0].entries.all { it.leftSen == 0L })
        // Given back again.
        assertTrue(ledger(paid("Synthetic Ali", 2_500, at = day(2)), paid("Synthetic Ali", 500, false, day(3))).people[0].isSettled)
    }

    @Test fun tooMuchForOneLoanCoversTheRest() {
        fun ledger(sen: Long) = PaybackLedger(listOf(Debt("loan", "Synthetic Ali", Direction.LENT, 1_000, day(0), payments = listOf(DebtPayment("back", sen, day(2))))),
            listOf(paidFor("Synthetic Ali", 300, at = day(1))), emptyList(), none).people.single()
        assertEquals(300L, ledger(1_000).netSen)
        assertEquals(100L, ledger(1_200).netSen)
        assertEquals(-700L, ledger(2_000).netSen)
        assertTrue(ledger(2_000).entries.all { it.leftSen == 0L })
    }

    @Test fun peopleStayApart() {
        val one = paidFor("Synthetic Ali", 1_000, 1_000, day(0))
        val bill = one.copy(totalSen = 3_000, people = listOf(one.people[0].copy(paidSen = 3_000), one.people[1], BillPerson(name = "Synthetic Abu", amountSen = 1_000)))
        val ledger = PaybackLedger(emptyList(), listOf(bill, paidBy("Synthetic Abu", 2_500, day(1))), listOf(paid("Synthetic Ali", 400, at = day(2))), none)
        assertEquals(600L to 1_500L, ledger.collectSen to ledger.oweSen)
        assertEquals(listOf("Synthetic Abu", "Synthetic Ali"), ledger.open.map { it.name })
        assertEquals(listOf("Synthetic Ali", "Synthetic Abu"), ledger.people.map { it.name })
        assertTrue(PaybackLedger(emptyList(), emptyList(), emptyList(), none).people.isEmpty())
    }

    @Test fun aNameIsAPersonOnEveryPhone() {
        val renamed = Debt("loan", "Synthetic Ali", Direction.LENT, 100, day(0), personId = PaybackLedger.idOf("Synthetic Old"))
        val ledger = PaybackLedger(listOf(renamed), emptyList(), emptyList(), none)
        assertEquals(ledger.people[0].payee, ledger.payee(" synthetic ali"))
        assertEquals(PaybackLedger.idOf("SYNTHETIC ABU"), ledger.payee("Synthetic Abu").id)
        // Somebody new with the old name isn't the one who was renamed.
        assertNotEquals(renamed.personId, ledger.payee("Synthetic Old").id)
        assertEquals(stableId("person|synthetic ali"), PaybackLedger.idOf(" Synthétic ALI "))
    }
}
