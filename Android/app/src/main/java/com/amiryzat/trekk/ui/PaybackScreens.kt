package com.amiryzat.trekk.ui

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Intent
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.dp
import com.amiryzat.trekk.*
import com.amiryzat.trekk.R
import com.amiryzat.trekk.domain.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import kotlin.math.abs

// Port of PaybacksView.swift and PaybackForms.swift.

private fun same(a: String, b: String) = NameRules.fold(a) == NameRules.fold(b)

/** Who owes the user and whom the user owes, one card for each person. */
@Composable
fun PaybacksPage() {
    val ui = LocalUi.current
    val ledger = LocalBook.current.paybacks
    val settled = ledger.people.filter { it.isSettled }
    Page("Paybacks", actions = { IconButton({ ui.push(form = true) { PaybackForm() } }) { Icon(painterResource(R.drawable.ic_add), "Add", tint = c.amber) } }) {
        if (ledger.people.isNotEmpty()) item("figures") {
            val collect = @Composable { row: RowScope -> row.Figure("To collect", ledger.collectSen, if (ledger.collectSen > 0) c.income else c.text) }
            val pay = @Composable { row: RowScope -> row.Figure("To pay", ledger.oweSen, if (ledger.oweSen > 0) c.burntOrange else c.text) }
            if (LocalDensity.current.fontScale >= 1.5f) Column(Modifier.card(22.dp).padding(18.dp), Arrangement.spacedBy(12.dp)) { Row { collect(this) }; Row { pay(this) } }
            else Row(Modifier.card(22.dp).padding(18.dp), Arrangement.spacedBy(12.dp)) { collect(this); pay(this) }
        }
        items(ledger.open, { it.id }) { PersonRow(it) }
        if (ledger.people.isEmpty()) emptyBelow("No paybacks yet", R.drawable.ic_glyph_person_2)
        item("bills") { CardRow(R.drawable.ic_glyph_divide_circle, "Bill Splits", "By item, percentage or receipt") { ui.push { BillSplitPage() } } }
        if (settled.isNotEmpty()) item("settled") { FoldCard("Settled", "${settled.size}") { Column { for (one in settled) key(one.id) { PersonRow(one, inCard = true) } } } }
    }
}

@Composable
private fun PersonRow(person: PaybackLedger.Person, inCard: Boolean = false) {
    val ui = LocalUi.current
    val owes = person.netSen > 0
    CardRow(if (person.isSettled) R.drawable.ic_check else R.drawable.ic_glyph_person_fill, person.name, person.due?.let { "Due ${it.short}" } ?: Ledger.day(person.entries[0].at).short,
        amount = if (person.isSettled) "Settled" else Money.format(abs(person.netSen)), amountColor = if (person.isSettled) c.muted else if (owes) c.income else c.text,
        caption = if (person.isSettled) null else if (owes) "owes you" else "you owe", small = inCard) { ui.push { PersonPage(person.id) } }
}

