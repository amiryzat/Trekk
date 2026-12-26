package com.amiryzat.trekk.ui

import androidx.compose.animation.*
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.amiryzat.trekk.R
import com.amiryzat.trekk.*
import com.amiryzat.trekk.domain.*
import kotlinx.coroutines.delay
import java.time.LocalDate
import java.time.YearMonth
import kotlin.math.roundToInt

/** Every payment, on a page of its own without the tab bar. Opened from Home and More. */
@Composable
fun TransactionsPage() {
    val ui = LocalUi.current
    val book = LocalBook.current
    val today = Ledger.today()
    /** Everything the list is narrowed by, with the search, the dates and the order. */
    var all by rememberSaveable(stateSaver = filterSaver) { mutableStateOf(TransactionFilter(period = DatePeriod.THIS_MONTH)) }
    val filter = remember(all, book) { all.known(book) }
    val parts = filter.parts(book).filter { it.first != FilterPart.Query && it.first != FilterPart.Dates } // the search field and the panel show those
    val narrowed = filter.removing(FilterPart.Dates).isOn
    val found = remember(book, filter, today) { filter.apply(book, today) }
    val breakdown = filter.breakdown
    val (slices, net) = remember(found, filter) { Ledger.categorySpending(found, book.categories, breakdown ?: Breakdown.SPENDING) }
    val days = remember(found, filter.sort) {
        if (filter.sort.isByAmount) emptyList() else found.groupBy { Ledger.day(it.occurredAt) }.toList().sortedBy { it.first }.let { if (filter.sort == TransactionSort.NEWEST) it.reversed() else it.map { (d, rows) -> d to rows.reversed() } }
    }
    // In portions, so a long list still builds only what is on screen.
    val ranked = remember(found, filter.sort) { if (filter.sort.isByAmount) Ledger.byAmount(found, filter.sort == TransactionSort.HIGHEST).chunked(20) else emptyList() }
    val state = rememberLazyListState()
    val focus = LocalFocusManager.current
    LaunchedEffect(state.isScrollInProgress) { if (state.isScrollInProgress) focus.clearFocus() }
    val above = 1 + (if (parts.isNotEmpty()) 1 else 0) + (if (breakdown != null || narrowed && found.isNotEmpty()) 1 else 0) // the search row, the chips and the card
    val onTop by remember(days, above) { derivedStateOf { days.getOrNull(state.firstVisibleItemIndex - above)?.first } }

    FilterPanel(filter, found.size, sorts = true, rises = true, { all = it }) {
        Page("Transactions", actions = {
            Text(onTop?.dayText.orEmpty(), Modifier.semantics { onTop?.let { contentDescription = it.show("EEEE d MMMM yyyy") } }, style = F.caption.semi, color = c.muted)
            MenuButton(R.drawable.ic_swap_vert, "Sort and calendar", listOf(MenuItem("Calendar", R.drawable.ic_calendar_today) { val start = all; ui.push { TransactionCalendarPage(start) } }) +
                TransactionSort.entries.map { MenuItem(it.title, if (it == filter.sort) R.drawable.ic_check else R.drawable.ic_swap_vert) { all = all.copy(sort = it) } })
            if (book.accounts.isNotEmpty()) IconButton({ ui.push(form = true) { TransactionForm() } }) { Icon(painterResource(R.drawable.ic_add), "Add transaction", tint = c.amber) }
        }, state = state, room = panelHeight) {
            item("search") {
                Row(Modifier.fillMaxWidth().height(48.dp).clip(CircleShape).background(c.card).padding(start = 14.dp, end = 8.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                    Icon(painterResource(R.drawable.ic_search), null, Modifier.size(22.dp), c.muted)
                    Input(all.query.orEmpty(), "Search", Modifier.weight(1f), caps = KeyboardCapitalization.None) { all = all.copy(query = it.ifEmpty { null }) }
                }
            }
            if (parts.isNotEmpty()) item("chips") { FilterChips(filter, parts) { all = it } }
            val result = if (narrowed && found.isNotEmpty()) filter.result(found) else null
            if (breakdown != null) item("spending") {
                CategoryRingCard(if (breakdown == Breakdown.INCOME) "Income by Category" else "Spending by Category", listOfNotNull(filter.span(today)?.title ?: "All time", result), slices, net, breakdown == Breakdown.INCOME) { slice ->
                    all = filter.copy(categoryIds = slice.categoryIds.filterNotNull().toSet(), noCategory = null in slice.categoryIds)
                }
            } else if (result != null) item("result") { Box(Modifier.fillMaxWidth().movingCard(22.dp).padding(18.dp)) { RollingText(result, F.caption, c.muted) } }
            items(days, { it.first.toEpochDay() }) { (day, rows) -> DayCard(day.show("EEEE d MMMM"), rows) }
            itemsIndexed(ranked, { i, _ -> "ranked $i" }) { i, rows -> DayCard(if (rows.size == 1) "${i * 20 + 1}" else "${i * 20 + 1} – ${i * 20 + rows.size}", rows, showDate = true) }
            if (found.isEmpty()) emptyBelow("No transactions found", R.drawable.ic_search)
        }
    }
}

@Composable
private fun DayCard(title: String, rows: List<Transaction>, hidden: Boolean = false, showDate: Boolean = false) = Column {
    Text(title, Modifier.padding(top = 8.dp, bottom = 10.dp).semantics { heading() }, style = F.headline, color = c.text)
    MovingRows(rows, { it.id }, Modifier.movingCard(24.dp).padding(horizontal = 18.dp, vertical = 6.dp)) { TransactionRow(it, showDate = showDate, duplicates = true, hidden = hidden) }
}

/** Everything that went in or out of one account, transfers included. */
@Composable
fun AccountTransactionsPage(id: String) {
    val book = LocalBook.current
    val days = remember(book, id) { book.of(id).groupBy { Ledger.day(it.occurredAt) }.toList() }
    Page(lastKnown(book.account(id))?.name.orEmpty()) {
        items(days, { it.first.toEpochDay() }) { (day, rows) -> DayCard(day.show("EEEE d MMMM"), rows, LocalUi.current.balancesHidden) }
        if (days.isEmpty()) emptyPage("No transactions yet", R.drawable.ic_inbox)
    }
}

/** A month of days with what was spent on each. Tapping a day shows its transactions. The month replaces the filter's dates. */
@Composable
private fun TransactionCalendarPage(filter: TransactionFilter) {
    val book = LocalBook.current
    val today = Ledger.today()
    var month by remember { mutableStateOf(YearMonth.from(today)) }
    var day by remember { mutableStateOf<LocalDate?>(today) }
    val shown = remember(book, month) {
        filter.copy(period = null, from = month.atDay(1), to = month.atEndOfMonth()).apply(book, today)
    }
    val spent = remember(shown) { shown.groupBy { Ledger.day(it.occurredAt) }.mapValues { (_, rows) -> rows.sumOf(Ledger::spendingSen) } }
    val summary = filter.removing(FilterPart.Dates).removing(FilterPart.Sort).summary(book)
    fun step(months: Long) { month = month.plusMonths(months); day = today.takeIf { YearMonth.from(it) == month } }

    Page("Calendar") {
        if (summary.isNotEmpty()) item { Note("Only $summary") }
        item {
            Column(Modifier.card(22.dp).padding(12.dp), Arrangement.spacedBy(6.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    IconButton({ step(-1) }) { Icon(painterResource(R.drawable.ic_chevron_left), "Previous month", tint = c.amber) }
                    Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                        Text(month.atDay(1).show("MMMM yyyy"), style = F.headline, color = c.text)
                        RollingText("Spent ${Money.format(spent.values.sum())}", F.caption, c.muted)
                    }
                    IconButton({ step(1) }) { Icon(painterResource(R.drawable.ic_chevron_right), "Next month", tint = c.amber) }
                }
                Row { for (letter in "MTWTFSS") Box(Modifier.weight(1f), Alignment.Center) { Text("$letter", style = F.caption2.semi, color = c.muted) } }
                // Blank cells around the month, for weeks that start on Monday.
                val cells = List(month.atDay(1).dayOfWeek.value - 1) { null } + (1..month.lengthOfMonth()).map(month::atDay)
                for (week in cells.chunked(7)) Row(horizontalArrangement = Arrangement.spacedBy(2.dp)) {
                    for (date in week + List(7 - week.size) { null }) {
                        if (date == null) Spacer(Modifier.weight(1f))
                        else {
                            val sen = spent[date] ?: 0L
                            val on = date == day
                            Column(Modifier.weight(1f).heightIn(min = 48.dp).clip(RoundedCornerShape(10.dp)).background(if (on) c.actionFill else c.card)
                                .clickable(role = Role.Button) { day = date }
                                .clearAndSetSemantics { contentDescription = "${date.show("d MMMM")}, ${if (sen == 0L) "nothing spent" else "spent ${Money.format(sen)}"}"; selected = on; role = Role.Button; onClick { day = date; true } },
                                Arrangement.Center, Alignment.CenterHorizontally) {
                                Text("${date.dayOfMonth}", style = if (date == today) F.subhead.bold else F.subhead, color = if (on) c.onAction else if (date == today) c.amber else c.text)
                                Fit(if (sen == 0L) " " else Money.plain(sen), F.caption2, if (on) c.onAction else if (sen < 0) c.income else c.muted, least = 0.6f)
                            }
                        }
                    }
                }
            }
        }
        day?.let { chosen ->
            val rows = shown.filter { Ledger.day(it.occurredAt) == chosen }
            item { Text(chosen.show("EEEE d MMMM"), Modifier.padding(top = 6.dp).semantics { heading() }, style = F.headline, color = c.text) }
            item {
                if (rows.isEmpty()) Note("Nothing on this day.")
                else Rows(Modifier.card(24.dp).padding(horizontal = 18.dp, vertical = 6.dp), inset = 50.dp) { for (t in rows) key(t.id) { TransactionRow(t, showDate = false, duplicates = true) } }
            }
        }
    }
}

