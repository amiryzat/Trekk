package com.amiryzat.trekk

import com.amiryzat.trekk.domain.*
import kotlin.math.abs

const val editSplitInstead = "Manage this payment in Paybacks."
private const val changed = "This split or a linked payment changed. Open the split again after syncing."

/** Payments are separate synced items. Account and category reassignments follow the actual purchase. */
fun Book.sharedBill(id: String): SharedBill? = item(SharedBillType, id)?.let { bill ->
    val row = this[Kinds.transactions][bill.expenseId]?.takeIf { it.extra.groupId == id }
    bill.copy(payments = items(BillSettlementType).filter { it.billId == id }.sortedWith(compareBy({ it.at }, { it.id })),
        accountId = if (row == null) bill.accountId else row.accountId.ifEmpty { null },
        categoryId = if (row == null) bill.categoryId else row.categoryId,
        detail = if (row == null) bill.detail else row.extra.detail, subcategoryId = if (row == null) bill.subcategoryId else row.extra.subcategoryId)
}

fun Book.canShare(row: Transaction) = row.status == Status.CONFIRMED && row.extra.leftOut != true && row.extra.matchedPayment == null &&
    !row.extra.isBetweenPeople && row.extra.splitId == null && row.linkedId == null &&
    row.subscription == null && !row.paysPlan && !isPlanRecord(row.id) &&
    row.amountSen != null && row.amountSen in 1L..Money.maxSen && account(row.accountId)?.provider?.let { it != Provider.PAYLATER } == true &&
    (row.type == TransactionType.EXPENSE || row.type == TransactionType.INCOME) &&
    transactions.none { it.linkedId == row.id }

/** With what the lender and the friends have paid of them. */
val Book.sharedBills get() = items(SharedBillType).mapNotNull { sharedBill(it.id) }

/** Match the bank movement, never an allocated share. The user always chooses. */
fun Book.billMatches(type: TransactionType, amount: Long, at: Long, account: String?, merchant: String? = null) =
    confirmed.filter { it.type == type && it.amountSen == amount && abs(it.occurredAt - at) <= 7 * 86_400_000L &&
        canShare(it) }
        .sortedWith(compareByDescending<Transaction> { it.accountId == account }.thenByDescending { !merchant.isNullOrBlank() && CategoryRules.merchantKey(merchant).let { key -> CategoryRules.merchantKey(it.merchant) == key || CategoryRules.merchantKey(it.extra.detected) == key } }
            .thenBy { abs(it.occurredAt - at) })

private fun Edit.match(type: TransactionType, amount: Long, at: Long, account: String?, merchant: String? = null): Transaction? {
    val matches = book.billMatches(type, amount, at, account, merchant)
    val answer = loggedPayment
    if (answer == null && matches.isNotEmpty()) throw LoggedPaymentFound(matches.take(4))
    if (answer.isNullOrEmpty()) return null
    return matches.find { it.id == answer } ?: throw Problem(changed)
}

fun Book.hasLinks(bill: SharedBill): Boolean {
    val rows = this[Kinds.transactions]
    val me = bill.me ?: return false
    val result = runCatching { bill.calculate() }.getOrNull() ?: return false
    val share = result.shares[me.id] ?: return false
    if (bill.expenseId == null) {
        if (me.paidSen != 0L || share != 0L) return false
    } else {
        val row = rows[bill.expenseId] ?: return false
        if (row.status != Status.CONFIRMED || row.type != TransactionType.EXPENSE || row.extra.groupId != bill.id ||
            row.extra.personalSen != share || me.paidSen > 0 && (row.amountSen != me.paidSen || row.accountId.isEmpty()) ||
            me.paidSen == 0L && (row.amountSen != share || row.accountId.isNotEmpty())) return false
    }
    return bill.payments.all { payment ->
        val row = rows[payment.transactionId]
        if (me.id != payment.from && me.id != payment.to) payment.transactionId == null
        else row?.extra?.groupId == bill.id && row.status == Status.CONFIRMED && row.accountId.isNotEmpty() && row.amountSen == payment.amountSen &&
            row.type == (if (me.id == payment.from) TransactionType.EXPENSE else TransactionType.INCOME) && row.extra.leftOut == true
    }
}

private fun Edit.requireCurrent(bill: SharedBill) {
    if (bill != book.sharedBill(bill.id) || !book.hasLinks(bill)) throw Problem(changed)
}

/** Only generated rows are removed. A linked bank entry is returned to its previous accounting treatment. */
private fun Edit.releaseBillRow(bill: SharedBill, rowId: String?, linked: Boolean) {
    if (rowId == null) return
    val row = book[Kinds.transactions][rowId]?.takeIf { it.extra.groupId == bill.id } ?: throw Problem(changed)
    if (linked) put(Kinds.transactions, row.copy(updatedAt = now, extra = row.extra.copy(groupId = null, personalSen = null, leftOut = null)))
    else {
        if (book.transactions.any { it.linkedId == row.id }) throw Problem("Remove the linked refund first.")
        remove(Kinds.transactions, row.id)
    }
}