@Composable
private fun PersonPage(id: String) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val screen = LocalScreen.current
    val now = book.paybacks.people.find { it.id == id }
    // The last record is gone, or they were joined with somebody else.
    LaunchedEffect(now == null) { if (now == null) ui.close(screen) }
    val person = lastKnown(now) ?: return Page("") {}
    var deleting by remember { mutableStateOf<PaybackLedger.Entry?>(null) }
    var newName by remember { mutableStateOf<String?>(null) }
    // A repayment goes at once, like every payment. What was lent or split asks first, because more hangs on it.
    fun delete(entry: PaybackLedger.Entry) { if (entry.isPayment) ui.write("Couldn't delete") { removeEntry(entry) } else deleting = entry }
    Page(person.name, actions = { MenuButton(R.drawable.ic_more_horiz, "Options", listOf(MenuItem("Rename", R.drawable.ic_edit) { newName = person.name })) }) {
        item("balance") {
            Column(Modifier.movingCard(22.dp).fillMaxWidth().padding(18.dp), Arrangement.spacedBy(6.dp)) {
                Text(if (person.isSettled) "All settled" else if (person.netSen > 0) "Owes you" else "You owe", style = F.subhead, color = c.muted)
                RollingText(Money.format(abs(person.netSen)), F.largeTitle, if (person.netSen > 0) c.income else c.text, least = 0.5f)
                person.due?.let { due ->
                    val late = due < Ledger.today()
                    Note("${if (late) "Was due" else "Due"} ${due.short}", color = if (late) c.warning else c.muted)
                }
            }
        }
        item("buttons") {
            val add = @Composable { modifier: Modifier -> BigButton("Add", modifier, fill = c.card, color = c.text) { ui.push(form = true) { PaybackForm(person.name) } } }
            val pay = @Composable { modifier: Modifier -> BigButton("Paid back", modifier) { ui.push(form = true) { RepayForm(person) } } }
            if (LocalDensity.current.fontScale >= 1.5f) Column(verticalArrangement = Arrangement.spacedBy(12.dp)) { add(Modifier); pay(Modifier) }
            else Row(Modifier.height(IntrinsicSize.Min), Arrangement.spacedBy(12.dp)) { add(Modifier.weight(1f).fillMaxHeight()); pay(Modifier.weight(1f).fillMaxHeight()) }
        }
        if (person.netSen > 0) item("ask") { BigButton("Ask for payment", fill = c.card, color = c.text) { ui.push { AskPage(person) } } }
        item("heading") { Heading("History") }
        item("history") {
            MovingRows(person.entries, { it.id }, Modifier.movingCard(24.dp).padding(horizontal = 18.dp, vertical = 6.dp)) { entry ->
                val loan = (entry.source as? PaybackLedger.Source.Loan)?.debt?.takeIf { entry.leftSen > 0 }
                SwipeDelete("entry", { delete(entry) }, 18.dp) {
                    HoldRow(MenuItem("Delete", R.drawable.ic_delete, color = c.error) { delete(entry) }, { ui.openEntry(entry, person.name) },
                        first = loan?.let { MenuItem("Paid back", R.drawable.ic_check) { ui.push(form = true) { RepayForm(person, it) } } }) { EntryRow(entry) }
                }
            }
        }
    }
    deleting?.let { entry ->
        val source = entry.source
        // Rows that were there before always stay.
        val rows = if (source is PaybackLedger.Source.Loan) book.confirmed.filter { it.extra.debtId == source.debt.id } else emptyList()
        val own = rows.any { it.extra.linkedPerson != true }
        fun remove() = ui.write("Couldn't delete") { removeEntry(entry) }
        Choose(if (source is PaybackLedger.Source.Bill) "Delete this split?" else "Delete this loan?",
            if (source is PaybackLedger.Source.Bill) "It is deleted for everyone in it" + if (source.bill.linked) ". The original transaction stays and its full cost counts again." else ", and so is the expense created for it."
            else if (rows.any { it.extra.linkedPerson == true }) "Transactions that were there before stay and count again." else if (own) "The transactions made for it can be deleted too." else "",
            if (own && source is PaybackLedger.Source.Loan) listOf(Triple("Delete loan, keep transactions", c.amber) { ui.write("Couldn't delete") { deleteDebt(source.debt.id, false) } }, Triple("Delete both", c.error) { remove() })
            else listOf(Triple("Delete", c.error) { remove() })) { deleting = null }
    }
    newName?.let { name ->
        AlertDialog({ newName = null }, {
            TextButton({ newName = null; ui.write { renamePerson(person.payee, name) } }) { Text("Save", style = F.subhead.semi, color = c.amber) }
        }, dismissButton = { TextButton({ newName = null }) { Text("Cancel", color = c.muted) } }, title = { Text("Rename", style = F.title3) }, containerColor = c.card, text = {
            Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                Text("A name you already use makes them one person.", style = F.subhead, color = c.muted)
                Input(name, "Name", Modifier.fillMaxWidth().heightIn(min = 48.dp)) { newName = it }
            }
        })
    }
}

private fun Ui.openEntry(entry: PaybackLedger.Entry, name: String) {
    when (val source = entry.source) {
        is PaybackLedger.Source.Loan -> push(form = true) { PaybackForm(name, source.debt, entry) }
        is PaybackLedger.Source.Bill -> push { BillSplitPage(source.bill.id) }
        is PaybackLedger.Source.BillPayment -> push { BillSplitPage(source.payment.billId) }
        else -> entry.transaction?.let { open(it) }
    }
}

