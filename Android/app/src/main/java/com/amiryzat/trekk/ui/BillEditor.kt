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
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.amiryzat.trekk.*
import com.amiryzat.trekk.R
import com.amiryzat.trekk.domain.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONObject
import kotlin.math.abs

internal fun Book.newBill(scan: SplitReceipt?, row: Transaction?): SharedBill {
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
        receipt = scan?.receipt.orEmpty(), method = if (scan == null) BillMethod.EQUAL else BillMethod.ITEMS,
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
        .filterNot { it.isMe }.distinctBy { NameRules.fold(it.name) }.map { BillPerson(id = it.id, name = it.name, favourite = it.favourite) }
    val names = (paybacks.people.map { it.name } + items(SplitType).flatMap { it.parts }.filterNot { it.isMe }.map { it.name }).distinct()
    return recent.sortedByDescending { it.favourite } + names.filter { name -> recent.none { NameRules.fold(it.name) == NameRules.fold(name) } }.map { BillPerson(name = it) }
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
    val initialPayer = start.people.singleOrNull { it.paidSen > 0 }?.id ?: if (start.totalSen == 0L) start.me!!.id else ""
    var payer by remember { mutableStateOf(draft?.second ?: initialPayer) }
    val multiple = payer.isEmpty()
    val changed = bill != start || scan != null || payer != initialPayer
    SideEffect { screen?.endDraft = { prefs.edit().remove(key).apply() } }
    var discard by remember { mutableStateOf(false) }
    var reconcile by remember { mutableStateOf<String?>(null) }
    fun close() { if (changed) discard = true else ui.close(screen) }
    fun finish() { ui.close(screen) }
    fun keepDraft() {
        prefs.edit().putString(key, bill.json().put("payer", payer).toString()).apply()
        ui.close(screen, keepDraft = true)
    }
    BackHandler(changed && ui.top === screen, ::close)
    LaunchedEffect(bill, payer) {
        if (screen?.closing != true) {
            val text = if (!changed) null else withContext(Dispatchers.Default) { bill.json().put("payer", payer).toString() }
            if (screen?.closing != true) prefs.edit().putString(key, text).apply()
        }
    }
    val preview = remember(bill) { runCatching { bill.calculate(partial = true) } }
    val strict = remember(bill) { runCatching { bill.calculate() } }
    fun save() {
        val input = bill
        ui.write(then = { id -> finish(); saved(id) }) { saveSharedBill(input, previous) }
    }
    val asking = rememberAsking()
    /** Where the form goes to say why it can't be saved. */
    fun spot(message: String) = when {
        bill.totalSen <= 0 -> Spot.AMOUNT
        message.startsWith("Choose the account") -> if (bill.linked) Spot.SUMMARY else Spot.ACCOUNT
        message.startsWith("Contributions") || message.startsWith("Your contribution") -> Spot.PERSON
        message.startsWith("Include yourself") || message == "Enter a name for each person." -> Spot.PEOPLE
        message.startsWith("Percentages") && bill.method == BillMethod.PERCENTAGE || message.startsWith("Shares") && bill.method == BillMethod.UNEVEN -> Spot.SCHEDULE
        bill.method == BillMethod.ITEMS && "item" in message -> Spot.ITEMS
        else -> Spot.SUMMARY
    }
    fun submit(problem: String?) {
        if (problem != null) { asking.ask(spot(problem), problem); return }
        val result = strict.getOrNull()
        if (result == null) strict.exceptionOrNull()?.message.orEmpty().let { asking.ask(spot(it), it) }
        else if (previous != null && previous != bill && (previous.payments.isNotEmpty() || previous.me?.paidSen != bill.me?.paidSen || previous.accountId != bill.accountId)) {
            val before = previous.calculate()
            reconcile = "Payments stay recorded. Check any new balances or refunds.\n\nBefore\n${previous.outstanding(before)}\n\nAfter\n${bill.outstanding(result)}\n\nYou paid ${Money.format(bill.me!!.paidSen)} · Your share ${Money.format(result.shares.getValue(bill.me!!.id))}"
        } else save()
    }
    fun total(amount: Long) { bill = if (multiple) bill.copy(totalSen = amount) else bill.paidBy(payer, amount) }
    var removing by remember { mutableStateOf<BillPerson?>(null) }
    val linkedAmount = bill.expenseId?.takeIf { bill.linked }?.let { book[Kinds.transactions][it]?.amountSen }
    val receiptTotal = remember(bill) { if (bill.method == BillMethod.ITEMS) bill.receiptTotal else null }
    val problem = when {
        bill.linked && linkedAmount == null -> "The linked expense is unavailable."
        bill.linked && linkedAmount != bill.me?.paidSen -> "Your contribution must match the linked expense."
        bill.method == BillMethod.ITEMS && linkedAmount != null && receiptTotal != null && receiptTotal != bill.totalSen && bill.me?.paidSen == bill.totalSen ->
            "Your receipt totals ${Money.format(receiptTotal)}, but the linked expense is ${Money.format(linkedAmount)}."
        else -> strict.exceptionOrNull()?.message
    }
    fun scanItems() {
        ui.push { SplitReceiptScan(ui::back) { receipt ->
            ui.back()
            val imported = book.newBill(receipt, null)
            bill = bill.copy(lines = bill.lines + imported.lines, charges = bill.charges + imported.charges,
                receipt = listOf(bill.receipt, imported.receipt).filter { it.isNotBlank() }.distinct().joinToString("\n"))
            if (bill.totalSen == 0L && !bill.linked) total(imported.totalSen)
        } }
    }
    FormPage(if (previous == null) "New split" else "Edit split", onSave = { submit(problem) }, close = ::close, horizontalInset = pageHorizontalInset) {
        Asked(asking, Spot.AMOUNT, bill.totalSen, centered = true) { EditableBillAmount(bill.totalSen, ::total) { shown, update ->
            HeroAmount("Bill total", shown, update, clearable = false, emphasized = true) {
                if (bill.linked) {
                    val label = when {
                        linkedAmount == null -> "Linked expense unavailable"
                        linkedAmount == bill.totalSen -> "Linked expense"
                        else -> "Linked expense · ${Money.format(linkedAmount)}"
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                        Icon(painterResource(R.drawable.ic_link), null, Modifier.size(16.dp), tint = c.muted)
                        Text(label, style = F.subhead, color = c.muted)
                    }
                }
            }
        } }
        Section("Bill details") {
            InputRow(bill.title, "Title") { bill = bill.copy(title = it) }
            InputRow(bill.merchant, "Merchant") { bill = bill.copy(merchant = it) }
            MomentRow("Date", bill.at) { bill = bill.copy(at = it) }
            if (!bill.linked) CategoryPicker(CategoryPick.of(bill.categoryId, bill)) { bill = bill.copy(categoryId = it.categoryId, detail = it.detail, subcategoryId = it.subcategoryId) }
        }
        Section("People") {
            for (p in bill.people) key(p.id) {
                FormRow {
                    Input(p.name, if (p.isMe) "Me" else "Name", Modifier.weight(1f), clearable = false) {
                        bill = bill.with(p.copy(name = it))
                    }
                    if (!p.isMe) {
                        val name = bill.label(p.id)
                        IconButton({ bill = bill.with(p.copy(favourite = !p.favourite)) },
                            Modifier.semantics { selected = p.favourite }) {
                            Icon(painterResource(if (p.favourite) R.drawable.ic_glyph_star_fill else R.drawable.ic_star),
                                if (p.favourite) "Unfavourite $name" else "Favourite $name", Modifier.size(20.dp), c.amber)
                        }
                        IconButton({
                            if (bill.charges.any { it.people == listOf(p.id) }) {
                                ui.problem = "Person used in an adjustment" to "Change the selected people on that adjustment before removing this person."
                            } else removing = p
                        }, enabled = payer != p.id && bill.payments.none { it.from == p.id || it.to == p.id }) {
                            Icon(painterResource(R.drawable.ic_remove_circle), "Remove $name", Modifier.size(20.dp))
                        }
                    }
                }
            }
            Asked(asking, Spot.PEOPLE, bill.people) { ActionRow("Add person", icon = R.drawable.ic_add) { bill = bill.copy(people = bill.people + BillPerson()) } }
            val reuse = recent.filter { p -> bill.people.none { NameRules.fold(it.name) == NameRules.fold(p.name) } }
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
            Asked(asking, Spot.PERSON, bill) {}
            if (bill.me!!.paidSen > 0 || payer == bill.me!!.id || multiple) {
                if (bill.linked) ValueRow("Paid from", book.account(bill.accountId)?.name.orEmpty())
                else Asked(asking, Spot.ACCOUNT, bill.accountId) { AccountPicker("Paid from", book.payable, bill.accountId) { bill = bill.copy(accountId = it) } }
                if (book.payable.isEmpty()) ActionRow("Add account") { ui.push(form = true) { AccountForm() } }
            }
        }
        Segments(BillMethod.entries, bill.method, { it.label }) { bill = bill.copy(method = it) }
        if (bill.method == BillMethod.UNEVEN || bill.method == BillMethod.PERCENTAGE) {
            val percent = bill.method == BillMethod.PERCENTAGE
            Section("Shares") {
                for (p in bill.people) key(p.id) {
                    if (percent) {
                        val share = preview.getOrNull()?.shares?.get(p.id)?.let(Money::format)
                        Amount(bill.label(p.id), p.basisPoints.toLong(), percent = true, detail = share) { bill = bill.with(p.copy(basisPoints = it.toInt())) }
                    }
                    else Amount(bill.label(p.id), p.amountSen) { bill = bill.with(p.copy(amountSen = it)) }
                }
                if (percent) Balance(10_000, bill.people.sumOf { it.basisPoints.toLong() }, true)
                else Balance(bill.totalSen, bill.people.sumOf { it.amountSen })
                Asked(asking, Spot.SCHEDULE, bill) {}
            }
        }
        if (bill.method == BillMethod.ITEMS) { BillItems(bill, receiptTotal, ::total, ::scanItems) { bill = it }; Asked(asking, Spot.ITEMS, bill) {} }
        val inlineIssue = problem == "Percentages must add up to 100%." ||
            (bill.method == BillMethod.UNEVEN && problem?.startsWith("Shares must be zero or more") == true)
        if (!inlineIssue) Section("Summary") {
            val result = strict.getOrNull()
            val share = preview.getOrNull()?.shares?.get(bill.me?.id)
            if (share != null && (problem == null || bill.method == BillMethod.EQUAL)) ValueRow("Your share", Money.format(share), true)
            if (problem != null) FormText(problem, color = if (asking.at == Spot.SUMMARY) c.error else c.warning)
            else if (result != null) {
                val me = bill.me?.id
                val dues = result.dues.filter { it.from == me || it.to == me }
                if (dues.isEmpty()) FormText("You have nothing to settle.")
                for (due in dues) ValueRow(
                    if (due.from == me) "You owe ${bill.label(due.to)}" else "${bill.label(due.from)} owes you",
                    Money.format(due.amountSen)
                )
            }
            Asked(asking, Spot.SUMMARY, bill) {}
        }
    }
    if (discard) Choose("Discard changes?", "Your unsaved changes will be lost if you discard this split.",
        listOf(Triple("Keep draft", c.amber, ::keepDraft), Triple("Discard", c.error, ::finish)), showCancel = false) {
        discard = false
    }
    if (replacing) Ask("Replace unfinished split?", "Use this receipt instead of the saved draft.", "Replace", close = { replacing = false; ui.close(screen) }) {
        bill = start; payer = start.me!!.id
    }
    removing?.let { p ->
        Ask("Remove ${bill.label(p.id)}?", "Check item assignments and contributions again before saving.", "Remove", close = { removing = null }) {
            if (!p.isMe && payer != p.id && bill.payments.none { it.from == p.id || it.to == p.id } &&
                bill.charges.none { it.people == listOf(p.id) }) bill = bill.without(p.id)
        }
    }
    reconcile?.let { Ask("Update this split?", it, "Update", false, { reconcile = null }, ::save) }
}

