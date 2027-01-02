package com.amiryzat.trekk.ui

import android.content.Intent
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.dp
import com.amiryzat.trekk.*
import com.amiryzat.trekk.R
import com.amiryzat.trekk.domain.*

@Composable
fun RowScope.Figure(title: String, sen: Long, color: Color = c.text) = Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(4.dp)) {
    Text(title, style = F.caption, color = c.muted, maxLines = 1)
    Fit(Money.format(sen), F.title3, color)
}

/** A dialog with more than two answers. */
@Composable
fun Choose(title: String, text: String, choices: List<Triple<String, Color, () -> Unit>>, showCancel: Boolean = true, close: () -> Unit) = AlertDialog(close, {}, title = { Text(title, style = F.title3) }, containerColor = c.card, text = {
    Column(Modifier.verticalScroll(rememberScrollState())) {
        if (text.isNotEmpty()) Text(text, Modifier.padding(bottom = 8.dp), style = F.subhead, color = c.muted)
        for ((label, color, action) in choices) Text(label, Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).clickable(role = Role.Button) { close(); action() }.padding(vertical = 14.dp), style = F.body.semi, color = color)
        if (showCancel) Text("Cancel", Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).clickable(role = Role.Button, onClick = close).padding(vertical = 14.dp), style = F.body, color = c.muted)
    }
})

@Composable
fun Notice(text: String, action: String? = null, onClick: () -> Unit = {}) = Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(c.amberWash).padding(14.dp), Arrangement.spacedBy(10.dp)) {
    Text(text, style = F.subhead, color = c.text)
    if (action != null) Text(action, Modifier.clickable(role = Role.Button, onClick = onClick), style = F.subhead.semi, color = c.amber)
}

// MARK: Bill Split

private fun BillSplit.name(expense: Transaction?) = title ?: expense?.merchant ?: "Shared bill"
private val SplitPart.label get() = if (isMe) "You" else name

@Composable
fun LegacySplits() {
    val ui = LocalUi.current
    val book = LocalBook.current
    val splits = remember(book) { book.items(SplitType).sortedWith(compareByDescending<BillSplit> { it.at }.thenByDescending { it.id }) }
    Page("Earlier splits") {
        if (splits.isEmpty()) emptyPage("No splits yet", R.drawable.ic_restaurant)
        items(splits, { it.id }) { split ->
            val state = split.state(book[Kinds.transactions])
            val waiting = state.waitingSen > 0
            CardRow(if (waiting) R.drawable.ic_restaurant else R.drawable.ic_check, split.name(state.expense), "${Ledger.day(split.at).short} · ${split.parts.size} people", highlighted = !waiting,
                amount = Money.format(if (waiting) state.waitingSen else split.totalSen), amountColor = if (waiting) c.text else c.muted, caption = if (waiting) "to come back" else "all paid") { ui.push { SplitPage(split.id) } }
        }
    }
}