@Composable
private fun EntryRow(entry: PaybackLedger.Entry) {
    val book = LocalBook.current
    val source = entry.source
    CardRow(when {
        source is PaybackLedger.Source.Loan -> if (entry.raises) R.drawable.ic_arrow_outward else R.drawable.ic_glyph_arrow_down_left
        source is PaybackLedger.Source.Bill -> R.drawable.ic_glyph_divide_circle
        else -> R.drawable.ic_check
    }, when (source) {
        is PaybackLedger.Source.Loan -> source.debt.note ?: source.debt.direction.label
        is PaybackLedger.Source.Bill -> source.bill.label
        else -> if (entry.raises) "You paid them back" else "They paid you back"
    }, Ledger.day(entry.at).short, amount = Money.format(entry.amountSen), amountColor = if (entry.isPayment) c.muted else if (entry.raises) c.income else c.text,
        caption = if (entry.isPayment) entry.transaction?.let { book.account(it.accountId)?.name } ?: "No account"
            else if (entry.leftSen == 0L) "Settled" else if (entry.leftSen < entry.amountSen) "${Money.format(entry.leftSen)} left" else if (entry.raises) "they owe" else "you owe",
        small = true, aligned = true)
}

// MARK: The bank's alerts

/** Says what Trekk linked by itself, then asks about payments that may belong to somebody, once no form is open. */
@Composable
fun PaybackNotice(store: Store, book: Book) {
    val ui = LocalUi.current
    var linked by remember(store) { mutableStateOf(emptyList<Transaction>()) }
    var asked by remember(store) { mutableStateOf<PaybackMatch.Match?>(null) }
    /** Closed without an answer: asked again the next time Trekk starts. */
    var later by remember(store) { mutableStateOf(emptySet<String>()) }
    LaunchedEffect(book, later) {
        val (told, match) = withContext(Dispatchers.IO) { store.writableDatabase.untoldPaybacks(book) to book.paybackMatches(System.currentTimeMillis()).firstOrNull { !it.sure && it.payment.id !in later } }
        linked = told
        asked = match
    }
    if (ui.stack.any { it.form }) return
    val match = asked
    if (linked.isNotEmpty()) {
        val ids = linked.map { it.id }
        fun close(block: Edit.() -> Unit) { linked = emptyList(); ui.write { block() } }
        AlertDialog({ close { toldPaybacks(ids) } }, { TextButton({ close { toldPaybacks(ids) } }) { Text("OK", color = c.amber) } },
            dismissButton = { TextButton({ close { undoPaybacks(ids) } }) { Text("Undo", color = c.amber) } },
            title = { Text("Added to Paybacks", style = F.title3) }, text = { Text(PaybackMatch.report(linked), Modifier.verticalScroll(rememberScrollState()), style = F.subhead, color = c.muted) }, containerColor = c.card)
    } else if (match != null) {
        fun answer(yes: Boolean) { asked = null; ui.write { answerPayback(match, yes) } }
        AlertDialog({ later = later + match.payment.id; asked = null }, { TextButton({ answer(true) }) { Text("Yes", color = c.amber) } },
            dismissButton = { TextButton({ answer(false) }) { Text("No", color = c.amber) } },
            title = { Text(match.question, style = F.title3) }, text = { Text(match.text(book.account(match.payment.accountId)?.name.orEmpty()), style = F.subhead, color = c.muted) }, containerColor = c.card)
    }
}

// MARK: Asking for it

