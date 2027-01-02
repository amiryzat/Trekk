package com.amiryzat.trekk

import android.database.sqlite.SQLiteDatabase
import com.amiryzat.trekk.domain.*
import org.json.JSONArray
import org.json.JSONObject

// Debts and bill splits: how they are written, and what can be changed. The same rules as PeopleRepository.swift; change
// both. Money that moves is always an ordinary transaction, written in the same save as the debt or split it belongs to.

private const val gone = "That item no longer exists."
private const val noExpense = "That expense no longer exists."

private fun <T> JSONObject.each(key: String, read: JSONObject.() -> T): List<T> = optJSONArray(key).list().map { (it as JSONObject).read() }
private fun <T> JSONObject.putEach(key: String, values: List<T>, write: JSONObject.(T) -> Unit) { if (values.isNotEmpty()) put(key, JSONArray(values.map { JSONObject().apply { write(it) } })) }
private fun JSONObject.ids(key: String) = texts(key).orEmpty().map { it.lowercase() }
private fun JSONObject.putIds(key: String, ids: List<String>) { if (ids.isNotEmpty()) put(key, JSONArray(ids.map { it.uppercase() })) }
private fun JSONObject.putSen(key: String, sen: Long) { if (sen != 0L) put(key, sen) }

val DebtType = ItemType<Debt>("debt", {
    put("person", it.person); put("direction", it.direction.wire); put("amountSen", it.amountSen); put("date", apple(it.at)); putDay("dueDate", it.due); putOpt("note", it.note); putId("personID", it.personId)
    putEach("payments", it.payments) { p -> putId("id", p.id); put("amountSen", p.amountSen); put("date", apple(p.at)) }
}, { id -> Debt(id, getString("person"), fromWire<Direction>(text("direction"))!!, getLong("amountSen"), appleMs("date"), appleDay("dueDate"), text("note"),
    each("payments") { DebtPayment(id("id")!!, getLong("amountSen"), appleMs("date")) }, id("personID")) })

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

/** One item by id, or null. */
fun <T : Record> Book.item(type: ItemType<T>, id: String?): T? = id?.let { this[Kinds.items][it] }?.takeIf { it.kind == type.kind }
    ?.let { runCatching { type.read(JSONObject(it.data), it.id) }.getOrNull() }

private fun name(text: String): String { NameRules.problem(text)?.let { throw Problem(it) }; return text.trim() }
private fun amount(sen: Long) {
    if (sen <= 0) throw Problem("Amount must be above RM0.00.")
    if (sen > Money.maxSen) throw Problem("Amount is too large.")
}

// MARK: Paybacks

/** Finance with one of the subcategories Paybacks fills in. */
private fun Book.financePick(detail: String) = categories.pick("Finance", detail)

/** A payment that is already in Transactions, such as one a bank alert logged, when it can still become a part of Paybacks. */
private fun Edit.freeRow(id: String, type: TransactionType) = book[Kinds.transactions][id]?.takeIf { it.type == type && book.canShare(it) } ?: throw Problem("That transaction changed. Choose it again.")

/** From now on it only moves its account. */
private fun Edit.link(row: Transaction, detail: String, change: (TransactionExtra) -> TransactionExtra) {
    val pick = book.financePick(detail)
    val sorted = if (pick == null) row else row.with(pick).copy(autoCategory = false)
    val before = row.pick.takeIf { it.categoryId != null && row.autoCategory != true }
    put(Kinds.transactions, sorted.copy(extra = change(sorted.extra.copy(leftOut = true, linkedPerson = true, before = before, notPayback = null)), updatedAt = now))
}

/** It counts normally again, and Trekk doesn't link it by itself any more. */
private fun Edit.unlink(row: Transaction) {
    val free = row.copy(extra = row.extra.copy(leftOut = null, linkedPerson = null, personId = null, person = null, debtId = null, before = null, notPayback = true), updatedAt = now)
    put(Kinds.transactions, if (free.extra.detail != CategoryRules.repayment && free.extra.detail != CategoryRules.lending) free else {
        val before = row.extra.before?.takeIf { old -> book.categories.any { it.id == old.categoryId } }
        val pick = before ?: book.suggestCategory(free.detectedName, free.type ?: TransactionType.EXPENSE, free.note)
        free.with(pick).copy(autoCategory = pick?.let { before == null })
    })
}

