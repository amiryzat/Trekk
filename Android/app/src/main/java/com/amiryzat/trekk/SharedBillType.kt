package com.amiryzat.trekk

import com.amiryzat.trekk.domain.*
import org.json.JSONArray
import org.json.JSONObject

// All non-optional Codable fields must be present, including empty lists and maps.
private fun <T> JSONObject.rows(key: String, read: JSONObject.() -> T) = getJSONArray(key).list().map { (it as JSONObject).read() }
private fun JSONObject.ids(key: String) = getJSONArray(key).list().map { it.toString().lowercase() }
private fun <T> JSONObject.byPerson(key: String, read: JSONObject.(String) -> T): Map<String, T> =
    getJSONObject(key).run { keys().asSequence().associate { it.lowercase() to read(it) } }

val SharedBillType = ItemType<SharedBill>("sharedBill", { b ->
    put("title", b.title); put("merchant", b.merchant); put("date", apple(b.at)); put("totalSen", b.totalSen); put("method", b.method.wire)
    putId("accountID", b.accountId); putId("categoryID", b.categoryId); putOpt("detail", b.detail); putId("subcategoryID", b.subcategoryId); putId("expenseID", b.expenseId)
    put("linked", b.linked); put("receipt", b.receipt)
    put("people", JSONArray(b.people.map { p -> JSONObject().apply {
        putId("id", p.id); put("name", p.name); put("isMe", p.isMe); put("amountSen", p.amountSen)
        put("basisPoints", p.basisPoints); put("paidSen", p.paidSen); put("favourite", p.favourite); putId("personID", p.personId)
    } }))
    put("lines", JSONArray(b.lines.map { l -> JSONObject().apply {
        putId("id", l.id); put("name", l.name); put("quantity", l.quantity); put("unitSen", l.unitSen); put("discountSen", l.discountSen)
        put("weights", JSONObject(l.weights.mapKeys { it.key.uppercase() })); put("byQuantity", l.byQuantity)
    } }))
    put("charges", JSONArray(b.charges.map { c -> JSONObject().apply {
        putId("id", c.id); put("name", c.name); put("amountSen", c.amountSen); put("basisPoints", c.basisPoints)
        put("included", c.included); put("equal", c.equal); put("people", JSONArray(c.people.map { it.uppercase() }))
        put("lines", JSONArray(c.lines.map { it.uppercase() })); put("manual", JSONObject(c.manual.mapKeys { it.key.uppercase() }))
    } }))
}, { id ->
    SharedBill(id, getString("title"), getString("merchant"), appleMs("date"), getLong("totalSen"), fromWire<BillMethod>(getString("method"))!!,
        rows("people") { BillPerson(id("id")!!, getString("name"), getBoolean("isMe"), getLong("amountSen"), getInt("basisPoints"),
            getLong("paidSen"), getBoolean("favourite"), id("personID")) },
        rows("lines") { BillLine(id("id")!!, getString("name"), getInt("quantity"), getLong("unitSen"), getLong("discountSen"),
            byPerson("weights") { getInt(it) }, getBoolean("byQuantity")) },
        rows("charges") { BillCharge(id("id")!!, getString("name"), getLong("amountSen"), getInt("basisPoints"), getBoolean("included"),
            getBoolean("equal"), ids("people"), ids("lines"), byPerson("manual") { getLong(it) }) },
        accountId = id("accountID"), categoryId = id("categoryID"), expenseId = id("expenseID"),
        linked = getBoolean("linked"), receipt = getString("receipt"), detail = text("detail"), subcategoryId = id("subcategoryID"))
})

val BillSettlementType = ItemType<BillSettlement>("billPayment", {
    putId("billID", it.billId); putId("from", it.from); putId("to", it.to); put("amountSen", it.amountSen)
    put("date", apple(it.at)); putId("transactionID", it.transactionId); put("linked", it.linked)
}, { id -> BillSettlement(id, id("billID")!!, id("from")!!, id("to")!!, getLong("amountSen"), appleMs("date"), id("transactionID"), getBoolean("linked")) })

val PersonPaymentType = ItemType<PersonPayment>("personPayment", {
    putId("personID", it.personId); put("person", it.person); put("incoming", it.incoming); put("amountSen", it.amountSen); put("date", apple(it.at))
}, { id -> PersonPayment(id, id("personID")!!, getString("person"), getBoolean("incoming"), getLong("amountSen"), appleMs("date")) })