/** What to send somebody who owes the user: a message, and the QR of the account the money should go to. */
@Composable
private fun AskPage(person: PaybackLedger.Person) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val context = LocalContext.current
    val accounts = book.payable.filter { it.extra.qr != null }.inOrder
    var chosen by rememberSaveable { mutableStateOf(ui.settings.getString("trekk.paybacks.qr", null)) }
    val account = accounts.find { it.id == chosen } ?: accounts.firstOrNull()
    val picture = account?.let { key(it.id) { rememberQrPicture(it) } }
    var amount by rememberSaveable { mutableStateOf(moneyText(person.netSen)) }
    /** Once the user has changed it, it stays as they wrote it. */
    var own by rememberSaveable { mutableStateOf<String?>(null) }
    val pay = picture?.details?.let { one -> one.number?.takeIf { !picture.hidesNumber }?.let { listOfNotNull("${one.bank} $it", one.holder?.let { name -> "($name)" }).joinToString(" ") } }
    val message = own ?: person.request(Money.parse(amount) ?: person.netSen, pay)
    var copied by remember { mutableStateOf(false) }
    LaunchedEffect(copied) { if (copied) { delay(1500); copied = false } }
    fun send() {
        if (picture != null) picture.send(message)
        else context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, message), null))
    }
    Page("Ask for payment", gap = 22.dp, moves = false, bottom = {
        val copy = @Composable { modifier: Modifier -> BigButton(if (copied) "Copied" else "Copy message", modifier, fill = c.card, color = c.text) {
            context.getSystemService(ClipboardManager::class.java).setPrimaryClip(ClipData.newPlainText(null, message)); copied = true
        } }
        val share = @Composable { modifier: Modifier -> BigButton(if (picture == null) "Share" else "Share QR", modifier) { send() } }
        if (LocalDensity.current.fontScale >= 1.5f) Column(verticalArrangement = Arrangement.spacedBy(12.dp)) { copy(Modifier); share(Modifier) }
        else Row(Modifier.height(IntrinsicSize.Min), Arrangement.spacedBy(12.dp)) { copy(Modifier.weight(1f).fillMaxHeight()); share(Modifier.weight(1f).fillMaxHeight()) }
    }) {
        item("amount") { HeroAmount("Amount", amount, { amount = it }) {} }
        if (picture != null) item("qr") {
            val size = picture.layout
            Box(Modifier.fillMaxWidth(), Alignment.Center) {
                Canvas(Modifier.width(if (size == QrLayout.POSTER) 200.dp else 300.dp).aspectRatio(size.width.toFloat() / size.height).clip(RoundedCornerShape(18.dp)).semantics { contentDescription = "QR of ${account.name}"; role = Role.Image }) { picture.draw(this) }
            }
        }
        if (accounts.size > 1) item("account") {
            Section { AccountPicker("Pay to", accounts, account?.id) { id -> chosen = id; ui.settings.edit().putString("trekk.paybacks.qr", id).apply() } }
        }
        item("message") { Section("Message") { InputRow(message, "Message", lines = 12) { own = it } } }
    }
}

// MARK: Forms

/** Where only one fits, a typed name takes the place of the chosen one. */
private fun names(chosen: List<String>, typed: String, many: Boolean = false) =
    if (!many) listOfNotNull(typed.trim().ifEmpty { chosen.firstOrNull() })
    else chosen + listOfNotNull(typed.trim().takeIf { it.isNotEmpty() && chosen.none { one -> same(one, it) } })

/** Names to tap, those chosen first. More than one only with [many]. What is [typed] and not among the chips yet counts all the same. */
@Composable
private fun PeopleField(known: List<String>, all: List<String>, typed: String, many: Boolean, asking: Asking, choose: (List<String>) -> Unit, type: (String) -> Unit) {
    val text = typed.trim()
    val chosen = if (many) all else if (text.isEmpty()) all.take(1) else emptyList()
    val focus = LocalFocusManager.current
    val others = known.filter { name -> chosen.none { same(it, name) } && (text.isEmpty() || NameRules.fold(name).contains(NameRules.fold(text))) }
    fun add(name: String) {
        val one = known.find { same(it, name) } ?: name
        if (!many) choose(listOf(one)) else if (chosen.none { same(it, one) }) choose(chosen + one)
        type("")
    }
    Asked(asking, Spot.PERSON, all + typed) {
        InputRow(typed, if (many && chosen.isNotEmpty()) "Add someone" else "Name", onDone = { if (text.isNotEmpty()) add(text); if (text.isEmpty() || !many) focus.clearFocus() }) { type(it) }
        val chips = chosen + others.take(12)
        if (chips.isNotEmpty()) MultiChoice(chips, chosen, { it }) { if (it in chosen) choose(chosen - it) else add(it) }
    }
}