/** What one of them paid the other, for whatever is open between them: a payment that is in Transactions already, a new one in an account, or one outside Trekk. */
fun Edit.settleUp(person: String, incoming: Boolean, sen: Long, at: Long, accountId: String?, transactionId: String? = null) {
    val payee = book.paybacks.payee(name(person))
    val type = if (incoming) TransactionType.INCOME else TransactionType.EXPENSE
    if (transactionId != null) return link(freeRow(transactionId, type), CategoryRules.repayment) { it.copy(personId = payee.id, person = payee.name) }
    amount(sen)
    if (accountId == null) return saveItem(PersonPaymentType, PersonPayment(newId(), payee.id, payee.name, incoming, sen, at))
    val row = Transaction(newId(), type, sen, at, accountId, merchant = payee.name, note = "Paid back", createdAt = now, updatedAt = now,
        extra = TransactionExtra(leftOut = true, personId = payee.id, person = payee.name)).sorted(book.financePick(CategoryRules.repayment))
    check(row)
    put(Kinds.transactions, row)
}

// MARK: The bank's alerts

/** The bank's payments of the last week that may belong to somebody in Paybacks ([PaybackMatch]). */
fun Book.paybackMatches(now: Long): List<PaybackMatch.Match> {
    val fresh = confirmed.filter { it.source == Source.NOTIFICATION && it.extra.notPayback != true && it.occurredAt > now - 7 * PaybackMatch.dayMs && canShare(it) }
    return if (fresh.isEmpty()) emptyList() else PaybackMatch.find(fresh, paybacks, items(PersonPaymentType), confirmed)
}

private const val untoldPaybacksKey = "paybacks.untold"

/** Links the payments that surely paid somebody back. Runs after every alert and sync and when Trekk opens, because what it pays can be recorded last. */
fun Edit.matchPaybacks(): List<String> {
    val linked = mutableListOf<String>()
    while (true) {
        val match = book.paybackMatches(now).firstOrNull { it.sure } ?: break
        // Never in the way of logging or a sync.
        try { settleUp(match.person.name, match.incoming, 0, 0, null, match.payment.id) } catch (_: Problem) { break }
        linked += match.payment.id
    }
    if (linked.isNotEmpty()) db.setMeta(untoldPaybacksKey, (db.meta(untoldPaybacksKey).orEmpty().split(",").filter { it.isNotEmpty() } + linked).joinToString(","))
    return linked
}

/** Those Trekk linked by itself, until this phone has told the user. */
fun SQLiteDatabase.untoldPaybacks(book: Book): List<Transaction> = meta(untoldPaybacksKey).orEmpty().split(",").mapNotNull { book[Kinds.transactions][it] }
    .filter { it.extra.personId != null && it.extra.linkedPerson == true }

fun Edit.toldPaybacks(ids: List<String>) = db.setMeta(untoldPaybacksKey, db.meta(untoldPaybacksKey).orEmpty().split(",").filter { it.isNotEmpty() && it !in ids }.joinToString(","))

fun Edit.undoPaybacks(ids: List<String>) {
    for (row in db.untoldPaybacks(book)) if (row.id in ids) unlink(row)
    toldPaybacks(ids)
}

