package com.amiryzat.trekk

import com.amiryzat.trekk.domain.*
import org.json.JSONArray
import org.json.JSONObject

// Debts, bill splits and trips: how they are written, and what can be changed. The same rules as PeopleRepository.swift; change
// both. Money that moves is always an ordinary transaction, written in the same save as the debt or split it belongs to.

private const val gone = "That item no longer exists."
private const val noExpense = "That expense no longer exists."

private fun <T> JSONObject.each(key: String, read: JSONObject.() -> T): List<T> = optJSONArray(key).list().map { (it as JSONObject).read() }
private fun <T> JSONObject.putEach(key: String, values: List<T>, write: JSONObject.(T) -> Unit) { if (values.isNotEmpty()) put(key, JSONArray(values.map { JSONObject().apply { write(it) } })) }
private fun JSONObject.ids(key: String) = texts(key).orEmpty().map { it.lowercase() }
private fun JSONObject.putIds(key: String, ids: List<String>) { if (ids.isNotEmpty()) put(key, JSONArray(ids.map { it.uppercase() })) }
private fun JSONObject.putSen(key: String, sen: Long) { if (sen != 0L) put(key, sen) }

val DebtType = ItemType<Debt>("debt", {
    put("person", it.person); put("direction", it.direction.wire); put("amountSen", it.amountSen); put("date", apple(it.at)); putDay("dueDate", it.due); putOpt("note", it.note)
    putEach("payments", it.payments) { p -> putId("id", p.id); put("amountSen", p.amountSen); put("date", apple(p.at)) }
}, { id -> Debt(id, getString("person"), fromWire<Direction>(text("direction"))!!, getLong("amountSen"), appleMs("date"), appleDay("dueDate"), text("note"),
    each("payments") { DebtPayment(id("id")!!, getLong("amountSen"), appleMs("date")) }) })

val SplitType = ItemType<BillSplit>("split", {
    putOpt("title", it.title); put("date", apple(it.at)); putId("expenseID", it.expenseId); put("totalSen", it.totalSen); put("method", it.method.wire)
    putEach("parts", it.parts) { p ->
        putId("id", p.id); put("name", p.name); put("amountSen", p.amountSen); putOpt("shares", p.shares)
        if (p.isMe) put("isMe", true)
        if (p.paidOutside) put("paidOutside", true)
    }
    putEach("lines", it.lines) { l -> put("name", l.name); put("amountSen", l.amountSen); putIds("people", l.people) }
    putSen("serviceSen", it.serviceSen); putSen("taxSen", it.taxSen); putSen("discountSen", it.discountSen)
}, { id -> BillSplit(id, text("title"), appleMs("date"), id("expenseID"), getLong("totalSen"), fromWire<SplitMethod>(text("method"))!!,
    each("parts") { SplitPart(id("id")!!, getString("name"), bool("isMe") == true, getLong("amountSen"), int("shares"), bool("paidOutside") == true) },
    each("lines") { SplitLine(getString("name"), getLong("amountSen"), ids("people")) }, sen("serviceSen"), sen("taxSen"), sen("discountSen")) })

val TripType = ItemType<Trip>("trip", {
    put("name", it.name); putDay("start", it.start); putDay("end", it.end); putOpt("budgetSen", it.budgetSen); putIds("excluded", it.excluded); putIds("added", it.added)
}, { id -> Trip(id, getString("name"), appleDay("start")!!, appleDay("end")!!, long("budgetSen"), ids("excluded"), ids("added")) })

/** One item by id, or null. */
fun <T : Record> Book.item(type: ItemType<T>, id: String?): T? = id?.let { this[Kinds.items][it] }?.takeIf { it.kind == type.kind }
    ?.let { runCatching { type.read(JSONObject(it.data), it.id) }.getOrNull() }

private fun name(text: String): String { NameRules.problem(text)?.let { throw Problem(it) }; return text.trim() }
private fun amount(sen: Long) {
    if (sen <= 0) throw Problem("Amount must be above RM0.00.")
    if (sen > Money.maxSen) throw Problem("Amount is too large.")
}

// MARK: Who Owes Who

private fun Book.debtRows(id: String) = confirmed.filter { it.extra.debtId == id }.sortedWith(compareBy({ it.createdAt }, { it.id }))

private fun Edit.addDebtRow(debt: Debt, type: TransactionType, sen: Long, at: Long, accountId: String, id: String = newId()) {
    val row = Transaction(id, type, sen, at, accountId, merchant = debt.person, note = if (type == debt.direction.start) debt.direction.label else "Paid back",
        createdAt = now, updatedAt = now, extra = TransactionExtra(leftOut = true, debtId = debt.id))
    check(row)
    put(Kinds.transactions, row)
}

