package com.amiryzat.trekk.ui

import androidx.compose.animation.*
import androidx.compose.animation.core.VisibilityThreshold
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
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import com.amiryzat.trekk.R
import com.amiryzat.trekk.domain.*

/** The form row that chooses a category or one of its subcategories. Tapping opens the main ones as icons. [none] is what no category is called. With [income], the ones for money in come first. */
@Composable
fun CategoryPicker(selected: CategoryPick, label: String = "Category", none: String = "None", income: Boolean = false, note: String? = null, onSelect: (CategoryPick) -> Unit) =
    PickerRow(selected, label, none, income, false, note, onSelect)

/** For what counts per main category, such as a budget. */
@Composable
fun MainCategoryPicker(selected: String?, label: String = "Category", none: String = "None", onSelect: (String?) -> Unit) = PickerRow(CategoryPick(selected), label, none, false, true, null) { onSelect(it.categoryId) }

@Composable
private fun PickerRow(selected: CategoryPick, label: String, none: String, income: Boolean, onlyMain: Boolean, note: String?, onSelect: (CategoryPick) -> Unit) {
    val ui = LocalUi.current
    val focus = LocalFocusManager.current
    val choose by rememberUpdatedState(onSelect)
    FormRow(Modifier.clickable(onClickLabel = "Change", role = Role.Button) {
        focus.clearFocus()
        ui.push(form = true) { CategoryChoice(label, selected, none, income, onlyMain) { choose(it); ui.back() } }
    }.semantics(mergeDescendants = true) {}) {
        // Room for two lines whatever is shown, so a suggestion that arrives while the user types moves nothing.
        Box(Modifier.weight(1f), Alignment.CenterStart) {
            Column(Modifier.alpha(0f).clearAndSetSemantics {}) { Text(" ", style = F.body); Text(" ", style = F.caption) }
            Column {
                Text(label, style = F.body, color = c.text)
                AnimatedVisibility(note != null, enter = fadeIn(snappy()) + expandVertically(snappy(IntSize.VisibilityThreshold)),
                    exit = fadeOut(snappy()) + shrinkVertically(snappy(IntSize.VisibilityThreshold))) { Text(note.orEmpty(), style = F.caption, color = c.muted) }
            }
        }
        Row(Modifier.widthIn(max = 230.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
            // The new category drops into the old one's place.
            AnimatedContent(selected, Modifier.weight(1f, false), transitionSpec = {
                (fadeIn(snappy()) + slideInVertically(snappy(IntOffset.VisibilityThreshold)) { -it / 3 } + scaleIn(snappy(), 0.85f, TransformOrigin(1f, 0.5f)))
                    .togetherWith(fadeOut(snappy())).using(SizeTransform(clip = false))
            }, contentAlignment = Alignment.CenterEnd, label = "category") { pick ->
                val category = LocalBook.current.category(pick.categoryId)
                val detail = category?.subcategory(pick)
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f, false), horizontalAlignment = Alignment.End) {
                        Text(detail?.name ?: category?.name ?: none, style = F.body, color = c.muted, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        if (detail != null) Text(category.name, style = F.caption, color = c.muted, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                    // As it looks on the page that chooses it. One size, so the words always end at the same place.
                    if (category != null) Box(Modifier.size(32.dp).background(Color(0xFF000000 or category.color.toLong()), CircleShape), Alignment.Center) {
                        Icon(painterResource(symbolIcon(category.symbol(pick))), null, Modifier.size(18.dp), c.onSwatch)
                    }
                }
            }
            Icon(painterResource(R.drawable.ic_chevron_right), null, Modifier.size(20.dp), c.muted)
        }
    }
}

@Composable
private fun CategoryChoice(title: String, selected: CategoryPick, none: String, income: Boolean, onlyMain: Boolean, choose: (CategoryPick) -> Unit) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val categories = remember(book.categories, income) { CategoryRules.ordered(book.categories, income) }
    var search by remember { mutableStateOf("") }
    FormPage(title, save = null) {
        Row(Modifier.fillMaxWidth().height(48.dp).clip(CircleShape).background(c.card).border(0.5.dp, c.hairline, CircleShape).padding(start = 14.dp, end = 8.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
            Icon(painterResource(R.drawable.ic_search), null, Modifier.size(20.dp), c.muted)
            Input(search, "Search", Modifier.weight(1f), caps = KeyboardCapitalization.None) { search = it }
        }
        val text = search.trim()
        if (text.isEmpty()) Grid(categories + null) { item, place ->
            Cell(item?.name ?: none, item?.let { symbolIcon(it.symbol) }, item?.color, item?.id == selected.categoryId, place) {
                if (item == null || onlyMain || item.choices.isEmpty()) choose(item?.let { CategoryPick(it) } ?: CategoryPick())
                else ui.push { SubcategoryChoice(item, selected) { ui.back(); choose(it) } }
            }
        } else {
            val typed = SearchText(text)
            val found = categories.flatMap { item ->
                (if (typed.finds(item.name)) listOf(item to null) else emptyList()) + (if (onlyMain) emptyList() else item.choices).filter { typed.finds(it.name) }.map { item to it }
            }
            if (found.isEmpty()) Text("No categories found", Modifier.fillMaxWidth().padding(top = 40.dp), style = F.subhead, color = c.muted, textAlign = TextAlign.Center)
            else Rows(Modifier.fillMaxWidth().card(18.dp), inset = 66.dp, endInset = 14.dp) {
                for ((item, detail) in found) CardRow(symbolIcon(detail?.symbol(item) ?: item.symbol), detail?.name ?: item.name, if (detail == null) null else item.name, iconColor = c.category(item.color), grouped = true) { choose(CategoryPick(item, detail)) }
            }
        }
    }
}

/** The category itself first, then its subcategories. */
@Composable
private fun SubcategoryChoice(item: Category, selected: CategoryPick, choose: (CategoryPick) -> Unit) {
    val isHere = selected.categoryId == item.id
    val chosen = if (isHere) item.subcategory(selected)?.id else null
    Page(item.name) {
        item {
            Column(verticalArrangement = Arrangement.spacedBy(20.dp)) {
                Row(Modifier.fillMaxWidth().card(18.dp).clickable(role = Role.RadioButton) { choose(CategoryPick(item)) }.semantics(mergeDescendants = true) { this.selected = isHere && chosen == null }.padding(14.dp),
                    Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                    IconBadge(symbolIcon(item.symbol), color = c.category(item.color))
                    Text("Use ${item.name}", Modifier.weight(1f), style = F.headline, color = c.text)
                    if (isHere && chosen == null) Icon(painterResource(R.drawable.ic_check), null, Modifier.size(20.dp), c.amber)
                }
                Grid(item.choices) { one, place -> Cell(one.name, symbolIcon(one.symbol(item)), item.color, one.id == chosen, place) { choose(CategoryPick(item, one)) } }
            }
        }
    }
}

@Composable
private fun <T> Grid(items: List<T>, cell: @Composable (T, Modifier) -> Unit) {
    val columns = if (LocalDensity.current.fontScale >= 1.3f) 3 else 4
    Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
        for (row in items.chunked(columns)) Row {
            for (item in row) cell(item, Modifier.weight(1f))
            repeat(columns - row.size) { Spacer(Modifier.weight(1f)) }
        }
    }
}