/** The user's answer to a question of [PaybackMatch]. Yes links the payment, and its name teaches Trekk who that is. */
fun Edit.answerPayback(match: PaybackMatch.Match, yes: Boolean) {
    val row = book[Kinds.transactions][match.payment.id]?.takeIf(book::canShare) ?: return
    if (!yes) return put(Kinds.transactions, row.copy(extra = row.extra.copy(notPayback = true), updatedAt = now))
    val typed = book[Kinds.transactions][match.recorded]
    if (typed == null) {
        if (match.recorded in book[Kinds.items]) deleteItem(match.recorded!!)
        return settleUp(match.person.name, match.incoming, 0, 0, null, row.id)
    }
    // Loans, splits and repayments point at the user's own row, so that one stays and takes the bank's name.
    put(Kinds.transactions, typed.copy(method = typed.method ?: row.method, extra = typed.extra.copy(detected = row.detectedName ?: typed.merchant ?: match.person.name, renamed = true,
        linkedPerson = if (typed.extra.groupId == null) true else typed.extra.linkedPerson), updatedAt = now))
    // Discarded, not deleted: its text is kept for the parsers.
    put(Kinds.transactions, row.copy(status = Status.DISCARDED, reviewReason = PaybackMatch.sameReason, updatedAt = now))
}

private fun Transaction.sorted(pick: CategoryPick?) = with(pick).copy(autoCategory = pick?.let { false })

/** The name in every record. One that somebody else has makes them one person. */
fun Edit.renamePerson(person: Payee, to: String) {
    val name = name(to)
    val known = book.paybacks.people.firstOrNull { it.id != person.id && NameRules.fold(it.name) == NameRules.fold(name) }
    val id = known?.id ?: person.id
    val loans = mutableSetOf<String>()
    for (debt in book.items(DebtType)) if ((debt.personId ?: PaybackLedger.idOf(debt.person)) == person.id) {
        loans += debt.id
        saveItem(DebtType, debt.copy(personId = id, person = name))
    }
    for (bill in book.items(SharedBillType)) {
        val people = bill.people.map { if (!it.isMe && (it.personId ?: PaybackLedger.idOf(it.name)) == person.id) it.copy(personId = id, name = name) else it }
        if (people != bill.people) saveItem(SharedBillType, bill.copy(people = people))
    }
    for (payment in book.items(PersonPaymentType)) if (payment.personId == person.id) saveItem(PersonPaymentType, payment.copy(personId = id, person = name))
    for (row in book.transactions) if (row.extra.personId == person.id || row.extra.debtId in loans) {
        val moved = if (row.extra.personId == null) row else row.copy(extra = row.extra.copy(personId = id, person = name))
        put(Kinds.transactions, (if (moved.merchant == person.name) renamed(moved, name, learning = false).first else moved).copy(updatedAt = now))
    }
}

/** Takes one thing out of a person's history. A transaction that was there before stays and counts again. */
fun Edit.removeEntry(entry: PaybackLedger.Entry) {
    val row = entry.transaction?.let { book[Kinds.transactions][it.id] }
    if (entry.isPayment && row?.extra?.linkedPerson == true) return unlink(row)
    fun bill(id: String) = book.sharedBill(id) ?: throw Problem(gone)
    when (val source = entry.source) {
        is PaybackLedger.Source.Loan -> deleteDebt(source.debt.id, true)
        is PaybackLedger.Source.Bill -> deleteSharedBill(bill(source.bill.id))
        is PaybackLedger.Source.BillPayment -> undoSettlement(bill(source.payment.billId), source.payment)
        is PaybackLedger.Source.Payment -> deleteItem(source.payment.id)
        is PaybackLedger.Source.LoanPayment -> if (row != null) deleteTransaction(row.id) else removeDebtPayment(source.debt.id, entry.id)
        PaybackLedger.Source.Row -> deleteTransaction(row?.id ?: throw Problem(gone))
    }
}

private fun Book.debtRows(id: String) = confirmed.filter { it.extra.debtId == id }.sortedWith(compareBy({ it.createdAt }, { it.id }))

private fun Edit.addDebtRow(debt: Debt, type: TransactionType, sen: Long, at: Long, accountId: String, id: String = newId()) {
    val starts = type == debt.direction.start
    val row = Transaction(id, type, sen, at, accountId, merchant = debt.person, note = if (starts) debt.direction.label else "Paid back",
        createdAt = now, updatedAt = now, extra = TransactionExtra(leftOut = true, debtId = debt.id)).sorted(book.financePick(if (starts) CategoryRules.lending else CategoryRules.repayment))
    check(row)
    put(Kinds.transactions, row)
}