fun Edit.saveSharedBill(input: SharedBill, previous: SharedBill? = null): String {
    if (input.payments != previous?.payments.orEmpty() || previous == null && !input.linked && input.expenseId != null) throw Problem(changed)
    if (previous != null) {
        requireCurrent(previous)
        if (input.id != previous.id || input.me?.id != previous.me?.id || input.expenseId != previous.expenseId || input.linked != previous.linked) throw Problem(changed)
    } else if (input.id in book[Kinds.items]) throw Problem(changed)
    val ledger = book.paybacks
    val bill = input.copy(payments = previous?.payments.orEmpty(), people = input.people.map { one ->
        val name = one.name.trim()
        one.copy(name = name, personId = if (one.isMe || name.isEmpty()) null else ledger.payee(name).id)
    })
    val result = bill.calculate()
    val me = bill.me ?: throw Problem("Add yourself to this split.")
    val share = result.shares.getValue(me.id)
    val paid = me.paidSen
    val old = book[Kinds.transactions][previous?.expenseId]
    val link = when {
        bill.linked -> book[Kinds.transactions][bill.expenseId]?.takeIf {
            it.type == TransactionType.EXPENSE && it.amountSen == paid && it.accountId == bill.accountId &&
                (previous?.linked == true || book.canShare(it))
        } ?: throw Problem("Your contribution must match the linked purchase. Check its amount and account.")
        paid > 0 && (old?.amountSen != paid || old.accountId != bill.accountId || old.occurredAt != bill.at) ->
            match(TransactionType.EXPENSE, paid, bill.at, bill.accountId, bill.merchant)
        else -> null
    }
    val billId = if (link != null && previous == null) stableId("linkedBill|${link.id.uppercase()}") else bill.id
    if (previous == null && billId in book[Kinds.items]) throw Problem(changed)
    val category = if (link == null) bill.categoryId else link.categoryId
    val account = if (paid == 0L) null else link?.accountId ?: bill.accountId ?: throw Problem("Choose the account you paid from.")
    if (category != null && book.category(category) == null || account != null && book.payable.none { it.id == account }) throw Problem(changed)
    val id = when {
        link != null -> link.id
        paid == 0L && share == 0L -> null
        else -> stableId("group|${bill.id.uppercase()}")
    }
    if (previous != null && previous.expenseId != id) releaseBillRow(previous, previous.expenseId, previous.linked)
    if (id != null) {
        if (link == null && old == null && id in book[Kinds.transactions]) throw Problem(changed)
        val items = bill.lines.map { ReceiptLine(it.name, it.amountSen, it.quantity) }.ifEmpty { null }
        val row = link ?: renamed(Transaction(id, TransactionType.EXPENSE, if (paid > 0) paid else share, bill.at, account.orEmpty(),
            categoryId = category, merchant = old?.merchant, note = bill.title.clean()?.takeIf { it != bill.merchant } ?: "Shared bill".takeIf { bill.merchant.isBlank() },
            source = if (bill.receipt.isEmpty()) Source.MANUAL else Source.RECEIPT, extra = (old?.extra ?: TransactionExtra()).copy(items = items).with(CategoryPick.of(category, bill)),
            createdAt = old?.createdAt ?: now, updatedAt = now), bill.merchant, learning = false).first
        val saved = row.copy(extra = row.extra.copy(groupId = billId, personalSen = share), updatedAt = now)
        if (account != null) check(saved)
        put(Kinds.transactions, saved)
    }
    saveItem(SharedBillType, bill.copy(id = billId, expenseId = id, accountId = account, categoryId = category, linked = link != null))
    return billId
}

fun Edit.settleBill(bill: SharedBill, payment: BillSettlement, accountId: String?, linkId: String? = null) {
    requireCurrent(bill)
    if (payment.billId != bill.id || payment.id in book[Kinds.items]) throw Problem(changed)
    bill.copy(payments = bill.payments + payment).calculate()
    val me = bill.me!!.id
    var transactionId: String? = null
    var linked = false
    var at = payment.at
    if (payment.from == me || payment.to == me) {
        val type = if (payment.from == me) TransactionType.EXPENSE else TransactionType.INCOME
        val link = if (linkId == null) match(type, payment.amountSen, payment.at, accountId) else book[Kinds.transactions][linkId]?.takeIf {
            book.canShare(it) && it.type == type && it.amountSen == payment.amountSen && it.accountId == accountId
        } ?: throw Problem(changed)
        linked = link != null
        at = link?.occurredAt ?: payment.at
        transactionId = link?.id ?: stableId("repayment|${payment.id.uppercase()}")
        if (!linked && transactionId in book[Kinds.transactions]) throw Problem(changed)
        val other = if (payment.from == me) payment.to else payment.from
        val row = link ?: Transaction(transactionId, type, payment.amountSen, payment.at, accountId.orEmpty(),
            merchant = bill.name(other), note = "Bill repayment", createdAt = now, updatedAt = now)
        if (book.payable.none { it.id == row.accountId }) throw Problem("Choose an account for this repayment.")
        val saved = row.copy(extra = row.extra.copy(groupId = bill.id, leftOut = true), updatedAt = now)
        check(saved)
        put(Kinds.transactions, saved)
    }
    if (transactionId == null && linkId != null) throw Problem(changed)
    val paymentId = if (linked) stableId("linkedPayment|${transactionId!!.uppercase()}") else payment.id
    if (paymentId in book[Kinds.items]) throw Problem(changed)
    saveItem(BillSettlementType, payment.copy(id = paymentId, at = at, transactionId = transactionId, linked = linked))
}

fun Edit.undoSettlement(bill: SharedBill, payment: BillSettlement) {
    requireCurrent(bill)
    if (payment !in bill.payments) throw Problem(changed)
    releaseBillRow(bill, payment.transactionId, payment.linked)
    deleteItem(payment.id)
}

fun Edit.deleteSharedBill(bill: SharedBill) {
    requireCurrent(bill)
    if (bill.payments.isNotEmpty()) throw Problem("Undo repayments before deleting this split.")
    releaseBillRow(bill, bill.expenseId, bill.linked)
    deleteItem(bill.id)
}
