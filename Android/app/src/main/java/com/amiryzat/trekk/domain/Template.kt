package com.amiryzat.trekk.domain

import com.amiryzat.trekk.*

/** Port of Template.swift: an entry kept for reuse. It only fills in the form; nothing is recorded until the user saves that. */
data class Template(override val id: String, val name: String, val type: TransactionType, val amountSen: Long? = null, val accountId: String? = null,
    val destinationId: String? = null, val categoryId: String? = null, override val detail: String? = null, val merchant: String? = null, val note: String? = null,
    val method: PaymentMethod? = null, override val subcategoryId: String? = null) : Record, Subcategorised

val TemplateType = ItemType<Template>("template", {
    put("name", it.name); put("type", it.type.wire); putOpt("amountSen", it.amountSen); putId("accountID", it.accountId)
    putId("destinationAccountID", it.destinationId); putId("categoryID", it.categoryId); putOpt("detail", it.detail); putId("subcategoryID", it.subcategoryId)
    putOpt("merchant", it.merchant); putOpt("note", it.note); putOpt("paymentMethod", it.method?.wire)
}, { id -> Template(id, getString("name"), fromWire<TransactionType>(getString("type"))!!, long("amountSen"), id("accountID"), id("destinationAccountID"),
    id("categoryID"), text("detail"), text("merchant"), text("note"), fromWire<PaymentMethod>(text("paymentMethod")), id("subcategoryID")) })