@Composable
private fun SplitPage(id: String) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val screen = LocalScreen.current
    val context = LocalContext.current
    val now = book.item(SplitType, id)
    LaunchedEffect(now == null) { if (now == null) ui.close(screen) }
    val split = lastKnown(now) ?: return Page("") {}
    val state = split.state(book[Kinds.transactions])
    var paying by remember { mutableStateOf<SplitPart?>(null) }
    var deleting by remember { mutableStateOf(false) }
    val edit = { ui.push(form = true) { SplitForm(split, state.expense) } }
    Page(split.name(state.expense), actions = {
        IconButton({ context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, split.shareText), null)) }) {
            Icon(painterResource(R.drawable.ic_ios_share), "Share", tint = c.amber)
        }
        MenuButton(R.drawable.ic_more_vert, "Options", listOf(MenuItem("Edit", R.drawable.ic_edit_square, action = edit), MenuItem("Delete", R.drawable.ic_delete, color = c.error) { deleting = true }))
    }) {
        item {
            Row(Modifier.card(22.dp).padding(18.dp), Arrangement.spacedBy(12.dp)) {
                Figure("Total", split.totalSen); Figure("Your part", split.parts.find { it.isMe }?.amountSen ?: 0)
                Figure("To come back", state.waitingSen, if (state.waitingSen > 0) c.financialHighlight else c.income)
            }
        }
        if (state.changedSen != null) item { Notice("The expense is now ${Money.format(state.changedSen)}, but this split adds up to ${Money.format(split.totalSen)}.", "Split it again", edit) }
        else if (state.expenseIsGone) item { Notice("The expense of this split was deleted.") }
        item { Heading("People") }
        item {
            Rows(Modifier.card(24.dp).padding(horizontal = 18.dp, vertical = 6.dp), inset = 40.dp) {
                for (part in split.parts) key(part.id) {
                    val refund = state.refunds[part.id]
                    val paid = part.isMe || refund != null || part.paidOutside
                    Row(Modifier.fillMaxWidth().clickable(!part.isMe, onClickLabel = if (paid) "Take the tick back" else "Mark as paid") {
                        if (paid) ui.write { unmarkPaid(id, part.id) } else if (state.expense == null) ui.write { markPaid(id, part.id, null) } else paying = part
                    }.padding(vertical = 10.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
                        Icon(painterResource(if (part.isMe) R.drawable.ic_account_circle_fill else if (paid) R.drawable.ic_check_circle_fill else R.drawable.ic_radio_button_unchecked), null, Modifier.size(26.dp),
                            if (part.isMe) c.muted else if (paid) c.income else c.financialHighlight)
                        Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp)) {
                            Text(part.label, style = F.subhead.semi, color = c.text)
                            Note(when {
                                part.isMe -> "Your own part"
                                refund != null -> "Paid back ${Money.format(refund.amountSen ?: 0)} to ${book.account(refund.accountId)?.name ?: "an account"}"
                                paid -> "Paid outside Trekk"
                                else -> "Not paid yet"
                            })
                        }
                        Text(Money.format(part.amountSen), style = F.subhead.semi, color = c.text, maxLines = 1)
                    }
                }
            }
        }
        item { Note(if (split.expenseId == null) "This split has no expense, so ticks don't change your balance or spending."
            else "A share received in an account is a refund of the expense, so your spending drops to your own part.") }
        state.expense?.let { expense ->
            item { Heading("Expense") }
            item { Box(Modifier.card(24.dp).padding(horizontal = 18.dp, vertical = 6.dp)) { TransactionRow(expense, showDate = true) } }
        }
    }
    paying?.let { part ->
        fun pay(account: String?) = ui.write { markPaid(id, part.id, account) }
        Choose("Where did it go?", "An account gets ${Money.format(part.amountSen)} from ${part.name} as a refund. If a bank alert already logged it as income, delete that entry. A tick alone changes no balance.",
            book.payable.map { a -> Triple(a.name, c.amber) { pay(a.id) } } + Triple("Just tick it", c.text) { pay(null) }) { paying = null }
    }
    if (deleting) {
        fun delete(refunds: Boolean) = ui.write("Couldn't delete") { deleteSplit(id, refunds) }
        if (state.refunds.isEmpty()) Choose("Delete this split?", "Your expense stays.", listOf(Triple("Delete split", c.error) { delete(false) })) { deleting = false }
        else Choose("Delete this split?", "Your expense stays. Kept refunds stay in the account's balance and keep your spending down.",
            listOf(Triple("Delete split, keep refunds", c.amber) { delete(false) }, Triple("Delete both", c.error) { delete(true) })) { deleting = false }
    }
}

private data class PersonDraft(val id: String = newId(), val name: String = "", val isMe: Boolean = false, val amount: String = "", val shares: Int = 1) { val label get() = if (isMe) "You" else name.ifBlank { "Unnamed" } }
private data class LineDraft(val id: String = newId(), val name: String = "", val amount: String = "", val people: Set<String> = emptySet())

