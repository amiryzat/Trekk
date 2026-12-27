package com.amiryzat.trekk.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.amiryzat.trekk.*
import com.amiryzat.trekk.R
import com.amiryzat.trekk.domain.*
import kotlin.math.abs

private val Trip.dates get() = if (days == 1) start.short else "${start.dayText} – ${end.short}"

@Composable
fun TripsPage() {
    val ui = LocalUi.current
    val book = LocalBook.current
    val today = Ledger.today()
    val trips = remember(book, today) { Trip.sorted(book.items(TripType), today).map { trip -> trip to book.confirmed.sumOf { if (trip.contains(it)) Ledger.spendingSen(it) else 0 } } }
    Page("Trips", actions = { IconButton({ ui.push(form = true) { TripForm(null) } }) { Icon(painterResource(R.drawable.ic_add), "Add trip", tint = c.amber) } }) {
        if (trips.isEmpty()) emptyPage("No trips yet", R.drawable.ic_flight)
        items(trips, { it.first.id }) { (trip, spent) ->
            val phase = trip.phase(today)
            CardRow(R.drawable.ic_flight, trip.name, trip.dates, highlighted = phase == Trip.Phase.RUNNING, amount = Money.format(spent),
                caption = when (phase) { Trip.Phase.RUNNING -> "now"; Trip.Phase.UPCOMING -> "coming up"; else -> null }) { ui.push { TripPage(trip.id) } }
        }
    }
}

@Composable
private fun TripPage(id: String) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val screen = LocalScreen.current
    val now = book.item(TripType, id)
    LaunchedEffect(now == null) { if (now == null) ui.close(screen) }
    val trip = lastKnown(now) ?: return Page("") {}
    val rows = remember(book, trip) { book.confirmed.filter(trip::contains) }
    val spent = rows.sumOf(Ledger::spendingSen)
    val slices = remember(rows) { Ledger.categorySpending(rows, book.categories).first }
    var deleting by remember { mutableStateOf(false) }
    Page(trip.name, actions = {
        MenuButton(R.drawable.ic_more_vert, "Options", listOf(MenuItem("Edit", R.drawable.ic_edit_square) { ui.push(form = true) { TripForm(trip) } },
            MenuItem("Delete", R.drawable.ic_delete, color = c.error) { deleting = true }))
    }) {
        item {
            Column(Modifier.card(22.dp).padding(18.dp), Arrangement.spacedBy(12.dp)) {
                Note(trip.dates)
                val over = trip.budgetSen != null && spent > trip.budgetSen
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Figure("Spent", spent); Figure("Average a day", spent / trip.countedDays(Ledger.today()))
                    if (trip.budgetSen != null) Figure(if (over) "Over budget" else "Left", abs(trip.budgetSen - spent), if (over) c.warning else c.income)
                }
                if (trip.budgetSen != null) { Track(spent.toFloat() / trip.budgetSen, if (over) c.expenseIcon else c.controlAccent); Note("Budget ${Money.format(trip.budgetSen)}") }
            }
        }
        if (slices.isNotEmpty()) {
            item { Heading("By category") }
            item {
                Column(Modifier.card(22.dp).padding(18.dp), Arrangement.spacedBy(14.dp)) {
                    CategoryRing(slices, "Spent", spent, remember { RingChoice() }, Modifier.align(Alignment.CenterHorizontally).padding(bottom = 4.dp), large = true)
                    for (slice in slices) {
                        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            Row { Text(slice.name, Modifier.weight(1f), style = F.subhead, color = c.text, maxLines = 1, overflow = TextOverflow.Ellipsis); Text(Money.format(slice.amountSen), style = F.subhead.semi, color = c.text) }
                            Track(slice.amountSen.toFloat() / slices.maxOf { it.amountSen }, c.chart(slice, book.categories))
                        }
                    }
                }
            }
        }
        item {
            CardRow(R.drawable.ic_list_alt, "Choose what counts", "Leave a payment out, or add one from before or after") {
                ui.push {
                    val all = LocalBook.current
                    val current = lastKnown(all.item(TripType, id)) ?: trip
                    SpendingPicker("What counts", all.confirmed.filter { Ledger.spendingSen(it) != 0L }, "During the trip", { current.covers(it) || current.contains(it) }, current::contains) {
                        ui.write { setInTrip(id, it, !current.contains(it)) }
                    }
                }
            }
        }
        if (rows.isEmpty()) item { FormText("No spending in these dates yet.") }
        items(rows.groupBy { Ledger.day(it.occurredAt) }.toList(), { it.first.toEpochDay() }) { (day, list) ->
            Column {
                Row(Modifier.padding(top = 8.dp, bottom = 10.dp).semantics(mergeDescendants = true) { heading() }) {
                    Text(day.show("EEEE d MMM"), Modifier.weight(1f), style = F.headline, color = c.text)
                    Text(Money.format(list.sumOf(Ledger::spendingSen)), style = F.headline, color = c.text)
                }
                Rows(Modifier.card(24.dp).padding(horizontal = 18.dp, vertical = 6.dp), inset = 50.dp) { for (t in list) key(t.id) { TransactionRow(t, showDate = false) } }
            }
        }
    }
    if (deleting) Ask("Delete this trip?", "Your transactions stay.", "Delete trip", close = { deleting = false }) { ui.write("Couldn't delete") { deleteItem(id) } }
}

