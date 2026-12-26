package com.amiryzat.trekk

import com.amiryzat.trekk.domain.*
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

/** The same synthetic rows as SharedBillTests.swift, produced by JSONEncoder. */
class SharedBillWireTest {
    @Test fun sameJSONAsSwift() {
        val bill = JSONObject("""{"accountID":"11111111-2222-4333-8444-55555555FFFF","charges":[{"amountSen":3,"basisPoints":0,"equal":false,"id":"11111111-2222-4333-8444-55555555DDDD","included":false,"lines":["11111111-2222-4333-8444-55555555CCCC"],"manual":{"11111111-2222-4333-8444-55555555AAAA":3},"name":"Bag","people":["11111111-2222-4333-8444-55555555AAAA"]}],"date":819820800.5,"id":"11111111-2222-4333-8444-55555555EEEE","lines":[{"byQuantity":true,"discountSen":0,"id":"11111111-2222-4333-8444-55555555CCCC","name":"Tea","quantity":2,"unitSen":50,"weights":{"11111111-2222-4333-8444-55555555AAAA":1,"11111111-2222-4333-8444-55555555BBBB":1}}],"linked":false,"merchant":"","method":"items","people":[{"amountSen":0,"basisPoints":0,"favourite":false,"id":"11111111-2222-4333-8444-55555555AAAA","isMe":true,"name":"A","paidSen":103},{"amountSen":0,"basisPoints":0,"favourite":true,"id":"11111111-2222-4333-8444-55555555BBBB","isMe":false,"name":"B","paidSen":0}],"receipt":"","title":"","totalSen":103}""")
        val payment = JSONObject("""{"amountSen":50,"billID":"11111111-2222-4333-8444-55555555EEEE","date":819820800.5,"from":"11111111-2222-4333-8444-55555555BBBB","id":"11111111-2222-4333-8444-55555555ABCD","linked":true,"to":"11111111-2222-4333-8444-55555555AAAA","transactionID":"11111111-2222-4333-8444-55555555BCDE"}""")
        val value = SharedBillType.read(bill, bill.id("id")!!)
        val settlement = BillSettlementType.read(payment, payment.id("id")!!)
        assertEquals(listOf(BillDue(settlement.from, settlement.to, 50)), value.calculate().dues)
        val settled = value.copy(payments = listOf(settlement))
        assertTrue(settled.calculate().dues.isEmpty())
        val saved = JSONObject().putId("id", value.id).also { SharedBillType.write(it, settled) }
        val paid = JSONObject().putId("id", settlement.id).also { BillSettlementType.write(it, settlement) }
        assertEquals(value, SharedBillType.read(saved, value.id))
        assertEquals(settlement, BillSettlementType.read(paid, settlement.id))
        assertTrue(saved.getJSONArray("lines").getJSONObject(0).getJSONObject("weights").has(settlement.to.uppercase()))
        assertEquals("items", saved.getString("method"))
        assertFalse(saved.has("payments"))
    }
}
