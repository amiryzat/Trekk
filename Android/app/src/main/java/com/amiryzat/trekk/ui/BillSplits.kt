package com.amiryzat.trekk.ui

import androidx.compose.foundation.clickable
import androidx.compose.material3.Icon
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.draw.clip
import androidx.compose.foundation.shape.RoundedCornerShape
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Intent
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import com.amiryzat.trekk.*
import com.amiryzat.trekk.R
import com.amiryzat.trekk.domain.*
import kotlin.math.abs

internal val SharedBill.label get() = title.ifBlank { merchant.ifBlank { "Shared bill" } }
internal fun SharedBill.label(id: String) = name(id).ifBlank { "Person ${people.indexOfFirst { it.id == id } + 1}" }
internal fun SharedBill.route(from: String, to: String) = "${label(from)} → ${label(to)}"

@Composable
fun BillLink() {
    val book = LocalBook.current
    val ui = LocalUi.current
    val balances = remember(book) {
        book.confirmed.filter { it.extra.groupId != null }.groupBy { it.extra.groupId }.values.map { rows -> rows.sumOf { it.billPositionSen } }
    }
    val status = listOfNotNull(balances.filter { it > 0 }.sum().takeIf { it != 0L }?.let { "Owed to you ${Money.format(it)}" },
        balances.filter { it < 0 }.sum().takeIf { it != 0L }?.let { "You owe ${Money.format(-it)}" })
    CardRow(R.drawable.ic_restaurant, "Bill Splits", status.joinToString(" · ").ifEmpty { "Scan a receipt or share a payment" }) { ui.push { BillSplitPage() } }
}

@Composable
fun TransactionSplitActions(row: Transaction) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val options = remember(book, row) {
        book.items(SharedBillType).mapNotNull { book.sharedBill(it.id) }.flatMap { bill ->
            runCatching { bill.calculate() }.getOrNull()?.dues.orEmpty().filter { due ->
                val mine = if (row.type == TransactionType.INCOME) due.to else due.from
                mine == bill.me?.id && row.amountSen!! <= due.amountSen
            }.map { bill to it }
        }
    }
    if (row.type == TransactionType.EXPENSE) FormRow(Modifier.clickable(role = Role.Button) { ui.push(form = true) { BillEditor(expense = row) } }) {
        Text("Split this transaction", Modifier.weight(1f), style = F.body, color = c.text)
        Icon(painterResource(R.drawable.ic_chevron_right), null, Modifier.size(20.dp), c.muted)
    }
    for ((bill, due) in options) ActionRow("Repayment · ${bill.label} · ${bill.route(due.from, due.to)}") {
        ui.push(form = true) { SettlementForm(bill, due, row) }
    }
}

@Composable
fun BillSplitPage(focus: String? = null) {
    val ui = LocalUi.current
    val book = LocalBook.current
    var expanded by remember { mutableStateOf(focus) }
    val groups = remember(book) {
        book.items(SharedBillType).mapNotNull { book.sharedBill(it.id) }.sortedByDescending { it.at }
            .map { it to runCatching { it.calculate() }.getOrNull() }.groupBy { it.second?.dues?.isEmpty() == true }
    }
    val earlier = book.items(SplitType).isNotEmpty()
    fun edit(receipt: SplitReceipt? = null, expense: Transaction? = null) {
        ui.push(form = true) { BillEditor(scan = receipt, expense = expense, saved = { expanded = it }) }
    }
    Page("Bill Splits") {
        item {
            BigButton("Scan receipt", icon = R.drawable.ic_document_scanner) {
                ui.push { SplitReceiptScan(ui::back) { ui.back(); edit(receipt = it) } }
            }
        }
        item {
            Section {
                ActionRow("New split", icon = R.drawable.ic_add) { edit() }
                ActionRow("Split existing transaction", icon = R.drawable.ic_restaurant) {
                    ui.push {
                        val now = LocalBook.current
                        val rows = remember(now) { now.confirmed.filter { it.type == TransactionType.EXPENSE && now.canShare(it) } }
                        SpendingPicker("Choose an expense", rows, isOn = { false }) { ui.back(); edit(expense = it) }
                    }
                }
                if (earlier) ActionRow("Earlier splits") { ui.push { LegacySplits() } }
            }
        }
        if (focus != null && groups.values.flatten().none { it.first.id == focus }) item { Notice("The linked split is missing. Sync before making another payment.") }
        if (groups.isEmpty() && !earlier) emptyBelow("No splits yet", R.drawable.ic_restaurant)
        for (done in listOf(false, true)) {
            val bills = groups[done].orEmpty().sortedByDescending { it.first.id == focus }
            if (bills.isNotEmpty()) item { Heading(if (done) "Completed" else "Outstanding") }
            items(bills, { it.first.id }) { (bill, result) ->
                val open = expanded == bill.id
                val mine = result?.net?.get(bill.me?.id) ?: 0
                val status = when {
                    result == null -> "Check this split"
                    done -> "Everyone settled"
                    mine == 0L -> "Your share settled"
                    mine > 0 -> "Awaiting ${Money.format(mine)}"
                    else -> "You owe ${Money.format(-mine)}"
                }
                Column(Modifier.movingCard(20.dp).clip(RoundedCornerShape(20.dp))) {
                    CardRow(if (done) R.drawable.ic_check_circle_fill else R.drawable.ic_restaurant, bill.label, "${Ledger.day(bill.at).dayText} · ${bill.method.label}",
                        amount = Money.format(bill.totalSen), caption = status, highlighted = open, grouped = true) { expanded = if (open) null else bill.id }
                    Folds(open) { Column {
                        if (result == null || !book.hasLinks(bill)) Box(Modifier.padding(14.dp)) { Notice("A linked payment is missing or changed. Sync to check this split before editing.") }
                        else BillDetails(bill, result)
                    } }
                }
            }
        }
    }
}

