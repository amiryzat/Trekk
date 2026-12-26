package com.amiryzat.trekk.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.amiryzat.trekk.*
import com.amiryzat.trekk.R
import com.amiryzat.trekk.domain.*

/** The twin of MoneyPlanView. */
@Composable
fun MoneyPlanPage() {
    val ui = LocalUi.current
    val book = LocalBook.current
    val today = Ledger.today()
    var month by remember { mutableStateOf(ReportPeriod.of(ReportPeriod.Kind.MONTH, today)) }
    val plan = remember(book) { MoneyPlan.current(book.items(MoneyPlanType)) }
    val result = remember(book, month) { MoneyPlanMonth(plan, month.start, book.transactions, book.categories) }
    Page("Money Plan", actions = { TextButton({ ui.push(form = true) { MoneyPlanForm(plan) } }) { Text("Edit", style = F.headline, color = c.amber) } }) {
        item { PeriodStepper(month.title, { month = month.moved(-1) }, if (month.end <= today) ({ month = month.moved(1) }) else null) }
        item {
            ReportCard("Income", when {
                plan.incomeSen != null -> "The amount you typed in the plan"
                result.incomeSen > 0 -> "Income recorded this month"
                else -> "No income is recorded this month. You can type an amount in the plan."
            }) { RollingText(Money.format(result.incomeSen), F.title2, c.text) }
        }
        item {
            ReportCard("The Plan") {
                Bucket("Needs", plan.needsPercent, result.needsSen, result.needsTargetSen, result.needsSen > result.needsTargetSen)
                Bucket("Wants", plan.wantsPercent, result.wantsSen, result.wantsTargetSen, result.wantsSen > result.wantsTargetSen)
                Bucket("Savings", plan.savingsPercent, result.savedSen, result.savingsTargetSen, false)
                if (result.undecidedSen != 0L) FigureRow("Not decided", Money.format(result.undecidedSen), "Spending in categories that are neither a need nor a want yet.")
                Note("Savings is income minus all spending.")
            }
        }
        if (book.categories.isNotEmpty()) item {
            ReportCard("Need or Want", "Trekk suggests an answer for its own categories. A suggestion counts until you choose.", 4) {
                Rows(inset = 50.dp) { for (category in book.categories) NeedRow(category) }
            }
        }
    }
}

@Composable
private fun Bucket(title: String, percent: Int, sen: Long, target: Long, over: Boolean) = Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
    FigureRow("$title · $percent%", Money.format(sen), color = if (over) c.warning else c.text)
    Track(sen.toFloat() / maxOf(target, 1), if (over) c.expenseIcon else if (title == "Savings") c.income else c.controlAccent, Modifier.clearAndSetSemantics {})
    RollingText("Plan ${Money.format(target)}", F.caption, c.muted)
}

@Composable
private fun NeedRow(category: Category) {
    val ui = LocalUi.current
    var open by remember { mutableStateOf(false) }
    val need = category.countsAsNeed
    Row(Modifier.fillMaxWidth().clickable(onClickLabel = "Change", role = Role.DropdownList) { open = true }.heightIn(min = 52.dp).padding(vertical = 6.dp).semantics(mergeDescendants = true) {},
        Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
        IconBadge(symbolIcon(category.symbol), color = c.category(category.color))
        Text(category.name, Modifier.weight(1f), style = F.subhead.semi, color = c.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Box {
            Column(horizontalAlignment = Alignment.End) {
                Text(when (need) { true -> "Need"; false -> "Want"; null -> "Not decided" }, style = F.subhead.semi, color = if (need == null) c.muted else c.apricot)
                if (need != null && category.extra.isNeed == null) Text("Suggested", style = F.caption2, color = c.muted)
            }
            fun choice(title: String, value: Boolean?) = MenuItem(title, if (category.extra.isNeed == value) R.drawable.ic_check else R.drawable.ic_radio_button_unchecked) { ui.write("Couldn't save") { setNeed(category.id, value) } }
            Menu(open, { open = false }, listOf(choice("Need", true), choice("Want", false),
                choice(MoneyPlan.suggestion(category.name)?.let { "Suggested (${if (it) "Need" else "Want"})" } ?: "Not decided", null)))
        }
    }
}

@Composable
private fun MoneyPlanForm(plan: MoneyPlan) {
    val ui = LocalUi.current
    val draft = rememberDraft("moneyPlan", record = plan)
    var shares by draft.keep("shares") { listOf(plan.needsPercent, plan.wantsPercent, plan.savingsPercent).map(Int::toString) }
    var income by draft.keep("income") { moneyText(plan.incomeSen) }
    val percents = shares.map { it.toIntOrNull() ?: 0 }
    val total = percents.sumOf { minOf(it, 1_000) }
    FormPage("Edit plan", onSave = {
        val saved = MoneyPlan(MoneyPlan.id, percents[0], percents[1], percents[2], if (income.isBlank()) null else Money.parse(income))
        when {
            !saved.isValid -> ui.problem = "Couldn't save" to "The three shares must add up to 100%."
            income.isNotBlank() && saved.incomeSen == null -> ui.problem = "Couldn't save" to Money.problem(income)
            else -> ui.save { saveItem(MoneyPlanType, saved) }
        }
    }) {
        Section("Share of income (%)", "The three must add up to 100%.") {
            listOf("Needs", "Wants", "Savings").forEachIndexed { i, title ->
                LabelRow(title) { Input(shares[i], "0", keyboard = KeyboardType.Number, label = "$title, percent") { text -> shares = shares.toMutableList().also { it[i] = Money.wholeNumber(text) } } }
            }
            ValueRow("Total", "$total%", strong = total != 100)
        }
        Section("Income per month", "Leave it empty to use the income recorded in each month.") { MoneyRow(income, "Income per month", hint = "Optional") { income = it } }
    }
}