@Composable
private fun Balance(total: Long, allocated: Long, percent: Boolean = false) {
    fun text(amount: Long) = if (percent) Money.plain(amount) + "%" else Money.format(amount)
    val left = total - allocated
    if (left != 0L) FormText("${text(abs(left))} ${if (left > 0) "unallocated" else "overallocated"}", color = c.warning)
}

@Composable
private fun Amount(label: String, value: Long, percent: Boolean = false, detail: String? = null, change: (Long) -> Unit) {
    LabelRow(label, detail = detail) {
        EditableBillAmount(value, change) { shown, update ->
            MoneyInput(shown, label = label, trailing = true, percent = percent, onChange = update)
        }
    }
}

@Composable
private fun EditableBillAmount(value: Long, change: (Long) -> Unit, field: @Composable (String, (String) -> Unit) -> Unit) {
    var text by remember { mutableStateOf(moneyText(value)) }
    fun parse(input: String) = when (input) {
        "", ".", "-", "-." -> 0L
        else -> Money.parseBalance(input.removeSuffix("."))
    }
    val shown = if (parse(text) == value) text else moneyText(value)
    fun update(input: String) {
        val amount = parse(input) ?: return
        if (amount >= 0 && !input.startsWith('-')) { text = input; change(amount) }
    }
    field(shown, ::update)
}