@Composable
private fun BillDetails(bill: SharedBill, result: BillResult) {
    val ui = LocalUi.current
    val book = LocalBook.current
    var deleting by remember { mutableStateOf(false) }
    var undo by remember { mutableStateOf<BillSettlement?>(null) }
    var detail by remember { mutableStateOf<String?>(null) }
    val payers = bill.people.filter { it.paidSen > 0 }
    if (bill.merchant.isNotBlank() && bill.merchant != bill.label) ValueRow("Merchant", bill.merchant)
    for (p in payers) ValueRow("Paid by ${bill.label(p.id)}", Money.format(p.paidSen))
    bill.accountId?.let { ValueRow("Paid from", book.account(it)?.name.orEmpty()) }
    bill.categoryId?.let { ValueRow("Category", book.category(it)?.label(bill).orEmpty()) }
    FormText("Individual shares", style = F.headline)
    for (p in bill.people) {
        val lines = result.breakdown[p.id].orEmpty()
        val open = detail == p.id
        ValueRow(bill.label(p.id) + if (lines.isEmpty()) "" else if (open) "  ▴" else "  ▾", Money.format(result.shares.getValue(p.id)), true,
            if (lines.isEmpty()) null else { { detail = if (open) null else p.id } })
        if (open) for (line in lines) ValueRow(line.name + (line.quantity?.takeIf { it > 1 }?.let { " × $it" } ?: ""), Money.format(line.amountSen))
    }
    if (bill.payments.isNotEmpty()) {
        FormText("Payments recorded", style = F.headline)
        for (p in bill.payments) {
            ValueRow("${bill.route(p.from, p.to)} · ${Ledger.day(p.at).dayText}", Money.format(p.amountSen))
            ActionRow("Undo repayment", icon = R.drawable.ic_undo) { undo = p }
        }
    }
    if (result.dues.isNotEmpty()) {
        ValueRow(if (bill.payments.isEmpty()) "Unpaid" else "Still owed", Money.format(result.dues.sumOf { it.amountSen }), true)
        for (due in result.dues) ActionRow("${bill.route(due.from, due.to)} · ${Money.format(due.amountSen)}") {
            ui.push(form = true) { SettlementForm(bill, due) }
        }
        ActionRow("Record repayment", icon = R.drawable.ic_add) { ui.push(form = true) { SettlementForm(bill, result.dues.first()) } }
    } else FormText("Everyone settled", color = c.income)
    Rows {
        ActionRow("Share breakdown", icon = R.drawable.ic_ios_share) { ui.push { BillShare(bill) } }
        ActionRow("Edit split", icon = R.drawable.ic_edit_square) { ui.push(form = true) { BillEditor(previous = bill) } }
        if (bill.payments.isEmpty()) ActionRow("Delete split", color = c.error, icon = R.drawable.ic_delete) { deleting = true }
    }
    if (deleting) Ask("Delete this split?", if (bill.linked) "The original payment stays and counts in full again." else "This also removes the expense created by this split.",
        "Delete", close = { deleting = false }) { ui.write { deleteSharedBill(bill) } }
    undo?.let { payment ->
        Ask("Undo ${Money.format(payment.amountSen)}?", bill.route(payment.from, payment.to) + "\n" + when {
            payment.linked -> "The original transaction stays and counts again."
            payment.transactionId != null -> "The account entry will also be reversed."
            else -> "Only this group's balances change."
        }, "Undo", close = { undo = null }) { ui.write { undoSettlement(bill, payment) } }
    }
}

