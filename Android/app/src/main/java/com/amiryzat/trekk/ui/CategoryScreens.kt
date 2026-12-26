package com.amiryzat.trekk.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.amiryzat.trekk.R
import com.amiryzat.trekk.domain.Category
import com.amiryzat.trekk.domain.CategoryRules

/** The form row that chooses a category. Tapping opens all of them as icons. [none] is what no category is called. With [income], the ones for money in come first.
 *  The second value of [onSelect] is a subcategory found by the search. */
@Composable
fun CategoryPicker(selected: String?, label: String = "Category", none: String = "None", income: Boolean = false, onSelect: (String?, String?) -> Unit) {
    val ui = LocalUi.current
    val focus = LocalFocusManager.current
    val category = LocalBook.current.category(selected)
    val choose by rememberUpdatedState(onSelect)
    FormRow(Modifier.clickable(onClickLabel = "Change", role = Role.Button) {
        focus.clearFocus()
        ui.push(form = true) { CategoryChoice(label, selected, none, income) { id, detail -> choose(id, detail); ui.back() } }
    }.semantics(mergeDescendants = true) {}) {
        Text(label, Modifier.weight(1f), style = F.body, color = c.text)
        Row(Modifier.widthIn(max = 230.dp), Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
            if (category != null) Icon(painterResource(symbolIcon(category.symbol)), null, Modifier.size(20.dp), c.category(category.color))
            Text(category?.name ?: none, Modifier.weight(1f, false), style = F.body, color = c.apricot, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Icon(painterResource(R.drawable.ic_chevron_right), null, Modifier.size(20.dp), c.muted)
        }
    }
}

@Composable
private fun CategoryChoice(title: String, selected: String?, none: String, income: Boolean, choose: (String?, String?) -> Unit) {
    val book = LocalBook.current
    val categories = remember(book.categories, income) { CategoryRules.ordered(book.categories, income) }
    var search by remember { mutableStateOf("") }
    FormPage(title, save = null) {
        Row(Modifier.fillMaxWidth().height(48.dp).clip(CircleShape).background(c.card).border(0.5.dp, c.hairline, CircleShape).padding(start = 14.dp, end = 8.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
            Icon(painterResource(R.drawable.ic_search), null, Modifier.size(20.dp), c.muted)
            Input(search, "Search", Modifier.weight(1f), caps = KeyboardCapitalization.None) { search = it }
        }
        val text = search.trim()
        if (text.isEmpty()) {
            val columns = if (LocalDensity.current.fontScale >= 1.3f) 3 else 4
            Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
                for (row in (categories + null).chunked(columns)) Row {
                    for (item in row) Cell(item, item?.name ?: none, item?.id == selected, Modifier.weight(1f)) { choose(item?.id, null) }
                    repeat(columns - row.size) { Spacer(Modifier.weight(1f)) }
                }
            }
        } else {
            val found = categories.flatMap { item ->
                (if (item.name.contains(text, true)) listOf(item to null) else emptyList()) + item.extra.details.orEmpty().filter { it.contains(text, true) }.map { item to it }
            }
            if (found.isEmpty()) Text("No categories found", Modifier.fillMaxWidth().padding(top = 40.dp), style = F.subhead, color = c.muted, textAlign = TextAlign.Center)
            else Rows(Modifier.fillMaxWidth().card(18.dp), inset = 66.dp) {
                for ((item, detail) in found) CardRow(symbolIcon(item.symbol), detail ?: item.name, if (detail == null) null else item.name, iconColor = c.category(item.color), grouped = true) { choose(item.id, detail) }
            }
        }
    }
}

@Composable
private fun Cell(item: Category?, name: String, on: Boolean, modifier: Modifier, onClick: () -> Unit) =
    Column(modifier.clip(RoundedCornerShape(16.dp)).clickable(role = Role.RadioButton, onClick = onClick).semantics(mergeDescendants = true) { selected = on }.padding(2.dp, 4.dp),
        Arrangement.spacedBy(6.dp), Alignment.CenterHorizontally) {
        Box(Modifier.size(62.dp).border(2.5.dp, if (on) c.controlAccent else Color.Transparent, CircleShape).padding(5.dp).clip(CircleShape)
            .background(if (item == null) c.raised else Color(0xFF000000 or item.color.toLong())), Alignment.Center) {
            Icon(painterResource(item?.let { symbolIcon(it.symbol) } ?: R.drawable.ic_close), null, Modifier.size(26.dp), if (item == null) c.muted else c.onSwatch)
        }
        Text(name, style = if (on) F.caption.semi else F.caption, color = if (on) c.apricot else c.text, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis)
    }

/** The subcategories of the chosen category as chips; tapping the chosen one again takes it off. Shows nothing when it has none. One removed from the category stays on the entries that have it. */
@Composable
fun SubcategoryPicker(category: Category?, detail: String?, onSelect: (String?) -> Unit) {
    val options = (category ?: return).extra.details.orEmpty().let { if (detail == null || detail in it) it else it + detail }
    if (options.isNotEmpty()) Chips(options, detail, { it.orEmpty() }) { onSelect(if (it == detail) null else it) }
}