/**
 * Adds a debt or saves an edit. With an account, the money moves there as a row that is neither spending nor income;
 * without one, a row from before the edit is removed. [transactionId]: the money that moved is in Transactions already.
 */
fun Edit.saveDebt(input: Debt, accountId: String?, transactionId: String? = null) {
    val old = book.item(DebtType, input.id)
    val payee = book.paybacks.payee(name(input.person))
    // A payment recorded while the form was open stays.
    val debt = input.copy(person = payee.name, personId = payee.id, note = input.note.clean(), payments = old?.payments ?: input.payments)
    amount(debt.amountSen)
    val was = old ?: debt
    // One that was there before belongs to the user's bank: its money and direction stay.
    book.debtRows(debt.id).firstOrNull { it.extra.linkedPerson == true && it.type == was.direction.start }?.let { linked ->
        if (was.direction != debt.direction) throw Problem(PeopleProblem.debtRow)
        if (was.person != debt.person) for (row in book.debtRows(debt.id)) if (row.merchant == was.person) put(Kinds.transactions, renamed(row, debt.person, learning = false).first.copy(updatedAt = now))
        return saveItem(DebtType, debt.copy(amountSen = linked.amountSen ?: debt.amountSen, at = linked.occurredAt))
    }
    if (transactionId != null) {
        val row = freeRow(transactionId, debt.direction.start)
        for (before in book.debtRows(debt.id)) if (before.type == debt.direction.start) remove(Kinds.transactions, before.id)
        link(row, CategoryRules.lending) { it.copy(debtId = debt.id) }
        return saveItem(DebtType, debt.copy(amountSen = row.amountSen ?: debt.amountSen, at = row.occurredAt))
    }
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

/** Part or all of this debt, into or out of an account, or outside Trekk. [settleUp] is for whatever is open. */
fun Edit.payBack(debtId: String, sen: Long, at: Long, accountId: String?, transactionId: String? = null) {
    val debt = book.item(DebtType, debtId) ?: throw Problem(gone)
    if (transactionId != null) return link(freeRow(transactionId, debt.direction.back), CategoryRules.repayment) { it.copy(debtId = debt.id) }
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

/** Rows that stay keep their link, which then means nothing, and stay out of spending and income. Those that were there before the debt always stay, and count again. */
fun Edit.deleteDebt(id: String, withTransactions: Boolean) {
    if (book.item(DebtType, id) == null) throw Problem(gone)
    for (row in book.debtRows(id)) if (row.extra.linkedPerson == true) unlink(row) else if (withTransactions) remove(Kinds.transactions, row.id)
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
        autoCategory = expense.categoryId?.let { false }, createdAt = now, updatedAt = now, linkedId = expense.id, extra = TransactionExtra(leftOut = expense.extra.leftOut, splitId = split.id).with(expense.pick))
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

// MARK: Changes made elsewhere

/**
 * Before a transaction is edited. A debt tells its rows apart by type, and a split its refunds, so those types stay.
 * The refunds of a split follow their expense to its new category, and out of the totals.
 */
fun Edit.checkPeople(old: Transaction, new: Transaction) {
    val refunds = book.transactions.filter { it.linkedId == old.id && it.extra.splitId != null }
    if (old.type != new.type) {
        if (old.extra.personId != null || book.item(DebtType, old.extra.debtId) != null) throw Problem(PeopleProblem.debtRow)
        if (old.type == TransactionType.REFUND && book.item(SplitType, old.extra.splitId) != null) throw Problem(PeopleProblem.refundRow)
        if (refunds.any { book.item(SplitType, it.extra.splitId) != null }) throw Problem(PeopleProblem.paidBack)
    }
    for (refund in refunds) {
        val moved = (if (refund.pick == old.pick) refund.with(new.pick) else refund).let { if (old.extra.leftOut != new.extra.leftOut) it.copy(extra = it.extra.copy(leftOut = new.extra.leftOut)) else it }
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
