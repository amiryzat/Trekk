package com.amiryzat.trekk.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import com.amiryzat.trekk.*
import com.amiryzat.trekk.R
import com.amiryzat.trekk.domain.*

/** Payments to tick, newest first. */
@Composable
fun SpendingPicker(title: String, rows: List<Transaction>, isOn: (Transaction) -> Boolean, onTap: (Transaction) -> Unit) {
    val book = LocalBook.current
    var search by remember { mutableStateOf("") }
    val found = remember(rows, search) { Ledger.filter(rows, search, null, book.accounts, book.categories) }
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
        if (found.isNotEmpty()) item { Rows(Modifier.card(24.dp).padding(horizontal = 14.dp, vertical = 6.dp), inset = 36.dp) { for (t in found.take(limit)) key(t.id) { line(t) } } }
        if (found.isEmpty()) item { FormText("No payments found") }
        if (found.size > limit) item { Note("Search to find older ones.") }
    }
}