/** The transaction that is already there for it: likely ones to tap, or any other. Without one a new record is made. */
@Composable
private fun RecordSection(rows: List<Transaction>, matches: List<Transaction>, selection: String?, select: (String?) -> Unit) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val chosen = rows.filter { it.id == selection }
    val shown = chosen.ifEmpty { matches.take(3) }
    if (shown.isEmpty() && rows.isEmpty()) return
    Section(if (chosen.isEmpty() && matches.isNotEmpty()) "Already recorded?" else null) {
        for (row in shown) key(row.id) {
            val on = row.id == selection
            FormRow(Modifier.clickable(role = Role.Checkbox) { select(if (on) null else row.id) }.semantics(mergeDescendants = true) { selected = on }) {
                Icon(painterResource(if (on) R.drawable.ic_check_circle_fill else R.drawable.ic_radio_button_unchecked), null, Modifier.size(22.dp), if (on) c.controlAccent else c.muted)
                Column(Modifier.weight(1f)) {
                    Text(row.title(null), style = F.body, color = c.text)
                    Note("${book.account(row.accountId)?.name.orEmpty()} · ${Ledger.day(row.occurredAt).dayText} ${clock(row.occurredAt)}")
                }
                Text(Money.format(row.amountSen ?: 0), style = F.body, color = c.text)
            }
        }
        if (chosen.isEmpty() && rows.isNotEmpty()) FormRow(Modifier.clickable(role = Role.Button) {
            ui.push { SpendingPicker("Choose a transaction", rows, { it.id == selection }) { select(it.id); ui.back() } }
        }) {
            Text("Choose from Transactions", Modifier.weight(1f), style = F.body, color = c.text)
            Icon(painterResource(R.drawable.ic_chevron_right), null, Modifier.size(20.dp), c.muted)
        }
    }
}

@Composable
private fun Book.freeRows(type: TransactionType?) = remember(this, type) { if (type == null) emptyList() else confirmed.filter { it.type == type && canShare(it) } }

