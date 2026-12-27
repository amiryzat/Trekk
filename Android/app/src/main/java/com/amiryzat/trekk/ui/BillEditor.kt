package com.amiryzat.trekk.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.amiryzat.trekk.*
import com.amiryzat.trekk.R
import com.amiryzat.trekk.domain.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONObject
import kotlin.math.abs

private fun Book.newBill(scan: SplitReceipt?, row: Transaction?): SharedBill {
    val total = row?.amountSen ?: scan?.totalSen ?: 0L
    val recorded = row?.extra?.items.orEmpty()
    val lines = scan?.items?.map { BillLine(name = it.name, quantity = it.quantity, unitSen = it.unitSen, discountSen = it.discountSen) }
        ?: recorded.filter { it.amountSen >= 0 }.map {
            val qty = it.quantity?.takeIf { n -> n > 0 && it.amountSen % n == 0L } ?: 1
            BillLine(name = it.name, quantity = qty, unitSen = it.amountSen / qty)
        }
    val charges = scan?.changes?.map { BillCharge(name = it.name, amountSen = it.amountSen, included = it.included) }
        ?: recorded.filter { it.amountSen < 0 }.map { BillCharge(name = it.name, amountSen = it.amountSen) }
    val merchant = row?.merchant ?: scan?.merchant.orEmpty()
    val pick = if (row != null) row.pick else AlertPipeline.suggestCategory(merchant, transactions, categories) ?: CategoryPick()
    return SharedBill(title = row?.note.orEmpty(), merchant = merchant, totalSen = total, lines = lines, charges = charges,
        receipt = scan?.receipt.orEmpty(), method = if (lines.isEmpty()) BillMethod.EQUAL else BillMethod.ITEMS,
        at = row?.occurredAt ?: scan?.date?.atZone(Ledger.zone)?.toInstant()?.toEpochMilli() ?: System.currentTimeMillis(),
        people = listOf(BillPerson(name = "Me", isMe = true, paidSen = total)),
        categoryId = pick.categoryId, detail = pick.detail, subcategoryId = pick.subcategoryId,
        accountId = row?.accountId ?: payable.firstOrNull()?.id, expenseId = row?.id, linked = row != null)
}

private fun SharedBill.json() = JSONObject().put("id", id).also { SharedBillType.write(it, this) }

private fun SharedBill.with(person: BillPerson) = copy(people = people.map { if (it.id == person.id) person else it })
private fun SharedBill.with(line: BillLine) = copy(lines = lines.map { if (it.id == line.id) line else it })
private fun SharedBill.with(charge: BillCharge) = copy(charges = charges.map { if (it.id == charge.id) charge else it })
private fun SharedBill.without(id: String) = copy(people = people.filter { it.id != id },
    lines = lines.map { it.copy(weights = it.weights - id) }, charges = charges.map { it.copy(people = it.people - id, manual = it.manual - id) })
private fun SharedBill.paidBy(id: String, total: Long = totalSen) =
    copy(totalSen = total, people = people.map { it.copy(paidSen = if (it.id == id) total else 0) })

private fun Book.recentPeople(): List<BillPerson> {
    val recent = items(SharedBillType).sortedByDescending { this[Kinds.items][it.id]?.updatedAt }.flatMap { it.people }
        .filterNot { it.isMe }.distinctBy { it.id }.map { BillPerson(id = it.id, name = it.name, favourite = it.favourite) }
    val names = (items(DebtType).asReversed().map { it.person } + items(SplitType).flatMap { it.parts }.filterNot { it.isMe }.map { it.name }).distinct()
    return recent.sortedByDescending { it.favourite } + names.filter { name -> recent.none { it.name == name } }.map { BillPerson(name = it) }
}

