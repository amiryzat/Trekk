package com.amiryzat.trekk.ui

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.amiryzat.trekk.*
import com.amiryzat.trekk.R
import com.amiryzat.trekk.domain.*

/** Entries kept for reuse. Tapping one opens the transaction form filled in; nothing is recorded until it is saved. */
@Composable
fun TemplatesPage() {
    val ui = LocalUi.current
    val book = LocalBook.current
    val templates = remember(book) { book.items(TemplateType).sortedBy { it.name.lowercase() } }
    Page("Templates", actions = { IconButton({ ui.push(form = true) { TemplateForm(remember { Template(newId(), "", TransactionType.EXPENSE) }, isNew = true) } }) { Icon(painterResource(R.drawable.ic_add), "Add template", tint = c.amber) } }) {
        if (templates.isEmpty()) emptyPage("No templates", R.drawable.ic_list_alt)
        items(templates, { it.id }) { t ->
            SwipeDelete(t.name, { ui.write("Couldn't delete") { deleteItem(t.id) } }) {
                HoldRow(MenuItem("Edit", R.drawable.ic_edit_square) { ui.push(form = true) { TemplateForm(t, isNew = false) } }, { ui.push(form = true) { TransactionForm(start = t) } }) { TemplateRow(t) }
            }
        }
        if (templates.isNotEmpty()) item { Note("Hold to edit. Swipe left to delete.", Modifier.padding(start = 4.dp)) }
    }
}

/** The page a new transaction is filled in from: it slides in, and back once one is chosen. */
@Composable
fun TemplatePicker(choose: (Template) -> Unit) {
    val book = LocalBook.current
    val templates = remember(book) { book.items(TemplateType).sortedBy { it.name.lowercase() } }
    var search by remember { mutableStateOf("") }
    val typed = SearchText(search)
    val found = templates.filter { t -> typed.finds(listOfNotNull(t.name, templateSubtitle(book, t), t.merchant, t.note, t.amountSen?.let(Money::format)).joinToString(" ")) }
    Page("Templates", dragClosesKeyboard = true) {
        item("search") { SearchField(search) { search = it } }
        items(found, { it.id }) { t -> TemplateRow(t) { choose(t) } }
        if (found.isEmpty()) item { Text("No templates found", Modifier.fillMaxWidth().padding(top = 40.dp), style = F.subhead, color = c.muted, textAlign = TextAlign.Center) }
    }
}

private fun templateSubtitle(book: Book, t: Template): String {
    val from = book.account(t.accountId)?.name
    val parts = if (t.type == TransactionType.TRANSFER) listOf("Transfer", listOfNotNull(from, book.account(t.destinationId)?.name).joinToString(" → "))
        else book.category(t.categoryId).let { listOf(it?.name ?: t.type.label, it?.subcategory(t)?.name, from) }
    return parts.filter { !it.isNullOrEmpty() }.joinToString(" · ")
}

/** A template as it is listed: its category's icon, what it is for and its amount. */
@Composable
private fun TemplateRow(t: Template, onClick: (() -> Unit)? = null) {
    val book = LocalBook.current
    val category = book.category(t.categoryId)
    val icon = if (t.type == TransactionType.TRANSFER) R.drawable.ic_swap_horiz else category?.let { symbolIcon(it.symbol(t)) } ?: R.drawable.ic_list_alt
    val tint = category?.let { c.category(it.color) } ?: c.financialHighlight
    CardRow(icon, t.name, templateSubtitle(book, t), iconColor = tint, amount = t.amountSen?.let(Money::format), onClick = onClick)
}

/** Adds or edits a template. Only the name is needed. */
@Composable
fun TemplateForm(template: Template, isNew: Boolean) {
    val ui = LocalUi.current
    val book = LocalBook.current
    // An account or category that is gone counts as none.
    val draft = if (isNew && template.name.isNotEmpty()) null else rememberDraft("template", template.id.takeIf { !isNew }, template.takeIf { !isNew })
    var t by draft.keep("t") { template.copy(accountId = book.account(template.accountId)?.id, destinationId = book.account(template.destinationId)?.id,
        categoryId = book.category(template.categoryId)?.id, detail = template.detail.takeIf { book.category(template.categoryId) != null }, subcategoryId = template.subcategoryId.takeIf { book.category(template.categoryId) != null }) }
    var amount by draft.keep("amount") { template.amountSen?.let(Money::plain).orEmpty() }
    val transfer = t.type == TransactionType.TRANSFER
    val asking = rememberAsking()
    FormPage(if (isNew) "New template" else "Edit template", onSave = {
        val sen = Money.parse(amount)
        val problem = NameRules.problem(t.name)
        if (problem != null) asking.ask(Spot.NAME, problem)
        else if (amount.isNotEmpty() && sen == null) asking.ask(Spot.AMOUNT, Money.problem(amount))
        else ui.save { saveItem(TemplateType, t.copy(name = t.name.trim(), amountSen = sen, destinationId = t.destinationId.takeIf { transfer }, categoryId = t.categoryId.takeIf { !transfer },
            detail = t.detail.takeIf { !transfer && t.categoryId != null }, subcategoryId = t.subcategoryId.takeIf { !transfer && t.categoryId != null }, merchant = t.merchant.clean(), note = t.note.clean())) }
    }) {
        Segments(listOf(TransactionType.EXPENSE, TransactionType.INCOME, TransactionType.TRANSFER, TransactionType.REFUND), t.type, { it.label }) { t = t.copy(type = it) }
        Section("Name") { Asked(asking, Spot.NAME, t.name) { InputRow(t.name, "Template name") { t = t.copy(name = it) } } }
        Section("Amount (optional)", "Leave it empty if it changes every time.") { Asked(asking, Spot.AMOUNT, amount) { MoneyRow(amount) { amount = it } } }
        Section {
            if (transfer) TransferAccounts(book.accounts, t.accountId, t.destinationId, "Not set") { from, to -> t = t.copy(accountId = from, destinationId = to) }
            else {
                AccountPicker(if (t.type == TransactionType.EXPENSE) "Paid from" else "Received in", book.accounts, t.accountId, "Not set") { t = t.copy(accountId = it) }
                CategoryPicker(CategoryPick.of(t.categoryId, t), income = t.type == TransactionType.INCOME) { t = t.copy(categoryId = it.categoryId, detail = it.detail, subcategoryId = it.subcategoryId) }
            }
        }
        Section("Details") {
            if (!transfer) InputRow(t.merchant.orEmpty(), t.type.merchantTitle) { t = t.copy(merchant = it) }
            InputRow(t.note.orEmpty(), "Note (optional)") { t = t.copy(note = it) }
            if (!transfer) PaymentMethodPicker(t.method) { t = t.copy(method = it) }
        }
    }
}