/** An icon in a circle with its name below. */
@Composable
private fun Cell(name: String, icon: Int?, color: Int?, on: Boolean, modifier: Modifier, onClick: () -> Unit) =
    Column(modifier.clip(RoundedCornerShape(16.dp)).clickable(role = Role.RadioButton, onClick = onClick).semantics(mergeDescendants = true) { selected = on }.padding(2.dp, 4.dp),
        Arrangement.spacedBy(6.dp), Alignment.CenterHorizontally) {
        Box(Modifier.size(62.dp).border(2.5.dp, if (on) c.controlAccent else Color.Transparent, CircleShape).padding(5.dp).clip(CircleShape)
            .background(if (color == null) c.raised else Color(0xFF000000 or color.toLong())), Alignment.Center) {
            Icon(painterResource(icon ?: symbolIcon("nosign")), null, Modifier.size(24.dp), if (color == null) c.muted else c.onSwatch)
        }
        Text(name, style = if (on) F.caption.semi else F.caption, color = if (on) c.apricot else c.text, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis)
    }

/** The icon of one subcategory: by itself, or one of all there are. */
@Composable
fun SubcategoryIcons(name: String, symbol: String?, automatic: String, color: Int, choose: (String?) -> Unit) =
    FormPage(name.ifBlank { "Icon" }, save = if (symbol == null) null else "Automatic", onSave = { choose(null) }) {
        SymbolGrid(CategoryRules.detailSymbols, symbol ?: automatic, color, choose)
    }

@Composable
fun SymbolGrid(symbols: List<String>, chosen: String, color: Int, choose: (String) -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
    for (row in symbols.chunked(6)) Row {
        for (choice in row) Box(Modifier.weight(1f), Alignment.Center) {
            Box(Modifier.size(44.dp).clip(CircleShape).background(if (chosen == choice) Color(0xFF000000 or color.toLong()) else c.raised).clickable(role = Role.RadioButton) { choose(choice) }
                .semantics { selected = chosen == choice; contentDescription = symbolLabel(choice) }, Alignment.Center) { Icon(painterResource(symbolIcon(choice)), null, Modifier.size(22.dp), if (chosen == choice) c.onSwatch else c.muted) }
        }
        repeat(6 - row.size) { Spacer(Modifier.weight(1f)) }
    }
}