@Composable
fun BillEditor(previous: SharedBill? = null, expense: Transaction? = null, scan: SplitReceipt? = null, saved: (String) -> Unit = {}) {
    val ui = LocalUi.current
    val screen = LocalScreen.current
    val prefs = ui.settings
    val book = LocalBook.current
    val recent = remember(book) { book.recentPeople() }
    val start = remember { previous ?: book.newBill(scan, expense) }
    val key = "trekk.billForm.${previous?.id ?: expense?.id ?: "new"}"
    val draft = remember {
        runCatching { JSONObject(prefs.getString(key, null)!!).run {
            SharedBillType.read(this, getString("id")).copy(payments = start.payments) to optString("payer")
        } }.getOrNull()
    }
    var replacing by remember { mutableStateOf(scan != null && draft != null) }
    var bill by remember { mutableStateOf(draft?.first ?: start) }
    var payer by remember { mutableStateOf(draft?.second ?: start.people.singleOrNull { it.paidSen > 0 }?.id ?: if (start.totalSen == 0L) start.me!!.id else "") }
    val multiple = payer.isEmpty()
    val changed = bill != start || scan != null || multiple && start.people.count { it.paidSen != 0L } == 1
    var closing by remember { mutableStateOf(false) }
    var discard by remember { mutableStateOf(false) }
    var reconcile by remember { mutableStateOf<String?>(null) }
    fun close() { if (changed) discard = true else ui.close(screen) }
    fun finish() { closing = true; prefs.edit().remove(key).apply(); ui.close(screen) }
    BackHandler(changed && ui.top === screen, ::close)
    LaunchedEffect(bill, payer, closing) {
        if (!closing) {
            val text = if (!changed) null else withContext(Dispatchers.Default) { bill.json().put("payer", payer).toString() }
            if (!closing) prefs.edit().putString(key, text).apply()
        }
    }
    val preview = remember(bill) { runCatching { bill.calculate(partial = true) } }
    val strict = remember(bill) { runCatching { bill.calculate() } }
    fun save() {
        val input = bill
        ui.write(then = { id -> finish(); saved(id) }) { saveSharedBill(input, previous) }
    }
    fun submit() {
        val result = strict.getOrNull()
        if (result == null) ui.problem = "Check the split" to strict.exceptionOrNull()?.message.orEmpty()
        else if (previous != null && previous != bill && (previous.payments.isNotEmpty() || previous.me?.paidSen != bill.me?.paidSen || previous.accountId != bill.accountId)) {
            val before = previous.calculate()
            reconcile = "Payments stay recorded. Check any new balances or refunds.\n\nBefore\n${previous.outstanding(before)}\n\nAfter\n${bill.outstanding(result)}\n\nYou paid ${Money.format(bill.me!!.paidSen)} · Your share ${Money.format(result.shares.getValue(bill.me!!.id))}"
        } else save()
    }
    fun total(amount: Long) { bill = if (multiple) bill.copy(totalSen = amount) else bill.paidBy(payer, amount) }
    var removing by remember { mutableStateOf<BillPerson?>(null) }
    var more by remember { mutableStateOf(false) }
    FormPage(if (previous == null) "New split" else "Edit split", onSave = ::submit, close = ::close) {
        Section("Bill") {
            InputRow(bill.title, "Title") { bill = bill.copy(title = it) }
            InputRow(bill.merchant, "Merchant") { bill = bill.copy(merchant = it) }
            Amount("Total", bill.totalSen, change = ::total)
            MomentRow("Date", bill.at) { bill = bill.copy(at = it) }
            if (bill.linked) ValueRow("Linked expense", Money.format(book[Kinds.transactions][bill.expenseId]?.amountSen ?: 0))
            else CategoryPicker(CategoryPick.of(bill.categoryId, bill)) { bill = bill.copy(categoryId = it.categoryId, detail = it.detail, subcategoryId = it.subcategoryId) }
            if (scan != null || bill.receipt.isNotEmpty()) InputRow(bill.receipt, "Receipt details", 4) { bill = bill.copy(receipt = it) }
        }
        Section("People") {
            for (p in bill.people) key(p.id) {
                FormRow {
                    Input(p.name, if (p.isMe) "Me" else "Name", Modifier.weight(1f)) { bill = bill.with(p.copy(name = it)) }
                    if (!p.isMe) {
                        Text(if (p.favourite) "★" else "☆", Modifier.clip(CircleShape).clickable(role = Role.Checkbox) { bill = bill.with(p.copy(favourite = !p.favourite)) }
                            .semantics { contentDescription = "Favourite ${bill.label(p.id)}"; selected = p.favourite }.padding(10.dp),
                            style = F.title2, color = if (p.favourite) c.amber else c.muted)
                        IconButton({
                            if (bill.payments.any { it.from == p.id || it.to == p.id }) ui.problem = "Payment recorded" to "Undo this person's repayments before removing them."
                            else removing = p
                        }) { Icon(painterResource(R.drawable.ic_delete), "Remove ${bill.label(p.id)}", tint = c.muted) }
                    }
                }
            }
            ActionRow("Add person", icon = R.drawable.ic_add) { bill = bill.copy(people = bill.people + BillPerson()) }
            val reuse = recent.filter { p -> bill.people.none { it.id == p.id } }
            if (reuse.isNotEmpty()) Picker("Recent people", reuse + null, null, { p -> p?.let { (if (p.favourite) "★ " else "") + p.name } ?: "Choose" }) {
                if (it != null) bill = bill.copy(people = bill.people + it)
            }
        }
        Section("Payment") {
            Picker("Paid by", bill.people.map { it.id } + "", payer, { if (it.isEmpty()) "Multiple people" else bill.label(it) }) {
                payer = it
                if (it.isNotEmpty()) bill = bill.paidBy(it)
            }
            if (multiple) {
                for (p in bill.people) key(p.id) {
                    Amount(bill.label(p.id), p.paidSen) { bill = bill.with(p.copy(paidSen = it)) }
                }
                Balance(bill.totalSen, bill.people.sumOf { it.paidSen })
            }
            if (bill.me!!.paidSen > 0 || payer == bill.me!!.id || multiple) {
                if (bill.linked) ValueRow("Paid from", book.account(bill.accountId)?.name.orEmpty())
                else AccountPicker("Paid from", book.payable, bill.accountId) { bill = bill.copy(accountId = it) }
                if (book.payable.isEmpty()) ActionRow("Add account") { ui.push(form = true) { AccountForm() } }
            }
        }
        Segments(BillMethod.entries, bill.method, { if (it == BillMethod.PERCENTAGE) "Percent" else it.label }) { bill = bill.copy(method = it) }
        if (bill.method == BillMethod.UNEVEN || bill.method == BillMethod.PERCENTAGE) {
            val percent = bill.method == BillMethod.PERCENTAGE
            Section("Shares") {
                for (p in bill.people) key(p.id) {
                    if (percent) Amount(bill.label(p.id), p.basisPoints.toLong(), percent = true) { bill = bill.with(p.copy(basisPoints = it.toInt())) }
                    else Amount(bill.label(p.id), p.amountSen) { bill = bill.with(p.copy(amountSen = it)) }
                }
                if (percent) Balance(10_000, bill.people.sumOf { it.basisPoints.toLong() }, true)
                else Balance(bill.totalSen, bill.people.sumOf { it.amountSen })
            }
        }
        if (bill.method == BillMethod.ITEMS || bill.lines.isNotEmpty() || bill.charges.isNotEmpty()) {
            if (bill.method != BillMethod.ITEMS) {
                Section { SwitchRow("Receipt items", more, "${bill.lines.size} items · ${Money.format(bill.linesSen)}") { more = it } }
            }
            if (more || bill.method == BillMethod.ITEMS) BillItems(bill, preview.getOrNull(), ::total) { bill = it }
        }
        Section("Individual shares") {
            preview.getOrNull()?.let { result ->
                for (p in bill.people) ValueRow(bill.label(p.id), Money.format(result.shares.getValue(p.id)))
                ValueRow("Assigned", Money.format(result.shares.values.sum()), true)
            }
            strict.getOrNull()?.let { FormText(bill.outstanding(it), color = c.apricot) }
                ?: FormText(strict.exceptionOrNull()?.message.orEmpty(), color = c.warning)
        }
        BigButton("Save split", enabled = !ui.busy, onClick = ::submit)
    }
    if (discard) Ask("Discard changes?", "The changes to this split will be lost.", "Discard", close = { discard = false }, action = ::finish)
    if (replacing) Ask("Replace unfinished split?", "Use this receipt instead of the saved draft.", "Replace", close = { replacing = false; ui.close(screen) }) {
        bill = start; payer = start.me!!.id
    }
    removing?.let { p ->
        Ask("Remove ${bill.label(p.id)}?", "Check item assignments and contributions again before saving.", "Remove", close = { removing = null }) {
            bill = bill.without(p.id)
            if (payer == p.id) { payer = bill.me!!.id; bill = bill.paidBy(payer) }
        }
    }
    reconcile?.let { Ask("Update this split?", it, "Update", false, { reconcile = null }, ::save) }
}