/** The amount, or that of the transaction it belongs to, which can't be changed here. */
@Composable
private fun PaybackAmount(title: String, row: Transaction?, amount: String, asking: Asking, below: String? = null, onChange: (String) -> Unit) = Asked(asking, Spot.AMOUNT, amount, centered = true) {
    val note = @Composable { if (below != null) Text(below, style = F.caption, color = c.muted) }
    if (row == null) HeroAmount(title, amount, onChange) { note() }
    else Column(Modifier.fillMaxWidth().padding(vertical = 20.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
        Text(title.uppercase(), style = F.caption.spaced, color = c.muted)
        Text(Money.format(row.amountSen ?: 0), style = F.largeTitle.semi, color = c.text)
        note()
    }
}

/** Saves, and closes this form and the transaction it was opened from. */
private fun Ui.saveFrom(given: Transaction?, block: Edit.() -> Unit) = if (given == null) save(block = block) else write("Couldn't save", { back(); back() }, block)

private enum class PaybackKind(val label: String) { PAID("I paid"), THEY("They paid"), LOAN("Loan") }
private enum class PaybackShare(val label: String) { ALL("All theirs"), EQUAL("Split equally"), AMOUNTS("Amounts") }

/** Something that makes one owe the other: paid for them, paid by them, or a loan. [given]: the transaction this was opened from. */
@Composable
fun PaybackForm(name: String? = null, debt: Debt? = null, start: PaybackLedger.Entry? = null, given: Transaction? = null) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val draft = if (given == null) rememberDraft("payback", debt?.id ?: "new${name.orEmpty()}", debt) else null
    var kind by draft.keep("kind") { if (debt == null) PaybackKind.PAID else PaybackKind.LOAN }
    var direction by draft.keep("direction") { debt?.direction ?: Direction.LENT }
    var amount by draft.keep("amount") { moneyText(start?.amountSen ?: debt?.amountSen ?: given?.amountSen) }
    var people by draft.keep("people") { listOfNotNull(debt?.person ?: name) }
    var typed by draft.keep("typed") { "" }
    var share by draft.keep("share") { PaybackShare.ALL }
    /** By name. */
    var amounts by draft.keep("amounts") { emptyMap<String, String>() }
    var what by draft.keep("what") { debt?.note ?: given?.note.orEmpty() }
    var at by draft.keep("at") { start?.at ?: debt?.at ?: given?.occurredAt ?: System.currentTimeMillis() }
    var pick by draft.keep("pick") { CategoryPick() }
    var picked by draft.keep("picked") { false }
    var account by draft.keep("account") { start?.transaction?.accountId }
    var hasDue by draft.keep("hasDue") { debt?.due != null }
    var due by draft.keep("due") { debt?.due ?: Ledger.today().plusMonths(1) }
    var rowId by draft.keep("row") { given?.id ?: start?.transaction?.takeIf { it.extra.linkedPerson == true }?.id }
    val asking = rememberAsking()

    // Only the accountless share is recorded when a friend paid, so there is nothing to choose.
    val type = if (kind == PaybackKind.PAID) TransactionType.EXPENSE else if (kind == PaybackKind.LOAN) direction.start else null
    val row = rowId?.takeIf { type != null }?.let { book[Kinds.transactions][it] }
    val sen = row?.amountSen ?: Money.parse(amount) ?: 0
    // As they are written in Paybacks, or an amount typed for them is lost once their chip is there.
    val names = names(people, typed, many = kind == PaybackKind.PAID).map { one -> book.paybacks.people.find { same(it.name, one) }?.name ?: one }
    // Its transaction is the bank's, so only the rest of the loan can change.
    val fixed = given != null || debt != null && row?.extra?.linkedPerson == true
    /** What each of them owes, and the user's own part last. Null while the amounts don't fit. */
    val parts: List<Long>? = if (names.isEmpty()) null else when (share) {
        PaybackShare.ALL -> BillSplit.allocate(sen, names.map { 1L }) + 0L
        PaybackShare.EQUAL -> BillSplit.allocate(sen, (names + "").map { 1L }).let { it.drop(1) + it[0] } // the user first, as in SharedBill
        PaybackShare.AMOUNTS -> names.map { one -> amounts[one].orEmpty().let { if (it.isEmpty()) 0 else Money.parseBalance(it) } }.let { all ->
            if (null in all) null else all.filterNotNull().let { it + (sen - it.sum()) }.takeIf { it.last() >= 0 }
        }
    }
    fun clearRow() { if (!fixed) rowId = null }

    FormPage(if (debt != null) "Edit loan" else if (given != null) "Paid for someone" else "New payback", onSave = save@{
        if (row == null && Money.parse(amount) == null) return@save asking.ask(Spot.AMOUNT, Money.problem(amount))
        val first = names.firstOrNull() ?: return@save asking.ask(Spot.PERSON, "Choose or type a name.")
        names.firstNotNullOfOrNull(NameRules::problem)?.let { return@save asking.ask(Spot.PERSON, it) }
        if (kind == PaybackKind.LOAN) {
            val saved = (debt ?: Debt(newId(), "", direction, sen, at)).copy(person = first, direction = direction, amountSen = sen, at = at, due = due.takeIf { hasDue }, note = what)
            return@save ui.saveFrom(given) { saveDebt(saved, account, if (fixed && debt != null) null else row?.id) }
        }
        val mine = kind == PaybackKind.PAID
        if (mine && (parts == null || parts.dropLast(1).none { it > 0 })) return@save asking.ask(Spot.SUMMARY, if (parts == null) "The amounts are more than the total." else "Enter what each of them owes.")
        if (mine && row == null && account == null) return@save asking.ask(Spot.ACCOUNT, "Choose the account you paid from.")
        val base = book.newBill(null, row)
        val me = base.people[0].copy(paidSen = if (mine) sen else 0, amountSen = if (mine) parts!!.last() else sen)
        val others = if (mine) names.mapIndexed { i, one -> BillPerson(name = one, amountSen = parts!![i]) } else listOf(BillPerson(name = first, paidSen = sen))
        val title = what.trim().ifEmpty { row?.let { it.note ?: it.merchant.orEmpty() } ?: "Paid ${if (mine) "for" else "by"} ${names.joinToString(", ")}" }
        var bill = base.copy(title = title, totalSen = sen, lines = emptyList(), charges = emptyList(), people = listOf(me) + others,
            method = if (mine && share == PaybackShare.EQUAL) BillMethod.EQUAL else BillMethod.UNEVEN)
        if (row == null) bill = bill.copy(at = at, accountId = account.takeIf { mine }, categoryId = pick.categoryId, detail = pick.detail, subcategoryId = pick.subcategoryId)
        ui.saveFrom(given) { saveSharedBill(bill) }
    }) {
        if (debt == null && given == null) Segments(PaybackKind.entries, kind, { it.label }) { if (it != kind) { kind = it; clearRow() } }
        PaybackAmount(if (kind == PaybackKind.THEY) "Your share" else "Amount", row, amount, asking) { amount = it }
        if (kind == PaybackKind.LOAN && (debt == null || !fixed)) Segments(Direction.entries, direction, { if (it == Direction.LENT) "I lent" else "I borrowed" }) { if (it != direction) { direction = it; clearRow() } }
        Section(if (kind == PaybackKind.PAID) "Paid for" else if (kind == PaybackKind.THEY) "Paid by" else if (direction == Direction.LENT) "Who owes you" else "Who you owe") {
            PeopleField(remember(book) { book.paybacks.people.map { it.name } }, people, typed, kind == PaybackKind.PAID, asking, { people = it }) { typed = it }
        }
        if (kind == PaybackKind.PAID) {
            Segments(PaybackShare.entries, share, { it.label }) { share = it }
            if (names.isNotEmpty()) Section {
                names.forEachIndexed { i, one ->
                    if (share == PaybackShare.AMOUNTS) {
                        val field = @Composable { modifier: Modifier -> MoneyInput(amounts[one].orEmpty(), modifier, label = one, trailing = true, clearable = false) { amounts = amounts + (one to it) } }
                        if (LocalDensity.current.fontScale >= 1.5f) Column(Modifier.fillMaxWidth().padding(16.dp, 10.dp), Arrangement.spacedBy(6.dp)) { Text(one, style = F.body, color = c.text); field(Modifier) }
                        else LabelRow(one) { field(Modifier.width(150.dp)) }
                    }
                    else ValueRow(one, Money.format(parts?.get(i) ?: 0))
                }
                Asked(asking, Spot.SUMMARY, amounts) { ValueRow("You", parts?.let { Money.format(it.last()) } ?: "—") }
            }
        }
        Section {
            InputRow(what, if (kind == PaybackKind.LOAN) "Note (optional)" else "What for (optional)") { what = it; if (!picked) pick = book.suggestCategory(null, note = it) ?: CategoryPick() }
            if (kind != PaybackKind.LOAN && row == null) CategoryPicker(pick) { pick = it; picked = true }
            if (row == null) MomentRow("Date", at) { at = it }
            if (kind == PaybackKind.LOAN) {
                SwitchRow("Due date", hasDue) { hasDue = it }
                if (hasDue) DateRow("Due", due) { due = it }
            }
            if (row == null && kind != PaybackKind.THEY) Asked(asking, Spot.ACCOUNT, account) {
                AccountPicker(if (type == TransactionType.INCOME) "Received in" else "Paid from", book.payable, account, "No account".takeIf { kind == PaybackKind.LOAN }) { account = it }
            }
        }
        if (type != null && !fixed) RecordSection(book.freeRows(type), remember(book, type, sen, at, account, what) { book.billMatches(type, sen, at, account, what) }, rowId) { rowId = it }
    }
}

