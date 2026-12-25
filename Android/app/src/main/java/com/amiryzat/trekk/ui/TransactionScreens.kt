package com.amiryzat.trekk.ui

import androidx.compose.animation.*
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.items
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
import androidx.compose.ui.focus.onFocusChanged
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

@Composable
fun TransactionsTab() {
    val book = LocalBook.current
    val today = Ledger.today()
    var search by rememberSaveable { mutableStateOf("") }
    var filtering by rememberSaveable { mutableStateOf(false) }
    var from by rememberSaveable { mutableStateOf(today.withDayOfMonth(1)) }
    var to by rememberSaveable { mutableStateOf(today) }
    var newest by rememberSaveable { mutableStateOf(true) }
    var kind by rememberSaveable { mutableStateOf<TransactionType?>(null) }
    var categoryId by rememberSaveable { mutableStateOf<String?>(null) }
    var accountId by rememberSaveable { mutableStateOf<String?>(null) }
    val ui = LocalUi.current
    val filter = TransactionFilter(type = kind, categoryId = categoryId, accountId = accountId).known(book)
    /** Type, category and account, together with the search and dates that have their own controls on this screen. */
    fun whole() = filter.copy(query = search.trim().ifEmpty { null }, from = if (filtering) minOf(from, to) else null, to = if (filtering) maxOf(from, to) else null)
    fun apply(all: TransactionFilter) {
        kind = all.type; categoryId = all.categoryId; accountId = all.accountId; search = all.query.orEmpty()
        filtering = all.from != null
        all.from?.let { from = it; to = all.to ?: it }
    }
    fun openFilters() { val start = whole(); ui.push(form = true) { FilterPage(start, ::apply) } }
    val dates = if (filtering) from to to else null
    val found = remember(book, search, dates, filter.type, filter.categoryId, filter.accountId) {
        Ledger.filter(book.transactions, search, dates, book.accounts, book.categories).let { if (filter.isOn) it.filter(filter::matches) else it }
    }
    val (slices, net) = remember(found, dates, today) { Ledger.categorySpending(found, book.categories, if (dates == null) YearMonth.from(today) else null) }
    val days = remember(found, newest) { found.groupBy { Ledger.day(it.occurredAt) }.toList().sortedBy { it.first }.let { if (newest) it.reversed() else it.map { (d, rows) -> d to rows.reversed() } } }
    val state = rememberLazyListState()
    val focus = LocalFocusManager.current
    LaunchedEffect(state.isScrollInProgress) { if (state.isScrollInProgress) focus.clearFocus() }
    val above = 2 // the search row and the spending card
    val onTop by remember(days, above) { derivedStateOf { days.getOrNull(state.firstVisibleItemIndex - above)?.first } }

    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        Box(Modifier.padding(start = 20.dp, end = 8.dp, top = 8.dp)) {
            TabTitle("Transactions") {
                Text(onTop?.dayText.orEmpty(), Modifier.semantics { onTop?.let { contentDescription = it.show("EEEE d MMMM yyyy") } }, style = F.caption.semi, color = c.muted)
                MenuButton(R.drawable.ic_swap_vert, "Sort, filter and calendar", listOf(MenuItem("Calendar", R.drawable.ic_calendar_today) { val start = whole(); ui.push { TransactionCalendarPage(start) } },
                    MenuItem("Filters", R.drawable.ic_tune) { openFilters() }, MenuItem("Newest first", if (newest) R.drawable.ic_check else R.drawable.ic_arrow_downward) { newest = true },
                    MenuItem("Oldest first", if (newest) R.drawable.ic_arrow_upward else R.drawable.ic_check) { newest = false }))
            }
        }
        androidx.compose.foundation.lazy.LazyColumn(Modifier.weight(1f).softTop(state, 0.dp), state, PaddingValues(20.dp, 4.dp, 20.dp, 28.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            item("search") {
                Column {
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Row(Modifier.weight(1f).height(48.dp).clip(CircleShape).background(c.card).padding(start = 14.dp, end = 8.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                            Icon(painterResource(R.drawable.ic_search), null, Modifier.size(22.dp), c.muted)
                            Input(search, "Search", Modifier.weight(1f), caps = KeyboardCapitalization.None) { search = it }
                        }
                        Box(Modifier.size(48.dp).clip(CircleShape).background(c.card).clickable(role = Role.Button) { filtering = !filtering }, Alignment.Center) {
                            Icon(painterResource(if (filtering) R.drawable.ic_event_available else R.drawable.ic_calendar_today), if (filtering) "Hide date filter" else "Filter by date", Modifier.size(22.dp), if (filtering) c.amber else c.text)
                        }
                    }
                    if (filter.isOn) Row(Modifier.padding(top = 10.dp).clip(CircleShape).background(c.card).heightIn(min = 36.dp).padding(start = 14.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(filter.summary(book), Modifier.weight(1f, false).clickable(role = Role.Button) { openFilters() }, style = F.subhead, color = c.amber, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        IconButton({ kind = null; categoryId = null; accountId = null }) { Icon(painterResource(R.drawable.ic_cancel_fill), "Clear filters", Modifier.size(18.dp), c.muted) }
                    }
                    AnimatedVisibility(filtering, enter = fadeIn() + expandVertically(), exit = fadeOut() + shrinkVertically()) {
                        Column(Modifier.padding(top = 10.dp).card(22.dp).padding(horizontal = 2.dp, vertical = 8.dp)) {
                            Row(Modifier.fillMaxWidth().padding(start = 16.dp, end = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                                Text("Date Range", Modifier.weight(1f), style = F.headline, color = c.text)
                                TextButton({ filtering = false; from = today.withDayOfMonth(1); to = today }) { Text("Clear", style = F.subhead, color = c.amber) }
                            }
                            DateRow("From", from, to = to) { from = it }
                            HorizontalDivider(Modifier.padding(horizontal = 16.dp), color = c.divider)
                            DateRow("To", to, from = from) { to = it }
                        }
                    }
                }
            }
            item("spending") { SpendingCard(slices, net, if (dates == null) today.show("MMMM yyyy") else "${from.short} – ${to.short}") }
            items(days, { it.first.toEpochDay() }) { (day, rows) -> DayCard(day, rows) }
            if (found.isEmpty()) item("none") {
                Empty("No transactions found", R.drawable.ic_search, if (filter.isOn) "Try adjusting your filters." else if (search.isEmpty() && !filtering) "No confirmed transactions yet." else "Try adjusting your search or date range.")
            }
        }
    }
}

@Composable
private fun DayCard(day: LocalDate, rows: List<Transaction>, hidden: Boolean = false) = Column {
    Text(day.show("EEEE d MMMM"), Modifier.padding(top = 8.dp, bottom = 10.dp).semantics { heading() }, style = F.headline, color = c.text)
    Rows(Modifier.card(24.dp).padding(horizontal = 18.dp, vertical = 6.dp), inset = 50.dp) { for (t in rows) key(t.id) { TransactionRow(t, showDate = false, duplicates = true, hidden = hidden) } }
}

/** Everything that went in or out of one account, transfers included. */
@Composable
fun AccountTransactionsPage(id: String) {
    val book = LocalBook.current
    val days = remember(book, id) { book.of(id).groupBy { Ledger.day(it.occurredAt) }.toList() }
    Page(lastKnown(book.account(id))?.name.orEmpty()) {
        items(days, { it.first.toEpochDay() }) { (day, rows) -> DayCard(day, rows, LocalUi.current.balancesHidden) }
        if (days.isEmpty()) item { Empty("No transactions yet", R.drawable.ic_inbox, "What you pay or receive with this account shows here.") }
    }
}

/** Type, category and account, and the filters saved with a name. [onChange] hears every change. */
@Composable
private fun FilterPage(start: TransactionFilter, onChange: (TransactionFilter) -> Unit) {
    val ui = LocalUi.current
    val book = LocalBook.current
    var filter by remember { mutableStateOf(start) }
    var name by remember { mutableStateOf("") }
    fun use(new: TransactionFilter) { filter = new; onChange(new) }
    val saved = book.items(FilterType).sortedBy { it.name.lowercase() }
    val summary = filter.summary(book)
    FormPage("Filters", save = "Done", onSave = { ui.back() }) {
        Section {
            Picker("Type", listOf(null) + TransactionFilter.types, filter.type, { it?.label ?: "Any" }) { use(filter.copy(type = it)) }
            RecordPicker("Category", book.categories, filter.categoryId, { it.name }, "Any") { use(filter.copy(categoryId = it)) }
            RecordPicker("Account", book.accounts, filter.accountId, { it.name }, "Any") { use(filter.copy(accountId = it)) }
            if (summary.isNotEmpty()) ActionRow("Clear") { use(TransactionFilter()) }
        }
        if (summary.isNotEmpty()) Section("Save for later", "Keeps $summary. Using a name again replaces that filter.") {
            InputRow(name, "Name (optional)") { name = it }
            ActionRow("Save Filter") {
                val title = name.trim().ifEmpty { summary }
                val item = filter.copy(id = saved.firstOrNull { it.name.equals(title, ignoreCase = true) }?.id ?: newId(), name = title)
                ui.write("Couldn't save", { _: Unit -> name = "" }) { saveItem(FilterType, item) }
            }
        }
        if (saved.isNotEmpty()) Section("Saved filters") {
            for (item in saved) key(item.id) {
                val usable = item.known(book)
                SwipeDelete(item.name, { ui.write("Couldn't delete") { deleteItem(item.id) } }) {
                    Column(Modifier.fillMaxWidth().background(c.card).clickable(role = Role.Button) { use(usable); ui.back() }.padding(16.dp, 10.dp), Arrangement.spacedBy(3.dp)) {
                        Text(item.name, style = F.body, color = c.text)
                        Note(usable.summary(book))
                    }
                }
            }
        }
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
        Ledger.filter(book.transactions, filter.query.orEmpty(), month.atDay(1) to month.atEndOfMonth(), book.accounts, book.categories).filter(filter.known(book)::matches)
    }
    val spent = remember(shown) { shown.groupBy { Ledger.day(it.occurredAt) }.mapValues { (_, rows) -> rows.sumOf(Ledger::spendingSen) } }
    val summary = filter.copy(from = null, to = null).summary(book)
    fun step(months: Long) { month = month.plusMonths(months); day = today.takeIf { YearMonth.from(it) == month } }

    Page("Calendar") {
        if (summary.isNotEmpty()) item { Note("Only $summary") }
        item {
            Column(Modifier.card(22.dp).padding(12.dp), Arrangement.spacedBy(6.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    IconButton({ step(-1) }) { Icon(painterResource(R.drawable.ic_chevron_left), "Previous month", tint = c.amber) }
                    Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                        Text(month.atDay(1).show("MMMM yyyy"), style = F.headline, color = c.text)
                        Note("Spent ${Money.format(spent.values.sum())}")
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

@Composable
private fun SpendingCard(slices: List<CategorySpend>, net: Long, period: String) = Column(Modifier.card(22.dp).padding(18.dp), Arrangement.spacedBy(16.dp)) {
    val total = slices.sumOf { it.amountSen }.coerceAtLeast(1)
    val colors = c
    Column { Text("Spending by Category", Modifier.semantics { heading() }, style = F.headline, color = c.text); Note(period) }
    Row(horizontalArrangement = Arrangement.spacedBy(18.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(126.dp), Alignment.Center) {
            Canvas(Modifier.fillMaxSize()) {
                val thick = size.width / 2 * 0.26f
                val box = Size(size.width - thick, size.height - thick)
                fun ring(color: androidx.compose.ui.graphics.Color, from: Float, sweep: Float) = drawArc(color, from, sweep, false, Offset(thick / 2, thick / 2), box, style = Stroke(thick))
                if (slices.isEmpty()) ring(colors.divider, 0f, 360f)
                var at = -90f
                slices.forEachIndexed { i, slice ->
                    val sweep = 360f * slice.amountSen / total
                    val gap = if (slices.size > 1) minOf(2.4f, sweep / 2) else 0f
                    ring(colors.chart[i % colors.chart.size], at + gap / 2, sweep - gap)
                    at += sweep
                }
            }
            Column(Modifier.width(88.dp).semantics(mergeDescendants = true) {}, horizontalAlignment = Alignment.CenterHorizontally) {
                Text("Spent", style = F.caption2, color = c.muted)
                Fit(Money.format(net), F.caption.bold, c.text, least = 0.65f)
            }
        }
        Column(Modifier.weight(1f), Arrangement.spacedBy(11.dp)) {
            if (slices.isEmpty()) Note("No spending to show")
            slices.forEachIndexed { i, slice ->
                Row(Modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                    Box(Modifier.size(10.dp).clip(RoundedCornerShape(3.dp)).background(c.chart[i % c.chart.size]))
                    Text(slice.name, Modifier.weight(1f), style = F.caption, color = c.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text("${(100.0 * slice.amountSen / total).roundToInt()}%", style = F.caption.semi, color = c.muted)
                }
            }
        }
    }
}

/** One line of the Items editor. The amount is for the whole line. */
private data class ItemLine(val name: String = "", val amount: String = "", val quantity: Int = 1)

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
    val now = remember { System.currentTimeMillis() }
    /** What the form starts with: the row being edited, or a copy to save as a new one. */
    val seed = editing ?: copy
    var type by remember { mutableStateOf(seed?.type ?: start?.type ?: TransactionType.EXPENSE) }
    var amount by remember { mutableStateOf((seed?.amountSen ?: scan?.amountSen)?.let(Money::plain).orEmpty()) }
    var at by remember { mutableLongStateOf(seed?.occurredAt ?: scan?.day?.let { kl(now).with(it).toInstant().toEpochMilli() } ?: now) }
    var account by remember { mutableStateOf(if (seed != null) seed.accountId else if (scan != null) null else book.accounts.firstOrNull()?.id) }
    var destination by remember { mutableStateOf(seed?.destinationId) }
    var category by remember { mutableStateOf(seed?.categoryId) }
    var automatic by remember { mutableStateOf(seed?.autoCategory == true) }
    var picked by remember { mutableStateOf(false) }
    var merchant by remember { mutableStateOf((seed?.merchant ?: scan?.merchant).orEmpty()) }
    var note by remember { mutableStateOf(seed?.note.orEmpty()) }
    var method by remember { mutableStateOf(seed?.method) }
    var detail by remember { mutableStateOf(seed?.extra?.detail) }
    var leftOut by remember { mutableStateOf(seed?.extra?.leftOut == true) }
    val lines = remember { mutableStateListOf(*(seed?.extra?.items ?: scan?.items).orEmpty().map { ItemLine(it.name, Money.plain(it.amountSen), it.quantity ?: 1) }.toTypedArray()) }
    var showItems by remember { mutableStateOf(false) }
    var sentence by remember { mutableStateOf("") }
    /** What the sentence said last. */
    var entry by remember { mutableStateOf(QuickDraft()) }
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
            ?: if (merchant.isNotBlank()) AlertPipeline.suggestCategory(merchant, book.transactions, book.categories) else null)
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
        if (seed == null && scan == null) Section {
            Input(sentence, "Type it: lunch 15 at mamak", Modifier.fillMaxWidth().heightIn(min = 52.dp).padding(16.dp, 10.dp), onChange = ::read)
            val templates = remember(book) { book.items(TemplateType).sortedBy { it.name.lowercase() } }
            if (templates.isNotEmpty()) Picker("Use a template", templates, null, { it?.name ?: "Choose…" }) { it?.let(::use) }
        }
        if (scan != null) Section { FormText("Check the scanned amount, merchant and date, then choose the paying account. Nothing is recorded until you tap Save." +
            if (scan.day == null) "\n\nNo receipt date was recognised. The date below defaults to today; change it if needed." else "") }
        Segments(listOf(TransactionType.EXPENSE, TransactionType.INCOME, TransactionType.TRANSFER, TransactionType.REFUND), type, { it.label }) { type = it }
        Section("Amount") {
            MoneyRow(amount, large = true) { amount = it }
            // Quiet while a decimal is still being typed.
            if (amount.isNotEmpty() && !amount.endsWith(".") && Money.parse(amount) == null) FormText(Money.problem(amount), c.error, F.caption)
        }
        Section {
            MomentRow("Date", at) { at = it }
            RecordPicker(when (type) { TransactionType.TRANSFER -> "From account"; TransactionType.EXPENSE -> "Paid from"; else -> "Received in" }, book.accounts, account, { it.name }, null) { account = it }
            if (transfer) RecordPicker("To account", book.accounts, destination, { it.name }, null) { destination = it }
            else RecordPicker("Category", book.categories, category, { it.name }) { choose(it); automatic = false; picked = true }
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