@Composable
private fun Balance(total: Long, allocated: Long, percent: Boolean = false) {
    fun text(amount: Long) = if (percent) Money.plain(amount) + "%" else Money.format(amount)
    ValueRow("Assigned", text(allocated))
    val left = total - allocated
    if (left == 0L) FormText("Fully assigned", color = c.income)
    else ValueRow(if (left > 0) "Remaining" else "Excess", text(abs(left)), true)
}

@Composable
private fun Amount(label: String, value: Long, percent: Boolean = false, signed: Boolean = false, change: (Long) -> Unit) {
    var text by remember { mutableStateOf(moneyText(value)) }
    fun parse(input: String) = when (input) {
        "", ".", "-", "-." -> 0L
        else -> Money.parseBalance(input.removeSuffix("."))
    }
    val shown = if (parse(text) == value) text else moneyText(value)
    fun update(input: String) {
        val amount = parse(input) ?: return
        if (signed || amount >= 0 && !input.startsWith('-')) { text = input; change(amount) }
    }
    LabelRow(label) {
        if (percent) Input(shown, "0.00%", keyboard = KeyboardType.Decimal, label = "$label percent") { update(Money.limitDecimals(it)) }
        else MoneyInput(shown, label = label, negative = signed, onChange = ::update)
    }
}