/** Money that settles what is open, or a part of it. [debt]: only this loan. [given]: the transaction this was opened from. */
@Composable
fun RepayForm(person: PaybackLedger.Person? = null, debt: Debt? = null, given: Transaction? = null) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val ledger = remember { book.paybacks } // as it was when the form opened: saving must not change it under the closing form
    val open = if (debt != null) ledger.leftSen(debt) else abs(person?.netSen ?: 0)
    val draft = if (given == null) rememberDraft("repay", debt?.id ?: person?.id, open) else null
    var incoming by draft.keep("incoming") { if (given != null) given.type == TransactionType.INCOME else if (debt != null) debt.direction == Direction.LENT else (person?.netSen ?: 0) >= 0 }
    var amount by draft.keep("amount") { moneyText(open) }
    var people by draft.keep("people") {
        // The bank often writes their whole name.
        val bank = " ${NameRules.fold(given?.detectedName.orEmpty())} "
        listOfNotNull(person?.name ?: ledger.open.find { " ${NameRules.fold(it.name)} " in bank }?.name)
    }
    var typed by draft.keep("typed") { "" }
    var at by draft.keep("at") { System.currentTimeMillis() }
    var account by draft.keep<String?>("account") { null }
    var rowId by draft.keep("row") { given?.id }
    val asking = rememberAsking()
    val type = if (incoming) TransactionType.INCOME else TransactionType.EXPENSE
    val row = rowId?.let { book[Kinds.transactions][it] }
    val sen = row?.amountSen ?: Money.parse(amount) ?: 0
    val name = names(people, typed).firstOrNull()
    /** What is open afterwards, when it isn't simply settled. */
    val after = (person ?: name?.let { one -> ledger.people.find { same(it.name, one) } })?.takeIf { sen > 0 }?.let { who ->
        val left = who.netSen - if (incoming) sen else -sen
        if (left == 0L) "Settled" else if (left > 0) "${who.name} then owes you ${Money.format(left)}" else "You then owe ${who.name} ${Money.format(-left)}"
    }
    FormPage("Paid back", onSave = save@{
        if (row == null && Money.parse(amount) == null) return@save asking.ask(Spot.AMOUNT, Money.problem(amount))
        if (name == null) return@save asking.ask(Spot.PERSON, "Choose or type a name.")
        NameRules.problem(name)?.let { return@save asking.ask(Spot.PERSON, it) }
        ui.saveFrom(given) { if (debt != null) payBack(debt.id, sen, at, account, row?.id) else settleUp(name, incoming, sen, at, account, row?.id) }
    }) {
        if (debt == null && given == null) Segments(listOf(true, false), incoming, { if (it) "They paid me" else "I paid them" }) { if (it != incoming) { incoming = it; rowId = null } }
        PaybackAmount("Amount", row, amount, asking, after) { amount = it }
        if (person == null) Section(if (incoming) "Who paid you back" else "Who you paid back") {
            // Who owes exactly this first.
            val wanted = if (incoming) sen else -sen
            PeopleField(ledger.people.sortedByDescending { sen > 0 && it.netSen == wanted }.map { it.name }, people, typed, false, asking, { people = it }) { typed = it }
        }
        if (row == null) Section {
            MomentRow("Date", at) { at = it }
            AccountPicker(if (incoming) "Received in" else "Paid from", book.payable, account, "No account") { account = it }
        }
        if (given == null) RecordSection(book.freeRows(type), remember(book, type, sen, at, account, name) { book.billMatches(type, sen, at, account, name) }, rowId) { rowId = it }
    }
}

/** What a transaction can become in Paybacks, from its own form. */
@Composable
fun PaybackActions(row: Transaction) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val opener = @Composable { title: String, page: @Composable () -> Unit ->
        FormRow(Modifier.clickable(role = Role.Button) { ui.push(form = true, content = page) }) {
            Text(title, Modifier.weight(1f), style = F.body, color = c.text)
            Icon(painterResource(R.drawable.ic_chevron_right), null, Modifier.size(20.dp), c.muted)
        }
    }
    if (row.type == TransactionType.EXPENSE) {
        opener("Paid for someone") { PaybackForm(given = row) }
        opener("Split this transaction") { BillEditor(expense = row) { ui.back() } }
        if (book.paybacks.oweSen > 0) opener("I paid someone back") { RepayForm(given = row) }
    } else if (row.type == TransactionType.INCOME) opener("Someone paid me back") { RepayForm(given = row) }
}
