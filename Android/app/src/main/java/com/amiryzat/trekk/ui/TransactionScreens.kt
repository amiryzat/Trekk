package com.amiryzat.trekk.ui

import androidx.compose.animation.*
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.amiryzat.trekk.R
import com.amiryzat.trekk.*
import com.amiryzat.trekk.domain.*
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
    val dates = if (filtering) from to to else null
    val found = remember(book, search, dates) { Ledger.filter(book.transactions, search, dates, book.accounts, book.categories) }
    val (slices, net) = remember(found, dates, today) { Ledger.categorySpending(found, book.categories, if (dates == null) YearMonth.from(today) else null) }
    val days = remember(found, newest) { found.groupBy { Ledger.day(it.occurredAt) }.toList().sortedBy { it.first }.let { if (newest) it.reversed() else it.map { (d, rows) -> d to rows.reversed() } } }
    val state = rememberLazyListState()
    val focus = LocalFocusManager.current
    LaunchedEffect(state.isScrollInProgress) { if (state.isScrollInProgress) focus.clearFocus() }
    val above = 2 // the search row and the spending card
    val onTop by remember(days) { derivedStateOf { days.getOrNull(state.firstVisibleItemIndex - above)?.first } }

    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        Box(Modifier.padding(start = 20.dp, end = 8.dp, top = 8.dp)) {
            TabTitle("Transactions") {
                Text(onTop?.dayText.orEmpty(), Modifier.semantics { onTop?.let { contentDescription = it.show("EEEE d MMMM yyyy") } }, style = F.caption.semi, color = c.muted)
                MenuButton(R.drawable.ic_swap_vert, "Sort transactions", listOf(MenuItem("Newest first", if (newest) R.drawable.ic_check else R.drawable.ic_arrow_downward) { newest = true },
                    MenuItem("Oldest first", if (newest) R.drawable.ic_arrow_upward else R.drawable.ic_check) { newest = false }))
            }
        }
        androidx.compose.foundation.lazy.LazyColumn(Modifier.weight(1f), state, PaddingValues(20.dp, 4.dp, 20.dp, 28.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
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
            items(days, { it.first.toEpochDay() }) { (day, rows) ->
                Column {
                    Text(day.show("EEEE d MMMM"), Modifier.padding(top = 8.dp, bottom = 10.dp).semantics { heading() }, style = F.headline, color = c.text)
                    Rows(Modifier.card(24.dp).padding(horizontal = 18.dp, vertical = 6.dp), inset = 50.dp) { for (t in rows) key(t.id) { TransactionRow(t, showDate = false) } }
                }
            }
            if (found.isEmpty()) item("none") {
                Empty("No transactions found", R.drawable.ic_search, if (search.isEmpty() && !filtering) "No confirmed transactions yet." else "Try adjusting your search or date range.")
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

/** Adds a transaction, edits one, or turns a review item into one. [scan] is what a receipt photo suggested. */
@Composable
fun TransactionForm(editing: Transaction? = null, scan: Receipt? = null, source: Source = Source.MANUAL) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val now = remember { System.currentTimeMillis() }
    var type by remember { mutableStateOf(editing?.type ?: TransactionType.EXPENSE) }
    var amount by remember { mutableStateOf((editing?.amountSen ?: scan?.amountSen)?.let(Money::plain).orEmpty()) }
    var at by remember { mutableLongStateOf(editing?.occurredAt ?: scan?.day?.let { kl(now).with(it).toInstant().toEpochMilli() } ?: now) }
    var account by remember { mutableStateOf(if (editing != null) editing.accountId else if (scan != null) null else book.accounts.firstOrNull()?.id) }
    var destination by remember { mutableStateOf(editing?.destinationId) }
    var category by remember { mutableStateOf(editing?.categoryId) }
    var automatic by remember { mutableStateOf(editing?.autoCategory == true) }
    var picked by remember { mutableStateOf(false) }
    var merchant by remember { mutableStateOf((editing?.merchant ?: scan?.merchant).orEmpty()) }
    var note by remember { mutableStateOf(editing?.note.orEmpty()) }
    var method by remember { mutableStateOf(editing?.method) }
    var deleting by remember { mutableStateOf(false) }
    val transfer = type == TransactionType.TRANSFER

    // Suggests a category from the shop's name until the user picks one. Saved rows keep theirs.
    LaunchedEffect(merchant, type) {
        if (type == TransactionType.TRANSFER) { category = null; automatic = false; return@LaunchedEffect }
        destination = null
        if (picked || (editing != null && editing.status != Status.NEEDS_REVIEW) || (category != null && !automatic)) return@LaunchedEffect
        category = if (merchant.isNotBlank()) AlertPipeline.suggestCategory(merchant, book.transactions, book.categories) else null
        automatic = category != null
    }

    FormPage(if (editing == null) "New transaction" else "Edit transaction", onSave = {
        val sen = Money.parse(amount)
        if (sen == null) ui.problem = "Couldn't save" to Money.problem(amount)
        else ui.save {
            val base = editing ?: Transaction(newId(), type, sen, at, "", source = source, createdAt = now, updatedAt = now)
            // Read again: another phone may have changed the row while the form was open.
            saveTransaction((book[Kinds.transactions][base.id] ?: base).copy(type = type, amountSen = sen, occurredAt = at, accountId = account.orEmpty(), destinationId = destination, categoryId = category,
                merchant = merchant, note = note, method = method))
        }
    }) {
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
            else RecordPicker("Category", book.categories, category, { it.name }) { category = it; automatic = false; picked = true }
            if (automatic && !transfer) FormText("Auto · Save to confirm", style = F.caption)
        }
        Section("Details") {
            InputRow(merchant, "Merchant (optional)") { merchant = it }
            InputRow(note, "Note (optional)") { note = it }
            Picker("Payment method", listOf(null) + PaymentMethod.entries, method, { it?.label ?: "None" }) { method = it }
            editing?.csvMetadata?.let { csvFields(it)["labels"] }?.takeIf { it.isNotEmpty() }?.let { ValueRow("Imported labels", it) }
        }
        if (editing != null) Section { ActionRow("Delete Transaction", c.error, center = true) { deleting = true } }
    }
    if (deleting && editing != null) Ask("Delete Transaction", "This transaction will be permanently removed.", "Delete", close = { deleting = false }) { ui.save("Couldn't delete") { deleteTransaction(editing.id) } }
}