@Composable
private fun Count(label: String, value: Int, change: (Int) -> Unit) {
    LabelRow(label) {
        Row {
            IconButton({ change(value - 1) }, enabled = value > 0) { Icon(painterResource(R.drawable.ic_do_not_disturb_on), "Less $label", tint = c.amber) }
            Input(if (value == 0) "" else value.toString(), "0", Modifier.weight(1f), KeyboardType.Number, label = label) {
                Money.wholeNumber(it).ifBlank { "0" }.toIntOrNull()?.takeIf { n -> n <= Money.maxSen }?.let(change)
            }
            IconButton({ change(value + 1) }, enabled = value < Money.maxSen) { Icon(painterResource(R.drawable.ic_add_circle), "More $label", tint = c.amber) }
        }
    }
}

@Composable
private fun BillItems(bill: SharedBill, result: BillResult?, total: (Long) -> Unit, change: (SharedBill) -> Unit) {
    var expanded by remember { mutableStateOf<String?>(null) }
    val byItem = bill.method == BillMethod.ITEMS
    val ids = bill.people.map { it.id }
    val subtotal = remember(bill) { bill.linesSen }
    Section("Items") {
        if (byItem && bill.lines.isNotEmpty() && bill.people.size >= 2 && bill.people.all { it.name.isNotBlank() }) {
            ReceiptAssignment(bill.people.map { bill.label(it.id) }, bill.lines.map { it.name }, bill.lines.map { it.quantity }) { weights ->
                change(bill.copy(lines = bill.lines.mapIndexed { index, item ->
                    val values = weights.getOrNull(index).orEmpty()
                    if (values.size != ids.size || values.none { it > 0 }) item
                    else item.copy(weights = ids.zip(values).toMap().filterValues { it > 0 }, byQuantity = item.quantity > 1 && values.sum() == item.quantity)
                }))
            }
        }
        for (line in bill.lines) key(line.id) {
            val owners = ids.filter { (line.weights[it] ?: 0) > 0 }
            val count = line.weights.values.sumOf { it.toLong() }
            val allocation = when {
                !byItem -> null
                owners.isEmpty() -> "Unassigned"
                else -> owners.joinToString { bill.label(it) } + if (line.byQuantity) " · $count of ${line.quantity} assigned" else ""
            }
            val open = line.id == expanded
            val incomplete = owners.isEmpty() || line.byQuantity && count != line.quantity.toLong()
            CardRow(if (open) R.drawable.ic_keyboard_arrow_down else R.drawable.ic_chevron_right, "${line.name.ifBlank { "New item" }} ×${line.quantity}",
                allocation, grouped = true, amount = Money.format(line.amountSen), highlighted = open,
                iconColor = if (byItem && incomplete) c.warning else c.accentIcon) { expanded = if (open) null else line.id }
            Unfold(open) { Rows {
                fun update(item: BillLine) = change(bill.with(item))
                InputRow(line.name, "Item name") { update(line.copy(name = it)) }
                Amount("Unit price", line.unitSen) { update(line.copy(unitSen = it)) }
                Count("Quantity", line.quantity) { update(line.copy(quantity = it)) }
                Amount("Item discount", line.discountSen) { update(line.copy(discountSen = it)) }
                if (byItem) {
                    FormText("Who had it?", color = c.text)
                    MultiChoice(ids, owners, bill::label) { id ->
                        val selected = if (id in owners) line.weights - id else line.weights + (id to 1)
                        update(line.copy(weights = selected))
                    }
                    ActionRow("Share with everyone") { update(line.copy(weights = ids.associateWith { 1 }, byQuantity = false)) }
                    var custom by remember { mutableStateOf(line.weights.values.any { it > 1 } && !line.byQuantity) }
                    val mode = if (line.byQuantity) "Quantity" else if (custom) "Shares" else "Equal"
                    SegmentRow(listOf("Equal", "Quantity", "Shares"), mode, { it }) {
                        custom = it == "Shares"
                        update(line.copy(byQuantity = it == "Quantity", weights = if (it == "Equal") owners.associateWith { 1 } else line.weights))
                    }
                    if (mode != "Equal") for (id in ids) key(id) {
                        Count(bill.label(id), line.weights[id] ?: 0) { n -> update(line.copy(weights = if (n == 0) line.weights - id else line.weights + (id to n))) }
                    }
                    if (line.byQuantity) FormText("$count of ${line.quantity} assigned", color = if (incomplete) c.warning else c.income)
                    if (result != null) for (p in bill.people) ValueRow(bill.label(p.id), Money.format(result.shares.getValue(p.id)))
                }
                ActionRow("Remove item", c.error) {
                    change(bill.copy(lines = bill.lines - line, charges = bill.charges.map { it.copy(lines = it.lines - line.id) }))
                }
            } }
        }
        ActionRow("Add item", icon = R.drawable.ic_add) {
            val line = BillLine()
            expanded = line.id
            change(bill.copy(lines = bill.lines + line))
        }
    }
    Section("Discounts and charges", "Use a negative amount for a discount. Rates apply after earlier discounts.") {
        for (fee in bill.charges) key(fee.id) {
            val open = fee.id == expanded
            ValueRow(fee.name.ifBlank { "Adjustment" } + if (open) "  ▴" else "  ▾",
                (if (fee.basisPoints != 0) Money.plain(fee.basisPoints.toLong()) + "%" else Money.format(fee.amountSen)) +
                    if (fee.included) " included" else "", true) { expanded = if (open) null else fee.id }
            Unfold(open) { Rows { ChargeEditor(fee, bill, change) } }
        }
        ActionRow("Add adjustment", icon = R.drawable.ic_add) {
            val fee = BillCharge()
            expanded = fee.id
            change(bill.copy(charges = bill.charges + fee))
        }
        ValueRow("After adjustments", Money.format(subtotal), true)
        if (bill.totalSen != subtotal && subtotal > 0) ActionRow("Use ${Money.format(subtotal)} as total") { total(subtotal) }
    }
}

