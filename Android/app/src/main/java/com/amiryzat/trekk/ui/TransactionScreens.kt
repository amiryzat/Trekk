package com.amiryzat.trekk.ui

import androidx.compose.animation.*
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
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
fun TransactionsPage(initial: TransactionFilter = TransactionFilter(period = DatePeriod.THIS_MONTH)) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val today = Ledger.today()
    /** Everything the list is narrowed by, with the search, the dates and the order. */
    var all by rememberSaveable(stateSaver = filterSaver) { mutableStateOf(initial) }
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
        Page("Transactions", subtitle = { TopDay(onTop) }, actions = {
            MenuButton(R.drawable.ic_swap_vert, "Sort and calendar", listOf(MenuItem("Calendar", R.drawable.ic_calendar_today) { val start = all; ui.push { TransactionCalendarPage(start) } }) +
                TransactionSort.entries.map { MenuItem(it.title, if (it == filter.sort) R.drawable.ic_check else R.drawable.ic_swap_vert) { all = all.copy(sort = it) } })
            if (book.accounts.isNotEmpty()) IconButton({ ui.push(form = true) { TransactionForm() } }) { Icon(painterResource(R.drawable.ic_add), "Add transaction", tint = c.amber) }
        }, state = state, room = panelHeight) {
            item("search") {
                SearchField(all.query.orEmpty()) { all = all.copy(query = it.ifEmpty { null }) }
            }
            if (parts.isNotEmpty()) item("chips") { FilterChips(filter, parts) { all = it } }
            val result = if (narrowed && found.isNotEmpty()) filter.result(found) else null
            if (breakdown != null) item("spending") {
                CategoryRingCard(if (breakdown == Breakdown.INCOME) "Income by Category" else "Spending by Category", listOfNotNull(filter.span(today)?.title ?: "All time", result), slices, net, breakdown == Breakdown.INCOME) { slice ->
                    all = filter.copy(categoryIds = slice.categoryIds.filterNotNull().toSet(), noCategory = null in slice.categoryIds, subcategoryIds = emptySet())
                }
            } else if (result != null) item("result") { Box(Modifier.fillMaxWidth().movingCard(22.dp).padding(18.dp)) { RollingText(result, F.caption, c.muted) } }
            items(days, { it.first.toEpochDay() }) { (day, rows) -> DayCard(day.show("EEEE d MMMM"), rows) }
            itemsIndexed(ranked, { i, _ -> "ranked $i" }) { i, rows -> DayCard(if (rows.size == 1) "${i * 20 + 1}" else "${i * 20 + 1} – ${i * 20 + rows.size}", rows, showDate = true) }
            if (found.isEmpty()) emptyBelow("No transactions found", R.drawable.ic_search)
        }
    }
}