/**
 * Adds a debt or saves an edit. With an account, the money moves there as a row that is neither spending nor income;
 * without one, a row from before the edit is removed.
 */
fun Edit.saveDebt(input: Debt, accountId: String?) {
    val old = book.item(DebtType, input.id)
    // A payment recorded while the form was open stays.
    val debt = input.copy(person = name(input.person), note = input.note.clean(), payments = old?.payments ?: input.payments)
    amount(debt.amountSen)
    val was = old ?: debt
    if (was.person != debt.person || was.direction != debt.direction) for (row in book.debtRows(debt.id)) {
        val start = row.type == was.direction.start
        val called = if (row.merchant == was.person) renamed(row, debt.person, learning = false).first else row
        put(Kinds.transactions, called.copy(type = if (start) debt.direction.start else if (row.type == was.direction.back) debt.direction.back else row.type,
            note = if (start && row.note == was.direction.label) debt.direction.label else row.note, updatedAt = now))
    }
    var start = book.debtRows(debt.id).filter { it.type == debt.direction.start }
    if (accountId != null) {
        val row = start.firstOrNull()
        // The same id on every phone, so two that add the account before they sync make one row.
        if (row == null) addDebtRow(debt, debt.direction.start, debt.amountSen, debt.at, accountId, stableId("debt|${debt.id.uppercase()}"))
        else {
            start = start.drop(1)
            val moved = row.copy(amountSen = debt.amountSen, occurredAt = debt.at, accountId = accountId, updatedAt = now)
            check(moved)
            put(Kinds.transactions, moved)
        }
    }
    for (row in start) remove(Kinds.transactions, row.id)
    saveItem(DebtType, debt)
}

/** Part or all of a debt, into or out of an account, or outside Trekk. */
fun Edit.payBack(debtId: String, sen: Long, at: Long, accountId: String?) {
    val debt = book.item(DebtType, debtId) ?: throw Problem(gone)
    amount(sen)
    // ponytail: without an account it is kept inside the debt, so two phones adding one before they sync keep only the later.
    // Make payments items of their own if that ever happens.
    if (accountId != null) addDebtRow(debt, debt.direction.back, sen, at, accountId)
    else saveItem(DebtType, debt.copy(payments = debt.payments + DebtPayment(newId(), sen, at)))
}

fun Edit.removeDebtPayment(debtId: String, paymentId: String) {
    val debt = book.item(DebtType, debtId) ?: throw Problem(gone)
    saveItem(DebtType, debt.copy(payments = debt.payments.filter { it.id != paymentId }))
}

/** Rows that stay keep their link, which then means nothing, and stay out of spending and income. */
fun Edit.deleteDebt(id: String, withTransactions: Boolean) {
    if (book.item(DebtType, id) == null) throw Problem(gone)
    if (withTransactions) for (row in book.debtRows(id)) remove(Kinds.transactions, row.id)
    deleteItem(id)
}

// MARK: Bill Split

/** The row a split uses says so. */
private fun Edit.linkSplit(splitId: String?, on: String?, old: String) {
    val row = book[Kinds.transactions][on] ?: return
    if (row.extra.splitId == splitId || (splitId == null && row.extra.splitId != old)) return
    put(Kinds.transactions, row.copy(extra = row.extra.copy(splitId = splitId), updatedAt = now))
}

/** Works out everybody's part and saves. Who has paid is kept from the stored split, not from the form. */
fun Edit.saveSplit(input: BillSplit) {
    val old = book.item(SplitType, input.id)
    var split = input.copy(title = input.title.clean(), parts = input.parts.map { part ->
        part.copy(name = if (part.isMe) part.name else name(part.name), paidOutside = old?.parts?.find { it.id == part.id }?.paidOutside == true)
    })
    if (split.expenseId != null) split = split.copy(totalSen = book[Kinds.transactions][split.expenseId]
        ?.takeIf { it.status == Status.CONFIRMED && it.type == TransactionType.EXPENSE && it.extra.groupId == null }?.amountSen ?: throw Problem(noExpense))
    split = split.sharedOut()
    if (old != null) {
        val paid = old.state(book[Kinds.transactions]).refunds
        if (old.expenseId != split.expenseId && paid.isNotEmpty()) throw Problem(PeopleProblem.paidBack)
        if (paid.keys.any { id -> split.parts.none { it.id == id } }) throw Problem(PeopleProblem.stillPaid)
        if (old.expenseId != split.expenseId) linkSplit(null, old.expenseId, split.id)
    }
    linkSplit(split.id, split.expenseId, split.id)
    saveItem(SplitType, split)
}