/** One line of the Items editor. The amount is for the whole line. */
private data class ItemLine(val name: String = "", val amount: String = "", val quantity: Int = 1) : java.io.Serializable

/** Null when an amount can't be read. An empty one is RM0.00, and a line with nothing in it isn't kept. */
private fun List<ItemLine>.receipt(): List<ReceiptLine>? = filter { it.name.isNotBlank() || it.amount.isNotBlank() }.map {
    ReceiptLine(it.name.trim().ifEmpty { "Item" }, if (it.amount.isBlank()) 0 else Money.parseBalance(it.amount) ?: return null, it.quantity.takeIf { n -> n != 1 })
}

/** A text row that offers what was written there before while it is being filled in. */
@Composable
private fun PastInputRow(value: String, hint: String, past: List<String>, onChange: (String) -> Unit) {
    val focus = LocalFocusManager.current
    val view = remember { BringIntoViewRequester() }
    val keyboard = WindowInsets.ime.getBottom(LocalDensity.current)
    var editing by remember { mutableStateOf(false) }
    // Keeps the suggestions above the keyboard, also when typing adds a line higher up ("Auto") that pushes them down.
    LaunchedEffect(editing, value, keyboard) { if (editing) { delay(100); view.bringIntoView() } }
    Column(Modifier.bringIntoViewRequester(view).onFocusChanged { editing = it.hasFocus }) {
        InputRow(value, hint, onChange = onChange)
        val matches = if (editing) PastDetails.matches(value, past) else emptyList()
        if (matches.isNotEmpty()) Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(start = 12.dp, end = 12.dp, bottom = 10.dp), Arrangement.spacedBy(8.dp)) {
            for (text in matches) Box(Modifier.clip(CircleShape).background(c.raised).clickable(role = Role.Button) { onChange(text); focus.clearFocus() }
                .heightIn(min = 42.dp).widthIn(max = 240.dp).padding(horizontal = 14.dp, vertical = 6.dp), Alignment.Center) {
                Text(text, style = F.subhead.semi, color = c.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
    }
}

/** Adds a transaction, edits one, or turns a review item into one. [scan] is what a receipt photo suggested, [start] fills in the form. */
@Composable
fun TransactionForm(editing: Transaction? = null, scan: Receipt? = null, source: Source = Source.MANUAL, start: Template? = null, copy: Transaction? = null) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val current = book[Kinds.transactions][editing?.id]
    current?.extra?.groupId?.let { return BillSplitPage(it) }
    val now = remember { System.currentTimeMillis() }
    /** What the form starts with: the row being edited, or a copy to save as a new one. */
    val seed = editing ?: copy
    val draft = if (scan == null && copy == null && start == null) rememberDraft("transaction", editing?.id, editing) else null
    var type by draft.keep("type") { seed?.type ?: start?.type ?: TransactionType.EXPENSE }
    var amount by draft.keep("amount") { (seed?.amountSen ?: scan?.amountSen)?.let(Money::plain).orEmpty() }
    var at by draft.keep("at") { seed?.occurredAt ?: scan?.day?.let { kl(now).with(it).toInstant().toEpochMilli() } ?: now }
    var account by draft.keep("account") { if (seed != null) seed.accountId else if (scan != null) null else book.accounts.firstOrNull()?.id }
    var destination by draft.keep("destination") { seed?.destinationId }
    var category by draft.keep("category") { seed?.categoryId }
    var automatic by draft.keep("automatic") { seed?.autoCategory == true }
    var picked by draft.keep("picked") { false }
    var merchant by draft.keep("merchant") { (seed?.merchant ?: scan?.merchant).orEmpty() }
    var note by draft.keep("note") { seed?.note.orEmpty() }
    var method by draft.keep("method") { seed?.method }
    var detail by draft.keep("detail") { seed?.extra?.detail }
    var leftOut by draft.keep("leftOut") { seed?.extra?.leftOut == true }
    val lines = draft.keepList("lines") { (seed?.extra?.items ?: scan?.items).orEmpty().map { ItemLine(it.name, Money.plain(it.amountSen), it.quantity ?: 1) } }
    var showItems by remember { mutableStateOf(false) }
    var sentence by draft.keep("sentence") { "" }
    /** What the sentence said last. */
    var entry by draft.keep("entry") { QuickDraft() }
    var deleting by remember { mutableStateOf(false) }
    val transfer = type == TransactionType.TRANSFER

    fun choose(id: String?) {
        if (id == category) return
        category = id
        if (detail !in book.category(id)?.extra?.details.orEmpty()) detail = null
    }
    /** The account filled in by default can't also be where the money goes. */
    fun askForSource() { if (type == TransactionType.TRANSFER && destination == account) account = null }
    /** Fills in the form as the sentence is typed. */
    fun read(text: String) {
        sentence = text
        val old = entry
        val new = QuickEntry.read(text, now, book.accounts, book.categories) { AlertPipeline.suggestCategory(it, book.transactions, book.categories) }
        entry = new
        type = QuickEntry.follow(type, new.type, old.type, TransactionType.EXPENSE)
        amount = QuickEntry.follow(amount, new.amountSen?.let(Money::plain), old.amountSen?.let(Money::plain), "")
        at = QuickEntry.follow(at, new.at, old.at, now)
        merchant = QuickEntry.follow(merchant, new.merchant, old.merchant, "")
        note = QuickEntry.follow(note, new.note, old.note, "")
        account = QuickEntry.follow(account, new.accountId, old.accountId, book.accounts.firstOrNull()?.id)
        destination = QuickEntry.follow(destination, new.destinationId, old.destinationId, null)
        askForSource()
        if (type != TransactionType.TRANSFER && account == null) account = book.accounts.firstOrNull()?.id
    }
    fun use(t: Template) {
        type = t.type
        if (t.amountSen != null) amount = Money.plain(t.amountSen)
        // An account or category that is gone counts as none.
        book.account(t.accountId)?.let { account = it.id }
        destination = book.account(t.destinationId)?.id.takeIf { t.type == TransactionType.TRANSFER }
        askForSource()
        category = book.category(t.categoryId)?.id.takeIf { t.type != TransactionType.TRANSFER }
        detail = t.detail.takeIf { category != null }
        automatic = false; picked = category != null
        merchant = t.merchant.orEmpty(); note = t.note.orEmpty(); method = t.method
    }
    LaunchedEffect(Unit) { start?.let(::use) }

    // Suggests a category from the shop's name until the user picks one. Saved rows keep theirs.
    LaunchedEffect(merchant, type, entry) {
        if (type == TransactionType.TRANSFER) { choose(null); automatic = false; return@LaunchedEffect }
        destination = null
        if (picked || (editing != null && editing.status != Status.NEEDS_REVIEW) || (category != null && !automatic)) return@LaunchedEffect
        // The sentence may say more than the shop's name: "dinner at …".
        choose(entry.categoryId?.takeIf { merchant == entry.merchant.orEmpty() }
            ?: if (merchant.isNotBlank()) AlertPipeline.suggestCategory(merchant, book.transactions, book.categories, type) else null)
        automatic = category != null
    }

    FormPage(if (editing == null) "New transaction" else "Edit transaction", onSave = {
        val sen = Money.parse(amount)
        val items = lines.receipt()
        if (sen == null) ui.problem = "Couldn't save" to Money.problem(amount)
        else if (items == null) ui.problem = "Couldn't save" to "Check the amounts of the items."
        else ui.save {
            val base = seed ?: Transaction(newId(), type, sen, at, "", source = source, createdAt = now, updatedAt = now)
            // Read again: another phone may have changed the row while the form was open.
            val row = book[Kinds.transactions][base.id] ?: base
            // Only what this form shows: a debt or bill split may be linked to it.
            val extra = (if (transfer) row.extra else row.extra.copy(leftOut = true.takeIf { leftOut }, items = items.ifEmpty { null })).copy(detail = detail.takeIf { !transfer && category != null })
            saveTransaction(row.copy(type = type, amountSen = sen, occurredAt = at, accountId = account.orEmpty(), destinationId = destination, categoryId = category,
                merchant = merchant, note = note, method = method, extra = extra))
        }
    }) {
        if (current != null && book.canShare(current)) TransactionSplitActions(current)
        if (seed == null && scan == null) Section {
            Input(sentence, "Type it: lunch 15 at mamak", Modifier.fillMaxWidth().heightIn(min = 52.dp).padding(16.dp, 10.dp), onChange = ::read)
            val templates = remember(book) { book.items(TemplateType).sortedBy { it.name.lowercase() } }
            if (templates.isNotEmpty()) Picker("Use a template", templates, null, { it?.name ?: "Choose…" }) { it?.let(::use) }
        }
        if (scan != null) Section { FormText("Check the scanned amount, merchant and date, then choose the paying account. Nothing is recorded until you tap Save." +
            if (scan.day == null) "\n\nNo receipt date was recognised. The date below defaults to today; change it if needed." else "") }
        TypeSelector(type) { type = it }
        Section("Amount") {
            MoneyRow(amount, large = true) { amount = it }
            // Quiet while a decimal is still being typed.
            if (amount.isNotEmpty() && !amount.endsWith(".") && Money.parse(amount) == null) FormText(Money.problem(amount), c.error, F.caption)
        }
        Section {
            MomentRow("Date", at) { at = it }
            RecordPicker(when (type) { TransactionType.TRANSFER -> "From account"; TransactionType.EXPENSE -> "Paid from"; else -> "Received in" }, book.accounts, account, { it.name }, null) { account = it }
            if (transfer) RecordPicker("To account", book.accounts, destination, { it.name }, null) { destination = it }
            else CategoryPicker(category, income = type == TransactionType.INCOME) { id, name -> choose(id); if (name != null) detail = name; automatic = false; picked = true }
            if (!transfer) SubcategoryPicker(book.category(category), detail) { detail = it }
            if (automatic && !transfer) FormText("Auto · Save to confirm", style = F.caption)
        }
        Section("Details") {
            PastInputRow(merchant, "Merchant (optional)", remember(book, type) { PastDetails.list(book.transactions, type) { it.merchant } }) { merchant = it }
            PastInputRow(note, "Note (optional)", remember(book, type) { PastDetails.list(book.transactions, type) { it.note } }) { note = it }
            Picker("Payment method", listOf(null) + PaymentMethod.entries, method, { it?.label ?: "None" }) { method = it }
            editing?.csvMetadata?.let { csvFields(it)["labels"] }?.takeIf { it.isNotEmpty() }?.let { ValueRow("Imported labels", it) }
        }
        if (!transfer) {
            val sum = lines.receipt()?.takeIf { it.isNotEmpty() }?.sumOf { it.amountSen }
            val total = Money.parse(amount)
            Section(footer = if (sum != null && total != null && sum != total) "The items add up to ${Money.format(sum)}, not ${Money.format(total)}. You can still save." else null) {
                FormRow(Modifier.clickable(onClickLabel = if (showItems) "Hide items" else "Show items", role = Role.Button) { showItems = !showItems }) {
                    Text("Items", Modifier.weight(1f), style = F.body, color = c.text)
                    Text(if (lines.isEmpty()) "Optional" else "${lines.size}", style = F.body, color = c.muted)
                    Icon(painterResource(if (showItems) R.drawable.ic_keyboard_arrow_down else R.drawable.ic_chevron_right), null, Modifier.size(20.dp), c.muted)
                }
                if (showItems) {
                    lines.forEachIndexed { i, line ->
                        Column {
                            RemovableRow(line.name.ifEmpty { "item" }, { lines.removeAt(i) }) { Input(line.name, "Item name", Modifier.weight(1f)) { lines[i] = line.copy(name = it) } }
                            Row(Modifier.fillMaxWidth().padding(start = 16.dp, end = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                                MoneyInput(line.amount, Modifier.weight(1f), negative = true) { lines[i] = line.copy(amount = it) }
                                IconButton({ lines[i] = line.copy(quantity = line.quantity - 1) }, enabled = line.quantity > 1) { Icon(painterResource(R.drawable.ic_arrow_downward), "One fewer", Modifier.size(18.dp), if (line.quantity > 1) c.amber else c.muted) }
                                Text("× ${line.quantity}", style = F.subhead, color = c.muted)
                                IconButton({ lines[i] = line.copy(quantity = line.quantity + 1) }) { Icon(painterResource(R.drawable.ic_arrow_upward), "One more", Modifier.size(18.dp), c.amber) }
                            }
                        }
                    }
                    ActionRow("Add item", icon = R.drawable.ic_add) { lines += ItemLine() }
                }
            }
            Section(footer = "It still changes the account's balance, but isn't counted in spending, income or budgets.") { SwitchRow("Leave out of spending", leftOut) { leftOut = it } }
        }
        Section { ActionRow("Save as Template", center = true) {
            val name = listOf(merchant, note, book.category(category)?.name.orEmpty()).firstOrNull { it.isNotBlank() }?.trim().orEmpty()
            val template = Template(newId(), name, type, Money.parse(amount), account, destination.takeIf { transfer }, category, detail, merchant, note, method)
            ui.push(form = true) { TemplateForm(template, isNew = true) }
        } }
        if (editing != null) Section { ActionRow("Delete Transaction", c.error, center = true) { deleting = true } }
    }
    if (deleting && editing != null) Ask("Delete Transaction", "This transaction will be permanently removed.", "Delete", close = { deleting = false }) { ui.save("Couldn't delete") { deleteTransaction(editing.id) } }
}

/** Expense, Income, Transfer or Refund. The chosen one is orange and slides, as in the Statistics period panel. */
@Composable
private fun TypeSelector(type: TransactionType, onSelect: (TransactionType) -> Unit) {
    val types = listOf(TransactionType.EXPENSE, TransactionType.INCOME, TransactionType.TRANSFER, TransactionType.REFUND)
    val at = animateFloatAsState(types.indexOf(type).coerceAtLeast(0).toFloat(), snappy(), label = "type")
    val fill = c.actionFill
    Row(Modifier.fillMaxWidth().card(13.dp).padding(4.dp).drawBehind {
        val width = size.width / types.size
        drawRoundRect(fill, Offset(at.value * width, 0f), Size(width, size.height), CornerRadius(9.dp.toPx()))
    }.semantics { selectableGroup() }) {
        for (item in types) {
            val ink by animateColorAsState(if (item == type) c.onAction else c.text, snappy(), label = "type text")
            Box(Modifier.weight(1f).heightIn(min = 42.dp).clip(RoundedCornerShape(9.dp)).clickable(role = Role.RadioButton) { onSelect(item) }
                .semantics { selected = item == type }.padding(4.dp, 6.dp), Alignment.Center) { Fit(item.label, F.subhead.semi, ink, least = 0.6f) }
        }
    }
}