@Composable
private fun Count(label: String, value: Int, minimum: Int = 0, change: (Int) -> Unit) {
    LabelRow(label) {
        Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.CenterEnd) {
            Row(Modifier.clip(androidx.compose.foundation.shape.RoundedCornerShape(12.dp)).background(c.raised),
                verticalAlignment = Alignment.CenterVertically) {
                IconButton({ change(value - 1) }, enabled = value > minimum) {
                    Text("−", style = F.title2, color = if (value > minimum) c.amber else c.muted, modifier = Modifier.semantics { contentDescription = "Decrease $label" })
                }
                Input(value.toString(), minimum.toString(), Modifier.widthIn(min = 36.dp, max = 64.dp).width(IntrinsicSize.Min), keyboard = KeyboardType.Number,
                    style = F.body.copy(textAlign = TextAlign.Center), label = label, clearable = false) { entered ->
                    val number = entered.toIntOrNull() ?: if (entered.isEmpty()) minimum else return@Input
                    if (number >= minimum && number <= Money.maxSen) change(number)
                }
                IconButton({ change(value + 1) }, enabled = value < Money.maxSen) {
                    Icon(painterResource(R.drawable.ic_add), "Increase $label", tint = if (value < Money.maxSen) c.amber else c.muted)
                }
            }
        }
    }
}