private fun BillSplit.change(partId: String, change: (SplitPart) -> SplitPart) = copy(parts = parts.map { if (it.id == partId) change(it) else it })

/**
 * Ticks a friend. With an account their share comes in as a refund of the expense, so spending drops to the user's own
 * part; without one it is only ticked.
 */
fun Edit.markPaid(splitId: String, partId: String, accountId: String?) {
    val split = book.item(SplitType, splitId) ?: throw Problem(gone)
    val part = split.parts.find { it.id == partId } ?: throw Problem(gone)
    if (accountId == null) return saveItem(SplitType, split.change(partId) { it.copy(paidOutside = true) })
    val rows = book[Kinds.transactions]
    val expense = split.state(rows).expense ?: throw Problem(noExpense)
    val id = split.refundId(partId)
    if (id in rows) return // ticked on another phone meanwhile
    val refund = Transaction(id, TransactionType.REFUND, part.amountSen, now, accountId, categoryId = expense.categoryId, merchant = part.name, note = "Paid back",
        autoCategory = expense.categoryId?.let { false }, createdAt = now, updatedAt = now, linkedId = expense.id, extra = TransactionExtra(leftOut = expense.extra.leftOut, splitId = split.id))
    check(refund)
    put(Kinds.transactions, refund)
}

/** Takes the tick back, and the refund with it. */
fun Edit.unmarkPaid(splitId: String, partId: String) {
    val split = book.item(SplitType, splitId) ?: throw Problem(gone)
    split.state(book[Kinds.transactions]).refunds[partId]?.let { remove(Kinds.transactions, it.id) }
    saveItem(SplitType, split.change(partId) { it.copy(paidOutside = false) })
}

fun Edit.deleteSplit(id: String, withRefunds: Boolean) {
    val split = book.item(SplitType, id) ?: throw Problem(gone)
    if (withRefunds) for (row in split.state(book[Kinds.transactions]).refunds.values) remove(Kinds.transactions, row.id)
    linkSplit(null, split.expenseId, id)
    deleteItem(id)
}

// MARK: Trips

fun Edit.saveTrip(trip: Trip) = saveItem(TripType, trip.copy(name = name(trip.name), end = maxOf(trip.start, trip.end)))

fun Edit.setInTrip(tripId: String, row: Transaction, included: Boolean) =
    saveItem(TripType, (book.item(TripType, tripId) ?: throw Problem(gone)).with(row, included))

// MARK: Changes made elsewhere

/**
 * Before a transaction is edited. A debt tells its rows apart by type, and a split its refunds, so those types stay.
 * The refunds of a split follow their expense to its new category, and out of the totals.
 */
fun Edit.checkPeople(old: Transaction, new: Transaction) {
    val refunds = book.transactions.filter { it.linkedId == old.id && it.extra.splitId != null }
    if (old.type != new.type) {
        if (book.item(DebtType, old.extra.debtId) != null) throw Problem(PeopleProblem.debtRow)
        if (old.type == TransactionType.REFUND && book.item(SplitType, old.extra.splitId) != null) throw Problem(PeopleProblem.refundRow)
        if (refunds.any { book.item(SplitType, it.extra.splitId) != null }) throw Problem(PeopleProblem.paidBack)
    }
    for (refund in refunds) {
        val moved = refund.copy(categoryId = if (refund.categoryId == old.categoryId) new.categoryId else refund.categoryId,
            extra = if (old.extra.leftOut != new.extra.leftOut) refund.extra.copy(leftOut = new.extra.leftOut) else refund.extra)
        if (moved != refund) put(Kinds.transactions, moved.copy(updatedAt = now))
    }
}

/** Before a transaction is deleted. A debt whose own row goes keeps what the row said last. */
fun Edit.releasePeople(t: Transaction) {
    val debt = book.item(DebtType, t.extra.debtId) ?: return
    if (t.type != debt.direction.start || t.amountSen == null || book.debtRows(debt.id).any { it.id != t.id && it.type == t.type }) return
    saveItem(DebtType, debt.copy(amountSen = t.amountSen, at = t.occurredAt))
}

/** Why a transaction with [refund] linked to it can't be deleted. */
fun Book.refundProblem(refund: Transaction) =
    if (item(SplitType, refund.extra.splitId) == null) "A refund is linked to this transaction. Delete the refund first." else PeopleProblem.paidBack
