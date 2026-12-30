package com.amiryzat.trekk

import com.amiryzat.trekk.domain.*
import org.junit.Assert.*
import org.junit.Test

/** Acceptance arithmetic with synthetic identities, matching SharedBillTests.swift. */
class SharedBillTest {
    private val a = BillPerson("a", "A", true, 1843, 5000)
    private val b = BillPerson("b", "B", amountSen = 1034, basisPoints = 3000)
    private val c = BillPerson("c", "C", amountSen = 899, basisPoints = 2000, paidSen = 3776)
    private val bill = SharedBill(title = "Synthetic", totalSen = 3776, method = BillMethod.ITEMS, people = listOf(a, b, c),
        lines = listOf(BillLine(name = "Side", unitSen = 799, weights = mapOf("a" to 1)),
            BillLine(name = "Plate", quantity = 3, unitSen = 999, weights = mapOf("a" to 1, "b" to 1, "c" to 1), byQuantity = true),
            BillLine(name = "Cold", unitSen = 250, weights = mapOf("a" to 1)),
            BillLine(name = "Hot", unitSen = 150, weights = mapOf("b" to 1))),
        charges = listOf(BillCharge(name = "Discount", amountSen = -420)), receipt = "Private")

    @Test fun inactiveReceiptDoesNotBlockEqualSplit() {
        val changed = bill.copy(lines = listOf(bill.lines.first().copy(unitSen = 809)) + bill.lines.drop(1))
        assertThrows(Problem::class.java) { changed.calculate() }
        val equal = changed.copy(method = BillMethod.EQUAL)
        val result = equal.calculate()
        assertEquals(equal.totalSen, result.shares.values.sum())
        assertTrue(result.breakdown.isEmpty())
        assertEquals(809L, equal.lines.first().unitSen)
    }

    @Test fun acceptanceAndSharing() {
        val result = bill.calculate()
        assertEquals(3776L, bill.linesSen)
        assertEquals(mapOf("a" to 1843L, "b" to 1034L, "c" to 899L), result.shares)
        assertEquals(mapOf("a" to -1843L, "b" to -1034L, "c" to 2877L), result.net)
        assertEquals(listOf(BillDue("a", "c", 1843), BillDue("b", "c", 1034)), result.dues)
        assertEquals(listOf(-205L, -115L, -100L), bill.people.map { result.breakdown.getValue(it.id).last().amountSen })
        assertTrue(bill.shareText().contains("A → C: RM18.43"))
        assertFalse(bill.shareText().contains("Private"))
        assertFalse(bill.shareText(person = "a").contains("Hot"))
        assertFalse(bill.shareText(summary = true).contains("Plate"))
        assertEquals(mapOf("a" to 1259L, "b" to 1259L, "c" to 1258L), bill.copy(method = BillMethod.EQUAL).calculate().shares)
        assertEquals(result.shares, bill.copy(method = BillMethod.UNEVEN).calculate().shares)
        assertEquals(mapOf("a" to 1888L, "b" to 1133L, "c" to 755L), bill.copy(method = BillMethod.PERCENTAGE).calculate().shares)
    }

    @Test fun partialSettlementReversalAndChangedShares() {
        val payments = listOf(BillSettlement(billId = bill.id, from = "a", to = "c", amountSen = 1000),
            BillSettlement(billId = bill.id, from = "a", to = "c", amountSen = 843),
            BillSettlement(billId = bill.id, from = "b", to = "c", amountSen = 1034))
        assertEquals(-843L, bill.copy(payments = payments.take(1)).calculate().net["a"])
        assertEquals(0L, bill.copy(payments = payments.take(2)).calculate().net["a"])
        assertEquals(1, bill.copy(payments = payments.take(2)).calculate().dues.size)
        assertTrue(bill.copy(payments = payments).calculate().dues.isEmpty())
        val edited = bill.copy(payments = payments, method = BillMethod.EQUAL)
        assertEquals(584L, edited.calculate().net["a"])
        assertEquals(-359L, edited.calculate().net["c"])
        assertEquals(-1259L, edited.copy(payments = payments.take(2)).calculate().net["b"])
    }

    @Test fun scopedChargesAndMultiplePayers() {
        val dish = BillLine(name = "Dish", unitSen = 1100, discountSen = 100, weights = mapOf("a" to 1))
        val other = BillLine(name = "Dish", unitSen = 500, weights = mapOf("b" to 1))
        val split = SharedBill(totalSen = 1670, method = BillMethod.ITEMS, people = listOf(a.copy(paidSen = 1100), b.copy(paidSen = 570)),
            lines = listOf(dish, other), charges = listOf(
                BillCharge(name = "Discount", basisPoints = -1000, lines = listOf(other.id)),
                BillCharge(name = "SST", basisPoints = 600, lines = listOf(dish.id)),
                BillCharge(name = "Included tax", amountSen = 30, included = true),
                BillCharge(name = "Service", basisPoints = 1000),
                BillCharge(name = "Bag", amountSen = 6, equal = true),
                BillCharge(name = "Tip", amountSen = 10, manual = mapOf("a" to 9L, "b" to 1L)),
                BillCharge(name = "Rounding", amountSen = -1, people = listOf("b"))))
        assertEquals(mapOf("a" to 1172L, "b" to 498L), split.calculate().shares)
        assertEquals(listOf(BillDue("a", "b", 72)), split.calculate().dues)
    }

    @Test fun invalidInputsNeverPost() {
        fun reject(input: SharedBill) {
            assertThrows(Problem::class.java) { input.calculate() }
        }
        val plate = bill.lines[1]
        for (count in listOf(0, 2))
            reject(bill.copy(lines = listOf(plate.copy(weights = plate.weights + ("a" to count))) + bill.lines.filterNot { it == plate }))
        reject(bill.copy(lines = listOf(plate.copy(unitSen = Long.MAX_VALUE))))
        reject(bill.copy(charges = emptyList()))
        reject(bill.copy(method = BillMethod.PERCENTAGE, people = listOf(a.copy(basisPoints = 5001), b, c)))
        reject(bill.copy(method = BillMethod.UNEVEN, people = listOf(a.copy(amountSen = 1844), b, c)))
        val p = BillSettlement(billId = bill.id, from = "a", to = "c", amountSen = 1)
        reject(bill.copy(payments = listOf(p, p)))
        reject(bill.copy(payments = listOf(p), people = listOf(b, c)))
    }

    @Test fun variedSharesAlwaysReconcile() {
        for (count in 2..16) for (price in listOf(1L, 9L, 100L, 119L, 999L, 735681L)) {
            val total = price * count + 1
            val people = (0 until count).map { BillPerson(name = it.toString(), isMe = it == 0,
                paidSen = when (it) { 0 -> total / 2; 1 -> total - total / 2; else -> 0L }) }
            val weights = people.mapIndexed { i, p -> p.id to i + 1 }.toMap()
            val item = BillLine(name = "Shared", quantity = count, unitSen = price, weights = weights)
            val split = SharedBill(totalSen = total, method = BillMethod.ITEMS, people = people, lines = listOf(item),
                charges = listOf(BillCharge(name = "Fee", amountSen = 1)))
            val result = split.calculate()
            assertEquals(total, result.shares.values.sum())
            assertEquals(0L, result.net.values.sum())
            val payments = result.dues.map { BillSettlement(billId = split.id, from = it.from, to = it.to, amountSen = it.amountSen) }
            assertTrue(split.copy(payments = payments).calculate().dues.isEmpty())
        }
    }
}
