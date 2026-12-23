package com.amiryzat.trekk.ui

import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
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
        if (templates.isEmpty()) item { Empty("No templates", R.drawable.ic_list_alt, "Tap + to add one, or choose Save as Template in a transaction.") }
        items(templates, { it.id }) { t ->
            val category = book.category(t.categoryId)
            val transfer = t.type == TransactionType.TRANSFER
            val from = book.account(t.accountId)?.name
            val parts = if (transfer) listOf("Transfer", listOfNotNull(from, book.account(t.destinationId)?.name).joinToString(" → ")) else listOf(category?.name ?: t.type.label, t.detail, from)
            SwipeDelete(t.name, { ui.write("Couldn't delete") { deleteItem(t.id) } }, "This template will be permanently removed.") {
                HoldRow(MenuItem("Edit", R.drawable.ic_edit_square) { ui.push(form = true) { TemplateForm(t, isNew = false) } }, { ui.push(form = true) { TransactionForm(start = t) } }) {
                    CardRow(if (transfer) R.drawable.ic_swap_horiz else category?.let { symbolIcon(it.symbol) } ?: R.drawable.ic_list_alt, t.name, parts.filter { !it.isNullOrEmpty() }.joinToString(" · "),
                        iconColor = category?.let { c.category(it.colorHex) } ?: c.accentIcon, amount = t.amountSen?.let(Money::format))
                }
            }
        }
        if (templates.isNotEmpty()) item { Note("Hold to edit. Swipe left to delete.", Modifier.padding(start = 4.dp)) }
    }
}

/** Adds or edits a template. Only the name is needed. */
@Composable
fun TemplateForm(template: Template, isNew: Boolean) {
    val ui = LocalUi.current
    val book = LocalBook.current
    // An account or category that is gone counts as none.
    var t by remember { mutableStateOf(template.copy(accountId = book.account(template.accountId)?.id, destinationId = book.account(template.destinationId)?.id,
        categoryId = book.category(template.categoryId)?.id, detail = template.detail.takeIf { book.category(template.categoryId) != null })) }
    var amount by remember { mutableStateOf(template.amountSen?.let(Money::plain).orEmpty()) }
    val transfer = t.type == TransactionType.TRANSFER
    FormPage(if (isNew) "New template" else "Edit template", onSave = {
        val sen = Money.parse(amount)
        val problem = NameRules.problem(t.name) ?: if (amount.isNotEmpty() && sen == null) Money.problem(amount) else null
        if (problem != null) ui.problem = "Couldn't save" to problem
        else ui.save { saveItem(TemplateType, t.copy(name = t.name.trim(), amountSen = sen, destinationId = t.destinationId.takeIf { transfer }, categoryId = t.categoryId.takeIf { !transfer },
            detail = t.detail.takeIf { !transfer && t.categoryId != null }, merchant = t.merchant.clean(), note = t.note.clean())) }
    }) {
        Section("Name") { InputRow(t.name, "Template name") { t = t.copy(name = it) } }
        Segments(listOf(TransactionType.EXPENSE, TransactionType.INCOME, TransactionType.TRANSFER, TransactionType.REFUND), t.type, { it.label }) { t = t.copy(type = it) }
        Section("Amount (optional)", "Leave it empty if it changes every time.") { MoneyRow(amount) { amount = it } }
        Section {
            RecordPicker(if (transfer) "From account" else "Account", book.accounts, t.accountId, { it.name }, "Not set") { t = t.copy(accountId = it) }
            if (transfer) RecordPicker("To account", book.accounts, t.destinationId, { it.name }, "Not set") { t = t.copy(destinationId = it) }
            else {
                RecordPicker("Category", book.categories, t.categoryId, { it.name }) { id -> t = t.copy(categoryId = id, detail = t.detail?.takeIf { it in book.category(id)?.extra?.details.orEmpty() }) }
                SubcategoryPicker(book.category(t.categoryId), t.detail) { t = t.copy(detail = it) }
            }
        }
        Section("Details") {
            InputRow(t.merchant.orEmpty(), "Merchant (optional)") { t = t.copy(merchant = it) }
            InputRow(t.note.orEmpty(), "Note (optional)") { t = t.copy(note = it) }
            Picker("Payment method", listOf(null) + PaymentMethod.entries, t.method, { it?.label ?: "None" }) { t = t.copy(method = it) }
        }
    }
}

/** The subcategories of the chosen category. Shows nothing when it has none. One removed from the category stays on the entries that have it. */
@Composable
fun SubcategoryPicker(category: Category?, detail: String?, onSelect: (String?) -> Unit) {
    val options = (category ?: return).extra.details.orEmpty().let { if (detail == null || detail in it) it else it + detail }
    if (options.isNotEmpty()) Picker("Subcategory", listOf(null) + options, detail, { it ?: "None" }, onSelect)
}