@Composable
private fun BillItems(bill: SharedBill, receiptTotal: Long?, total: (Long) -> Unit, scan: () -> Unit, change: (SharedBill) -> Unit) {
    val ui = LocalUi.current
    var expanded by remember { mutableStateOf<String?>(null) }
    var receiptDetails by remember { mutableStateOf(false) }
    val ids = bill.people.map { it.id }
    val subtotal = remember(bill) { bill.lines.sumOf { it.amountSen } }
    Section("Items") {
        if (bill.lines.isNotEmpty() && bill.people.size >= 2 && bill.people.all { it.name.isNotBlank() }) {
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
                owners.isEmpty() -> "Unassigned"
                else -> owners.joinToString { bill.label(it) } + if (line.byQuantity) " · $count of ${line.quantity} assigned" else ""
            }
            val open = line.id == expanded
            val incomplete = owners.isEmpty() || line.byQuantity && count != line.quantity.toLong()
            FormDisclosureRow("${line.name.ifBlank { "New item" }} ×${line.quantity}", value = Money.format(line.amountSen),
                detail = allocation, warning = incomplete, expanded = open) { expanded = if (open) null else line.id }
            Unfold(open) { Column {
                fun update(item: BillLine) = change(bill.with(item))
                InputRow(line.name, "Item name") { update(line.copy(name = it)) }
                Amount("Unit price", line.unitSen) { update(line.copy(unitSen = it)) }
                Count("Quantity", line.quantity, minimum = 1) { update(line.copy(quantity = it)) }
                FormText("Who had this item?", color = c.text)
                MultiChoice(ids, owners, bill::label) { id ->
                    val selected = if (id in owners) line.weights - id else line.weights + (id to 1)
                    update(line.copy(weights = selected))
                }
                var custom by remember { mutableStateOf(line.weights.values.any { it > 1 } && !line.byQuantity) }
                ActionRow("Share with everyone") {
                    custom = false
                    update(line.copy(weights = ids.associateWith { 1 }, byQuantity = false))
                }
                ValueRow("Item total", Money.format(line.amountSen), true)
                var advanced by remember { mutableStateOf(false) }
                FormDisclosureRow("More options", expanded = advanced) { advanced = !advanced }
                Unfold(advanced) { Column {
                    Amount("Item discount", line.discountSen) { update(line.copy(discountSen = it)) }
                    val mode = if (line.byQuantity) "Quantity" else if (custom) "Shares" else "Equal"
                    Picker("Allocation", listOf("Equal", "Quantity", "Shares"), mode, { when (it) { "Quantity" -> "Split by quantity"; "Shares" -> "Weighted shares"; else -> "Split equally" } }) {
                        custom = it == "Shares"
                        update(line.copy(byQuantity = it == "Quantity", weights = if (it == "Equal") owners.associateWith { 1 } else line.weights))
                    }
                    if (mode != "Equal") for (id in ids) key(id) {
                        Count(bill.label(id), line.weights[id] ?: 0) { n -> update(line.copy(weights = if (n == 0) line.weights - id else line.weights + (id to n))) }
                    }
                    if (line.byQuantity) FormText("$count of ${line.quantity} assigned", color = if (incomplete) c.warning else c.income)
                } }
                ActionRow("Remove item", c.error) {
                    if (bill.charges.any { it.lines == listOf(line.id) }) {
                        ui.problem = "Item used in an adjustment" to "Change the eligible items on that adjustment before removing this item."
                    } else change(bill.copy(lines = bill.lines - line, charges = bill.charges.map { it.copy(lines = it.lines - line.id) }))
                }
            } }
        }
        if (bill.receipt.isNotBlank() || receiptDetails) {
            FormDisclosureRow("Receipt details", expanded = receiptDetails) { receiptDetails = !receiptDetails }
            Unfold(receiptDetails) { InputRow(bill.receipt, "Receipt details", 4) { change(bill.copy(receipt = it)) } }
        }
        ActionRow(if (bill.lines.isEmpty()) "Scan receipt" else "Scan and add items", icon = R.drawable.ic_document_scanner, onClick = scan)
        ActionRow("Add item", icon = R.drawable.ic_add) {
            val line = BillLine()
            expanded = line.id
            change(bill.copy(lines = bill.lines + line))
        }
    }
    Section("Discounts and charges") {
        for (fee in bill.charges) key(fee.id) {
            val open = fee.id == expanded
            val amount = if (fee.basisPoints != 0) Money.plain(fee.basisPoints.toLong()) + "%" else Money.format(fee.amountSen)
            FormDisclosureRow(fee.name.ifBlank { "Adjustment" }, value = amount, detail = if (fee.included) "Included in prices" else null,
                expanded = open) { expanded = if (open) null else fee.id }
            Unfold(open) { Column { ChargeEditor(fee, bill, change) } }
        }
        Picker("Add adjustment", BillChargeType.entries + null, null, { it?.label ?: "Choose" }) { type ->
            if (type != null) {
                val fee = BillCharge(name = type.label)
                expanded = fee.id
                change(bill.copy(charges = bill.charges + fee))
            }
        }
        ValueRow("Subtotal", Money.format(subtotal))
        if (receiptTotal != null) {
            if (receiptTotal != subtotal) ValueRow("Adjustments", Money.format(receiptTotal - subtotal))
            ValueRow("Receipt total", Money.format(receiptTotal), true)
            if (!bill.linked && bill.totalSen != receiptTotal && receiptTotal > 0) {
                ActionRow("Use receipt total") { total(receiptTotal) }
            }
        }
    }
}