/** Payments to tick, newest first. [first] picks the ones shown on top, under [firstTitle]. */
@Composable
fun SpendingPicker(title: String, rows: List<Transaction>, firstTitle: String? = null, first: (Transaction) -> Boolean = { false }, isOn: (Transaction) -> Boolean, onTap: (Transaction) -> Unit) {
    val book = LocalBook.current
    var search by remember { mutableStateOf("") }
    val found = remember(rows, search) { Ledger.filter(rows, search, null, book.accounts, book.categories) }
    val (top, rest) = found.partition(first)
    val limit = 50
    val line = @Composable { t: Transaction ->
        val on = isOn(t)
        val category = book.category(t.categoryId)
        Row(Modifier.fillMaxWidth().clickable(role = Role.Checkbox) { onTap(t) }.semantics(mergeDescendants = true) { selected = on }, Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
            Icon(painterResource(if (on) R.drawable.ic_check_circle_fill else R.drawable.ic_radio_button_unchecked), null, Modifier.size(22.dp), if (on) c.controlAccent else c.muted)
            CardRow(category?.let { symbolIcon(it.symbol(t.extra)) } ?: R.drawable.ic_sell, t.title(category?.label(t.extra)), "${Ledger.day(t.occurredAt).short} · ${clock(t.occurredAt)}", Modifier.weight(1f),
                iconColor = category?.let { c.category(it.color) } ?: c.accentIcon, amount = Money.format(-Ledger.spendingSen(t)), caption = book.account(t.accountId)?.name, small = true, aligned = true)
        }
    }
    Page(title) {
        item("search") {
            Row(Modifier.fillMaxWidth().height(48.dp).clip(CircleShape).background(c.card).padding(start = 14.dp, end = 8.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                Icon(painterResource(R.drawable.ic_search), null, Modifier.size(22.dp), c.muted)
                Input(search, "Search", Modifier.weight(1f), caps = KeyboardCapitalization.None) { search = it }
            }
        }
        for ((name, list) in listOf(firstTitle to top, (if (firstTitle == null) null else "Other payments") to rest.take(limit))) if (list.isNotEmpty()) {
            if (name != null) item { Heading(name) }
            item { Rows(Modifier.card(24.dp).padding(horizontal = 14.dp, vertical = 6.dp), inset = 36.dp) { for (t in list) key(t.id) { line(t) } } }
        }
        if (found.isEmpty()) item { FormText("No payments found") }
        if (rest.size > limit) item { Note("Search to find older ones.") }
    }
}

@Composable
private fun TripForm(trip: Trip?) {
    val ui = LocalUi.current
    val today = remember { Ledger.today() }
    val draft = rememberDraft("trip", trip?.id, trip)
    var name by draft.keep("name") { trip?.name.orEmpty() }
    var start by draft.keep("start") { trip?.start ?: today }
    var end by draft.keep("end") { trip?.end ?: today }
    var budget by draft.keep("budget") { moneyText(trip?.budgetSen) }
    FormPage(if (trip == null) "New trip" else "Edit trip", onSave = {
        val sen = optionalSen(budget)
        if (sen == null) ui.problem = "Couldn't save" to "Enter a valid budget."
        else ui.save {
            // What was left out or added stays, also when it changed while the form was open.
            saveTrip((book.item(TripType, trip?.id) ?: Trip(trip?.id ?: newId(), name, start, end)).copy(name = name, start = start, end = end, budgetSen = sen.takeIf { it > 0 }))
        }
    }) {
        Section {
            InputRow(name, "Name") { name = it }
            DateRow("First day", start) { start = it; if (end < it) end = it }
            DateRow("Last day", end, from = start) { end = it }
        }
        Section("Budget (optional)") { MoneyRow(budget, "Budget", "Budget") { budget = it } }
    }
}