@Composable
private fun MultiChoice(ids: List<String>, selectedIds: List<String>, label: (String) -> String, tapped: (String) -> Unit) {
    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = 12.dp, vertical = 6.dp), Arrangement.spacedBy(8.dp)) {
        for (id in ids) {
            val on = id in selectedIds
            Text(label(id), Modifier.clip(CircleShape).background(if (on) c.selected else c.raised)
                .clickable(role = Role.Checkbox) { tapped(id) }.semantics { selected = on }.padding(14.dp, 13.dp),
                style = F.subhead.semi, color = if (on) c.onSelected else c.text)
        }
    }
}

@Composable
private fun ChargeEditor(fee: BillCharge, bill: SharedBill, change: (SharedBill) -> Unit) {
    fun update(next: BillCharge) = change(bill.with(next))
    fun List<String>.toggle(id: String) = if (id in this) this - id else this + id
    InputRow(fee.name, "Adjustment name") { update(fee.copy(name = it)) }
    var rate by remember { mutableStateOf(fee.basisPoints != 0) }
    var discount by remember { mutableStateOf(fee.amountSen < 0 || fee.basisPoints < 0) }
    SegmentRow(listOf(false, true), rate, { if (it) "Percentage" else "Fixed amount" }) { rate = it; update(fee.copy(amountSen = 0, basisPoints = 0)) }
    SwitchRow("Discount or reduction", discount) { discount = it; update(fee.copy(amountSen = -fee.amountSen, basisPoints = -fee.basisPoints)) }
    if (rate) Amount("Rate (%)", abs(fee.basisPoints.toLong()), percent = true) { update(fee.copy(basisPoints = if (discount) -it.toInt() else it.toInt())) }
    else Amount("Amount", fee.amountSen, signed = true) { discount = it < 0 || discount && it == 0L; update(fee.copy(amountSen = if (discount) -abs(it) else it)) }
    SwitchRow("Already included", fee.included, "Keep this line without adding it again.") { update(fee.copy(included = it)) }
    if (!fee.included) {
        val mode = if (fee.manual.isNotEmpty()) "Manual" else if (fee.equal) "Equal" else "Proportional"
        Picker("Distribute", listOf("Proportional", "Equal", "Manual"), mode, { it }) {
            update(fee.copy(equal = it == "Equal", people = if (it == "Manual") emptyList() else fee.people,
                manual = if (it == "Manual") bill.people.associate { p -> p.id to 0L } else emptyMap()))
        }
        if (mode == "Manual") {
            for (p in bill.people) key(p.id) {
                Amount(bill.label(p.id), fee.manual[p.id] ?: 0) { update(fee.copy(manual = fee.manual + (p.id to it))) }
            }
        } else {
            FormText(if (fee.people.isEmpty()) "Everyone" else "Selected people")
            MultiChoice(bill.people.map { it.id }, fee.people, bill::label) { update(fee.copy(people = fee.people.toggle(it))) }
        }
        if (bill.lines.isNotEmpty()) {
            FormText(if (fee.lines.isEmpty()) "All items" else "Selected items")
            MultiChoice(bill.lines.map { it.id }, fee.lines, { id -> bill.lines.first { it.id == id }.let { "${it.name} · ${Money.format(it.amountSen)}" } }) {
                update(fee.copy(lines = fee.lines.toggle(it)))
            }
        }
    }
    val index = bill.charges.indexOf(fee)
    if (index > 0) ActionRow("Apply earlier") {
        change(bill.copy(charges = bill.charges.toMutableList().apply { removeAt(index); add(index - 1, fee) }))
    }
    ActionRow("Remove adjustment", c.error) { change(bill.copy(charges = bill.charges - fee)) }
}