@Composable
private fun SettlementForm(bill: SharedBill, due: BillDue, row: Transaction? = null) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val me = bill.me!!.id
    var from by remember { mutableStateOf(due.from) }
    var to by remember { mutableStateOf(due.to) }
    var account by remember { mutableStateOf(row?.accountId ?: bill.accountId ?: book.payable.firstOrNull()?.id) }
    var date by remember { mutableLongStateOf(row?.occurredAt ?: System.currentTimeMillis()) }
    var amount by remember { mutableStateOf(Money.plain(row?.amountSen ?: due.amountSen)) }
    var confirm by remember { mutableStateOf(false) }
    val payment = remember(from, to, amount, date) { BillSettlement(billId = bill.id, from = from, to = to, amountSen = Money.parse(amount) ?: 0, at = date) }
    val next = remember(payment) { runCatching { bill.copy(payments = bill.payments + payment).calculate() } }
    val message = next.getOrNull()?.let(bill::outstanding)
    fun save() = ui.save { settleBill(bill, payment, account, row?.id) }
    val asking = rememberAsking()
    FormPage("Record repayment", onSave = {
        val why = next.exceptionOrNull()?.message.orEmpty()
        if (from == to) asking.ask(Spot.PERSON, why.ifEmpty { "Choose two different people." })
        else if (payment.amountSen <= 0) asking.ask(Spot.AMOUNT, "Enter an amount.")
        else if (row == null && (me == from || me == to) && account == null) asking.ask(Spot.ACCOUNT, "Choose an account.")
        else if (message == null) asking.ask(Spot.SUMMARY, why)
        else if (row != null || payment.amountSen > due.amountSen || from != due.from || to != due.to) confirm = true
        else save()
    }) {
        Section(bill.label) {
            if (row != null) {
                ValueRow(bill.route(from, to), Money.format(payment.amountSen))
                ValueRow("Link transaction", row.title(null))
                ValueRow("Account", book.account(account)?.name.orEmpty())
            } else {
                Picker("Paid by", bill.people.map { it.id }, from, bill::label) { from = it }
                Asked(asking, Spot.PERSON, listOf(from, to)) { Picker("Received by", bill.people.map { it.id }, to, bill::label) { to = it } }
                Asked(asking, Spot.AMOUNT, amount) { MoneyRow(amount, "Repayment") { amount = it } }
                MomentRow("Date", date) { date = it }
                if (me == from || me == to) Asked(asking, Spot.ACCOUNT, account) { AccountPicker(if (me == from) "Paid from" else "Received in", book.payable, account) { account = it } }
                else FormText("Your accounts stay unchanged.", style = F.caption)
            }
        }
        Section("After payment") { FormText(message ?: next.exceptionOrNull()?.message.orEmpty()); Asked(asking, Spot.SUMMARY, payment) {} }
    }
    if (confirm) Ask("Confirm repayment?", message.orEmpty(), "Record", false, { confirm = false }, ::save)
}

internal fun SharedBill.outstanding(result: BillResult) = result.dues.joinToString("\n") {
    "${route(it.from, it.to)} · ${Money.format(it.amountSen)}"
}.ifEmpty { "Everyone settled" }

@Composable
private fun BillShare(bill: SharedBill) {
    val context = LocalContext.current
    val ui = LocalUi.current
    var choice by remember { mutableStateOf("full") }
    val message = remember(choice) { bill.shareText(summary = choice == "short", person = choice.takeUnless { it == "full" || it == "short" }) }
    fun share(whatsApp: Boolean) {
        val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, message)
        try {
            context.startActivity(if (whatsApp) send.setPackage("com.whatsapp") else Intent.createChooser(send, null))
        } catch (_: ActivityNotFoundException) {
            ui.problem = "App unavailable" to "Choose another app with Share."
        }
    }
    Page("Share breakdown") {
        item {
            Section {
                Picker("Include", listOf("full", "short") + bill.people.map { it.id }, choice, {
                    when (it) { "full" -> "All items"; "short" -> "Payment summary"; else -> bill.label(it) }
                }) { choice = it }
                Text(message, Modifier.padding(16.dp), style = F.body, color = c.text)
            }
        }
        item {
            Section {
                ActionRow("Share", icon = R.drawable.ic_ios_share) { share(false) }
                ActionRow("WhatsApp") { share(true) }
                ActionRow("Copy to clipboard") { context.getSystemService(ClipboardManager::class.java).setPrimaryClip(ClipData.newPlainText("Bill split", message)) }
            }
        }
    }
}