@Composable
internal fun MultiChoice(ids: List<String>, selectedIds: List<String>, label: (String) -> String, tapped: (String) -> Unit) {
    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = 12.dp, vertical = 6.dp), Arrangement.spacedBy(8.dp)) {
        for (id in ids) {
            val on = id in selectedIds
            Text(label(id), Modifier.choiceBackground(on, CircleShape, c.raised)
                .clickable(role = Role.Checkbox) { tapped(id) }.semantics { selected = on }.padding(14.dp, 13.dp),
                style = F.subhead.semi, color = if (on) c.onSelected else c.text)
        }
    }
}

@Composable
private fun ChargeEditor(fee: BillCharge, bill: SharedBill, change: (SharedBill) -> Unit) {
    fun update(next: BillCharge) = change(bill.with(next))
    fun List<String>.toggle(id: String) = if (id in this) this - id else this + id
    val type = BillChargeType.entries.firstOrNull { it.label == fee.name } ?: BillChargeType.OTHER
    var rate by remember { mutableStateOf(fee.basisPoints != 0) }
    var subtract by remember { mutableStateOf(fee.amountSen < 0 || fee.basisPoints < 0 || fee.name == BillChargeType.DISCOUNT.label) }
    val direction = if (subtract) -1 else 1
    fun changeDirection(negative: Boolean, name: String = fee.name) {
        subtract = negative
        val sign = if (negative) -1 else 1
        update(fee.copy(name = name, amountSen = sign * abs(fee.amountSen), basisPoints = sign * abs(fee.basisPoints)))
    }
    Picker("Type", BillChargeType.entries, type, { it.label }) {
        if (it != type) changeDirection(it == BillChargeType.DISCOUNT || it.allowsEitherDirection && subtract, it.label)
    }
    if (type == BillChargeType.OTHER) InputRow(fee.name, "Adjustment name") { name ->
        val known = BillChargeType.entries.firstOrNull { it.label == name }
        if (known != null && !known.allowsEitherDirection) changeDirection(known == BillChargeType.DISCOUNT, name)
        else update(fee.copy(name = name))
    }
    if (type.allowsEitherDirection) Picker("Effect", listOf(false, true), subtract, { if (it) "Subtract" else "Add" }) { changeDirection(it) }
    Picker("Amount type", listOf(false, true), rate, { if (it) "Percentage" else "Fixed amount" }) {
        if (rate != it) { rate = it; update(fee.copy(amountSen = 0, basisPoints = 0)) }
    }
    if (rate) {
        Amount("Rate", abs(fee.basisPoints.toLong()), percent = true) { update(fee.copy(basisPoints = direction * it.toInt())) }
        FormText("Based on eligible item costs after earlier discounts.", style = F.caption)
    } else Amount("Amount", abs(fee.amountSen)) { update(fee.copy(amountSen = direction * it)) }
    var advanced by remember { mutableStateOf(false) }
    FormDisclosureRow("More options", expanded = advanced) { advanced = !advanced }
    Unfold(advanced) { Column {
            SwitchRow("Already included in prices", fee.included, "Keep this line without adding it again.") { update(fee.copy(included = it)) }
            if (!fee.included) {
                val mode = if (fee.manual.isNotEmpty()) "Manual" else if (fee.equal) "Equal" else "Proportional"
                Picker("Distribution", listOf("Proportional", "Equal", "Manual"), mode, { when (it) { "Equal" -> "Split equally"; "Manual" -> "Enter amounts"; else -> "Based on each person’s spending" } }) {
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
    } }
    ActionRow("Remove adjustment", c.error) { change(bill.copy(charges = bill.charges - fee)) }
}