/** The day at the top of the list. The title makes room for it once there is one. */
@Composable
private fun TopDay(day: LocalDate?) {
    val shown = remember { mutableStateOf(day) }
    if (day != null) shown.value = day // still there while it fades out
    Unfold(day != null) { shown.value?.let { d -> RollingText(d.dayText, F.caption, c.muted, Modifier.semantics { contentDescription = d.show("EEEE d MMMM yyyy") }, maxLines = 1) } }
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
                            Column(Modifier.weight(1f).heightIn(min = 48.dp).choiceBackground(on, RoundedCornerShape(10.dp), c.card)
                                .clickable(role = Role.Button) { day = date }
                                .clearAndSetSemantics { contentDescription = "${date.show("d MMMM")}, ${if (sen == 0L) "nothing spent" else "spent ${Money.format(sen)}"}"; selected = on; role = Role.Button; onClick { day = date; true } },
                                Arrangement.Center, Alignment.CenterHorizontally) {
                                Text("${date.dayOfMonth}", style = if (date == today) F.subhead.bold else F.subhead, color = if (on) c.onSelected else if (date == today) c.amber else c.text)
                                Fit(if (sen == 0L) " " else Money.plain(sen), F.caption2, if (on) c.onSelected else if (sen < 0) c.income else c.muted, least = 0.6f)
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
                else MovingRows(rows, { it.id }, Modifier.movingCard(24.dp).padding(horizontal = 18.dp, vertical = 6.dp)) { TransactionRow(it, showDate = false, duplicates = true) }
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

@Composable
private fun PastSuggestions(matches: List<String>, onPick: (String) -> Unit) {
    if (matches.isEmpty()) return
    Row(Modifier.fillMaxWidth().background(c.background).horizontalScroll(rememberScrollState()).padding(16.dp, 8.dp), Arrangement.spacedBy(8.dp)) {
        for (text in matches) Box(Modifier.clip(CircleShape).background(c.raised).clickable(role = Role.Button) { onPick(text) }
            .heightIn(min = 42.dp).widthIn(max = 240.dp).padding(horizontal = 14.dp, vertical = 6.dp), Alignment.Center) {
            Text(text, style = F.subhead.semi, color = c.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
    }
}

private enum class PastField { MERCHANT, NOTE }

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
    var pick by draft.keep("pick") { seed?.pick ?: CategoryPick() }
    val category = pick.categoryId
    var automatic by draft.keep("automatic") { seed?.autoCategory == true }
    var picked by draft.keep("picked") { false }
    var merchant by draft.keep("merchant") { (seed?.merchant ?: scan?.merchant).orEmpty() }
    var note by draft.keep("note") { seed?.note.orEmpty() }
    var method by draft.keep("method") { seed?.method }
    var leftOut by draft.keep("leftOut") { seed?.extra?.leftOut == true }
    val lines = draft.keepList("lines") { (seed?.extra?.items ?: scan?.items).orEmpty().map { ItemLine(it.name, Money.plain(it.amountSen), it.quantity ?: 1) } }
    var showItems by remember { mutableStateOf(false) }
    var deleting by remember { mutableStateOf(false) }
    val asking = rememberAsking()
    val transfer = type == TransactionType.TRANSFER

    /** The account filled in by default can't also be where the money goes. */
    fun askForSource() { if (type == TransactionType.TRANSFER && destination == account) account = null }
    fun use(t: Template) {
        type = t.type
        if (t.amountSen != null) amount = Money.plain(t.amountSen)
        // An account or category that is gone counts as none.
        book.account(t.accountId)?.let { account = it.id }
        destination = book.account(t.destinationId)?.id.takeIf { t.type == TransactionType.TRANSFER }
        askForSource()
        pick = CategoryPick.of(book.category(t.categoryId)?.id.takeIf { t.type != TransactionType.TRANSFER }, t)
        automatic = false; picked = pick.categoryId != null
        merchant = t.merchant.orEmpty(); note = t.note.orEmpty(); method = t.method
    }
    LaunchedEffect(Unit) { start?.let(::use) }

    /** The saved row, when it is one. */
    val saved = editing?.takeIf { it.status == Status.CONFIRMED }
    /** What the on-device model last made of the words. It stays while the user types on, until the model has read the new ones. */
    var read by remember { mutableStateOf<CategoryPick?>(null) }
    val asRecorded = merchant == saved?.merchant.orEmpty() && note == saved?.note.orEmpty()
    // Follows what is typed until the user picks a category, never in place of one that was picked before. A saved row follows
    // too while it has none, Other, or one that Trekk chose, and words that say nothing leave it as it was.
    LaunchedEffect(merchant, note, type) {
        if (type == TransactionType.TRANSFER) { pick = CategoryPick(); automatic = false; return@LaunchedEffect }
        destination = null
        if (picked || type.isAdjustment) return@LaunchedEffect
        if (saved == null) { if (category != null && !automatic) return@LaunchedEffect }
        else if (saved.paysPlan || !book.isOther(saved.categoryId) && (saved.autoCategory != true || asRecorded && pick == saved.pick)) return@LaunchedEffect
        val found = book.suggestCategory(merchant, type, note)
        fun show(new: CategoryPick?) {
            if (saved?.categoryId != null && book.isOther(new?.categoryId)) { pick = saved.pick; automatic = saved.autoCategory == true }
            else { pick = new ?: CategoryPick(); automatic = pick.categoryId != null }
        }
        if (merchant.isBlank() && note.isBlank()) read = null
        if (!book.isOther(found?.categoryId)) return@LaunchedEffect show(found)
        show(read ?: found)
        // Words that Trekk doesn't know: the model on the phone reads them, once the user stops typing.
        if (type == TransactionType.INCOME || merchant.isBlank() && note.isBlank() || saved != null && asRecorded) return@LaunchedEffect
        if (note.isBlank() && CategoryRules.looksLikePersonName(merchant)) { read = null; return@LaunchedEffect show(found) }
        delay(800)
        read = LocalAi.category(note, null, book.categories, merchant)
        show(read ?: found)
    }

    var typing by remember { mutableStateOf<PastField?>(null) }
    val focus = LocalFocusManager.current
    val pastMerchants = remember(book, type) { PastDetails.list(book.transactions, type) { it.merchant } }
    val pastNotes = remember(book, type) { PastDetails.list(book.transactions, type) { it.note } }
    val keyboardVisible = WindowInsets.ime.getBottom(LocalDensity.current) > 0
    val matches = if (!keyboardVisible) emptyList() else when (typing) {
        PastField.MERCHANT -> PastDetails.matches(merchant, pastMerchants)
        PastField.NOTE -> PastDetails.matches(note, pastNotes)
        null -> emptyList()
    }
    val fieldView = remember(typing) { BringIntoViewRequester() }
    LaunchedEffect(typing, keyboardVisible, matches.isNotEmpty()) {
        if (keyboardVisible && typing != null) {
            withFrameNanos { }
            fieldView.bringIntoView()
        }
    }
    fun fieldModifier(field: PastField): Modifier =
        Modifier.then(if (typing == field) Modifier.bringIntoViewRequester(fieldView) else Modifier)
            .onFocusChanged { if (it.hasFocus) typing = field else if (typing == field) typing = null }

    FormPage(if (editing == null) "New transaction" else "Edit transaction", onSave = {
        val sen = Money.parse(amount)
        val items = lines.receipt()
        if (sen == null) asking.ask(Spot.AMOUNT, Money.problem(amount))
        else if (account == null) asking.ask(Spot.ACCOUNT, "Choose an account.")
        else if (transfer && destination == null) asking.ask(Spot.DESTINATION, "Choose the account the money goes to.")
        else if (items == null) { showItems = true; asking.ask(Spot.ITEMS, "Check the amounts of the items.") }
        else ui.save {
            val base = seed ?: Transaction(newId(), type, sen, at, "", source = source, createdAt = now, updatedAt = now)
            // Read again: another phone may have changed the row while the form was open.
            val row = book[Kinds.transactions][base.id] ?: base
            // Only what this form shows: a debt or bill split may be linked to it.
            val extra = (if (transfer) row.extra else row.extra.copy(leftOut = true.takeIf { leftOut }, items = items.ifEmpty { null })).with(pick.takeIf { !transfer })
            saveTransaction(row.copy(type = type, amountSen = sen, occurredAt = at, accountId = account.orEmpty(), destinationId = destination, categoryId = category,
                merchant = merchant, note = note, method = method, extra = extra))
        }
    }, keyboardAccessory = {
        PastSuggestions(matches) { text ->
            when (typing) {
                PastField.MERCHANT -> merchant = text
                PastField.NOTE -> note = text
                null -> return@PastSuggestions
            }
            focus.clearFocus()
        }
    }) {
        val templates = remember(book) { book.items(TemplateType).sortedBy { it.name.lowercase() } }
        if (seed == null && scan == null && templates.isNotEmpty()) Section {
            FormRow(Modifier.clickable(role = Role.Button) { focus.clearFocus(); ui.push { TemplatePicker { use(it); ui.back() } } }.semantics(mergeDescendants = true) {}) {
                Icon(painterResource(R.drawable.ic_list_alt), null, Modifier.size(22.dp), c.amber)
                Text("Use a template", Modifier.weight(1f), style = F.body, color = c.text)
                Icon(painterResource(R.drawable.ic_chevron_right), null, Modifier.size(20.dp), c.muted)
            }
        }
        if (scan != null) Section { FormText("Check the scanned amount, merchant and date, then choose the paying account. Nothing is recorded until you tap Save." +
            if (scan.day == null) "\n\nNo receipt date was recognised. The date below defaults to today; change it if needed." else "") }
        Segments(listOf(TransactionType.EXPENSE, TransactionType.INCOME, TransactionType.TRANSFER, TransactionType.REFUND), type, { it.label }) { type = it }
        Asked(asking, Spot.AMOUNT, amount, centered = true) { HeroAmount("Amount", amount, { amount = it }) {
            // Quiet while a decimal is still being typed.
            if (asking.at != Spot.AMOUNT && amount.isNotEmpty() && !amount.endsWith(".") && Money.parse(amount) == null) Text(Money.problem(amount), style = F.caption, color = c.error)
        } }
        Section {
            MomentRow("Date", at) { at = it }
            if (transfer) TransferAccounts(book.accounts, account, destination, asking = asking) { from, to -> account = from; destination = to }
            else Asked(asking, Spot.ACCOUNT, account) { AccountPicker(if (type == TransactionType.EXPENSE) "Paid from" else "Received in", book.accounts, account) { account = it } }
            if (!transfer) CategoryPicker(pick, income = type == TransactionType.INCOME, note = "Auto".takeIf { automatic }) { pick = it; automatic = false; picked = true }
        }
        Section("Details") {
            // Between the user's own accounts there is no shop, and nothing is paid. What was recorded is kept.
            if (!transfer) Input(merchant, type.merchantTitle, fieldModifier(PastField.MERCHANT).fillMaxWidth().heightIn(min = 52.dp).padding(16.dp, 10.dp)) { merchant = it }
            Input(note, "Note (optional)", fieldModifier(PastField.NOTE).fillMaxWidth().heightIn(min = 52.dp).padding(16.dp, 10.dp)) { note = it }
            if (!transfer) PaymentMethodPicker(method) { method = it }
            editing?.csvMetadata?.let { csvFields(it)["labels"] }?.takeIf { it.isNotEmpty() }?.let { ValueRow("Imported labels", it) }
        }
        if (!transfer) {
            val sum = lines.receipt()?.takeIf { it.isNotEmpty() }?.sumOf { it.amountSen }
            val total = Money.parse(amount)
            // What else can be said about a payment, in one card.
            Section(footer = if (sum != null && total != null && sum != total) "The items add up to ${Money.format(sum)}, not ${Money.format(total)}. You can still save." else null) {
                if (current != null && type == current.type && book.canShare(current)) PaybackActions(current)
                current?.extra?.person?.let { ValueRow("Paybacks", it) }
                // Things are bought or brought back; money that comes in has none.
                val hasItems = type != TransactionType.INCOME || lines.isNotEmpty()
                if (hasItems) Asked(asking, Spot.ITEMS, lines.toList()) {
                    FormRow(Modifier.clickable(onClickLabel = if (showItems) "Hide items" else "Show items", role = Role.Button) { showItems = !showItems }) {
                        Text("Items", Modifier.weight(1f), style = F.body, color = c.text)
                        Text(if (lines.isEmpty()) "Optional" else "${lines.size}", style = F.body, color = c.muted)
                        Icon(painterResource(if (showItems) R.drawable.ic_keyboard_arrow_down else R.drawable.ic_chevron_right), null, Modifier.size(20.dp), c.muted)
                    }
                }
                if (hasItems && showItems) {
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
                // Money between people never counts, or a friend's lunch would be income.
                if (current?.extra?.isRepayment != true) SwitchRow(if (type == TransactionType.INCOME) "Leave out of income" else "Leave out of spending", leftOut) { leftOut = it }
            }
        }
        // Side by side like Delete Account and Sign Out, as the user asked.
        Row(Modifier.height(IntrinsicSize.Min), Arrangement.spacedBy(16.dp)) {
            if (editing != null) BigButton("Delete", Modifier.weight(1f).fillMaxHeight().semantics { contentDescription = "Delete Transaction" }, fill = c.card, color = c.error) { deleting = true }
            BigButton("Save as Template", Modifier.weight(1f).fillMaxHeight(), fill = c.amberWash, color = c.apricot) {
                val name = listOf(merchant, note, book.category(category)?.label(pick).orEmpty()).firstOrNull { it.isNotBlank() }?.trim().orEmpty()
                val template = Template(newId(), name, type, Money.parse(amount), account, destination.takeIf { transfer }, category, pick.detail, merchant, note, method, pick.subcategoryId)
                ui.push(form = true) { TemplateForm(template, isNew = true) }
            }
        }
    }
    if (deleting && editing != null) Ask("Delete Transaction", "This transaction will be permanently removed.", "Delete", close = { deleting = false }) { ui.save("Couldn't delete") { deleteTransaction(editing.id) } }
}