@Composable
private fun SplitForm(split: BillSplit?, linked: Transaction?) {
    val ui = LocalUi.current
    val book = LocalBook.current
    var expense by remember { mutableStateOf(linked) }
    var title by remember { mutableStateOf(split?.title.orEmpty()) }
    // A total that came from the items stays theirs.
    var total by remember { mutableStateOf(if (split != null && split.method == SplitMethod.ITEMS && split.totalSen == split.linesSen) "" else moneyText(split?.totalSen)) }
    var method by remember { mutableStateOf(split?.method ?: SplitMethod.EQUAL) }
    var people by remember { mutableStateOf(split?.parts?.map { PersonDraft(it.id, it.name, it.isMe, Money.plain(it.amountSen), it.shares ?: 1) } ?: listOf(PersonDraft(name = "You", isMe = true), PersonDraft())) }
    var lines by remember { mutableStateOf(split?.lines.orEmpty().map { LineDraft(name = it.name, amount = Money.plain(it.amountSen), people = it.people.toSet()) }) }
    var service by remember { mutableStateOf(moneyText(split?.serviceSen)) }
    var tax by remember { mutableStateOf(moneyText(split?.taxSen)) }
    var discount by remember { mutableStateOf(moneyText(split?.discountSen)) }
    val byItem = method == SplitMethod.ITEMS

    /** What everybody pays, or a [Problem] saying what is missing. */
    fun draft(): BillSplit {
        fun sen(text: String) = optionalSen(text) ?: throw Problem("Enter amounts like 12.50.")
        return BillSplit(split?.id ?: newId(), title, expense?.occurredAt ?: split?.at ?: System.currentTimeMillis(), expense?.id, expense?.amountSen ?: sen(total), method,
            people.map { SplitPart(it.id, it.name, it.isMe, if (method == SplitMethod.AMOUNTS) sen(it.amount) else 0, it.shares.takeIf { method == SplitMethod.SHARES }) },
            if (byItem) lines.map { SplitLine(it.name, sen(it.amount), people.map { p -> p.id }.filter(it.people::contains)) }.filter { it.amountSen > 0 } else emptyList(),
            if (byItem) sen(service) else 0, if (byItem) sen(tax) else 0, if (byItem) sen(discount) else 0)
    }
    fun pick(row: Transaction) {
        expense = row
        // The receipt's items, unless some were typed already. A discount line becomes the discount.
        val receipt = row.extra.items.orEmpty()
        if (lines.isNotEmpty() || receipt.isEmpty()) return
        lines = receipt.filter { it.amountSen > 0 }.map { LineDraft(name = it.name, amount = Money.plain(it.amountSen)) }
        discount = moneyText(-receipt.filter { it.amountSen < 0 }.sumOf { it.amountSen })
        method = SplitMethod.ITEMS
    }

    val asking = rememberAsking()
    FormPage(if (split == null) "Split a bill" else "Edit split", onSave = {
        if (expense == null && (Money.parse(total) ?: 0) == 0L) asking.ask(Spot.AMOUNT, "Enter the total.")
        else if (people.any { !it.isMe && it.name.isBlank() }) asking.ask(Spot.PEOPLE, "Enter a name for each person.")
        else try { val done = draft().also { it.sharedOut() }; ui.save { saveSplit(done) } } catch (e: Problem) { asking.ask(Spot.SUMMARY, e.message!!) }
    }) {
        Section(footer = if (expense == null) "Pick the expense you paid, or type a total. With an expense, friends' shares can come back as refunds." else "The expense stays yours in full until friends pay you back.") {
            ValueRow("Expense", expense?.title(null) ?: "None") {
                ui.push {
                    val now = LocalBook.current
                    val taken = now.items(SplitType).filter { it.id != split?.id }.mapNotNull { it.expenseId }.toSet()
                    SpendingPicker("Choose an expense", now.confirmed.filter { it.type == TransactionType.EXPENSE && it.extra.groupId == null && Ledger.spendingSen(it) > 0 && it.id !in taken }, isOn = { it.id == expense?.id }) { pick(it); ui.back() }
                }
            }
            expense?.let { ValueRow("Total", Money.format(it.amountSen ?: 0)); ActionRow("Use another total") { expense = null } } ?: Asked(asking, Spot.AMOUNT, total) { MoneyRow(total, "Total", "Total") { total = it } }
            InputRow(title, "Title (optional)") { title = it }
        }
        Segments(SplitMethod.entries, method, { it.label }) { method = it }
        Section("People") {
            for (person in people) key(person.id) {
                fun change(new: PersonDraft) { people = people.map { if (it.id == new.id) new else it } }
                FormRow {
                    if (person.isMe) Text("You", Modifier.weight(1f), style = F.body, color = c.text) else Input(person.name, "Name", Modifier.weight(1f)) { change(person.copy(name = it)) }
                    if (method == SplitMethod.AMOUNTS) MoneyInput(person.amount, Modifier.width(130.dp), label = "Amount for ${person.label}") { change(person.copy(amount = it)) }
                    if (method == SplitMethod.SHARES) {
                        IconButton({ change(person.copy(shares = person.shares - 1)) }, Modifier.size(36.dp), enabled = person.shares > 0) { Icon(painterResource(R.drawable.ic_do_not_disturb_on), "Fewer shares for ${person.label}", tint = c.amber) }
                        Text("${person.shares}", Modifier.semantics { contentDescription = plural(person.shares, "share") }, style = F.body, color = c.text)
                        IconButton({ change(person.copy(shares = person.shares + 1)) }, Modifier.size(36.dp), enabled = person.shares < 100) { Icon(painterResource(R.drawable.ic_add_circle), "More shares for ${person.label}", tint = c.amber) }
                    }
                    if (!person.isMe) IconButton({ people = people - person; lines = lines.map { it.copy(people = it.people - person.id) } }, Modifier.size(32.dp)) { Icon(painterResource(R.drawable.ic_delete), "Remove ${person.label}", Modifier.size(20.dp), c.muted) }
                }
            }
            Asked(asking, Spot.PEOPLE, people.map { it.name }) { ActionRow("Add person", icon = R.drawable.ic_add) { people = people + PersonDraft() } }
        }
        if (byItem) {
            Section("Items", "Tap who had it. Nobody chosen means everybody.") {
                for (line in lines) key(line.id) {
                    fun change(new: LineDraft) { lines = lines.map { if (it.id == new.id) new else it } }
                    Column(Modifier.padding(vertical = 4.dp)) {
                        FormRow {
                            Input(line.name, "Item", Modifier.weight(1f)) { change(line.copy(name = it)) }
                            MoneyInput(line.amount, Modifier.width(130.dp), label = "Amount of ${line.name.ifBlank { "item" }}") { change(line.copy(amount = it)) }
                            IconButton({ lines = lines - line }, Modifier.size(32.dp)) { Icon(painterResource(R.drawable.ic_delete), "Remove item", Modifier.size(20.dp), c.muted) }
                        }
                        Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(bottom = 10.dp), Arrangement.spacedBy(8.dp)) {
                            for (person in people) {
                                val on = person.id in line.people
                                Text(person.label, Modifier.choiceBackground(on, CircleShape, c.raised).clickable(role = Role.Checkbox) { change(line.copy(people = if (on) line.people - person.id else line.people + person.id)) }
                                    .semantics { selected = on }.padding(12.dp, 8.dp), style = F.caption.semi, color = if (on) c.onSelected else c.text)
                            }
                        }
                    }
                }
                ActionRow("Add item", icon = R.drawable.ic_add) { lines = lines + LineDraft() }
            }
            Section("Charges (optional)", "Shared in proportion to what each person had.") {
                LabelRow("Service charge") { MoneyInput(service, label = "Service charge", trailing = true) { service = it } }
                LabelRow("Tax") { MoneyInput(tax, label = "Tax", trailing = true) { tax = it } }
                LabelRow("Discount") { MoneyInput(discount, label = "Discount", trailing = true) { discount = it } }
            }
        }
        Section {
            val done = runCatching { draft().sharedOut() }
            done.getOrNull()?.let { all ->
                for (part in all.parts) ValueRow(if (part.isMe) "You" else part.name.ifBlank { "Unnamed" }, Money.format(part.amountSen))
                ValueRow("Total", Money.format(all.totalSen), strong = true)
                if (byItem && all.linesSen != all.totalSen) FormText("The items and charges come to ${Money.format(all.linesSen)}. The difference to the total is shared in proportion too.", style = F.caption)
            } ?: FormText(done.exceptionOrNull()?.message.orEmpty(), if (asking.at == Spot.SUMMARY) c.error else c.text)
            // What was typed, not the draft: a new one has another id each time it is made.
            Asked(asking, Spot.SUMMARY, listOf(total, method, people, lines, service, tax, discount, expense?.id)) {}
        }
    }
}
