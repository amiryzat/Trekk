package com.amiryzat.trekk.ui

import androidx.compose.foundation.background
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.draw.drawBehind
import androidx.compose.animation.core.tween
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.amiryzat.trekk.*
import com.amiryzat.trekk.R
import com.amiryzat.trekk.domain.*
import java.time.LocalDate
import java.time.YearMonth

@Composable
fun GoalsTab() {
    val ui = LocalUi.current
    val book = LocalBook.current
    val today = Ledger.today()
    var adding by remember { mutableStateOf<SavingsGoal?>(null) }
    val title = { b: Budget -> book.category(b.categoryId)?.name ?: "Overall budget" }
    // The overall one first.
    val budgets = remember(book, today) { book.budgets.sortedWith(compareBy({ it.categoryId != null }, { title(it).lowercase() })).map { Triple(it, title(it), BudgetPlan.status(it, today, book.confirmed)) } }
    TabList(gap = 10.dp) {
        item {
            TabTitle("Goals") {
                MenuButton(R.drawable.ic_add, "Add", listOf(MenuItem("Add Budget", R.drawable.ic_speed) { ui.push(form = true) { BudgetForm(null) } },
                    MenuItem("Add Savings Goal", R.drawable.ic_target) { ui.push(form = true) { GoalForm(null) } }))
            }
        }
        item { Heading("Subscriptions") }
        item { SubscriptionCard() }
        if (budgets.isEmpty() && book.goals.isEmpty()) emptyBelow("No budgets or goals", R.drawable.ic_target)
        if (budgets.isNotEmpty()) item("budgets") { BudgetsCard(budgets) }
        if (book.goals.isNotEmpty()) item { Heading("Savings Goals") }
        items(book.goals, { it.id }) { goal ->
            SwipeDelete(goal.name, { ui.write("Couldn't delete") { remove(Kinds.goals, goal.id) } }, "This goal will be removed. Your transactions stay.") {
                ProgressCard(R.drawable.ic_target, goal.name, goal.savedSen, goal.targetSen, "Saved", "Goal", c.income, c.income, { AddPill("Add to ${goal.name}") { adding = goal } }, goalNotes(goal, today)) { ui.push(form = true) { GoalForm(goal) } }
            }
        }
    }
    adding?.let { goal ->
        var amount by remember { mutableStateOf("") }
        AlertDialog({ adding = null }, {
            TextButton({
                val sen = Money.parse(amount)
                adding = null
                if (sen == null) ui.problem = "Couldn't save" to Money.problem(amount) else ui.write { addToGoal(goal.id, sen) }
            }) { Text("Add", style = F.subhead.semi, color = c.amber) }
        }, dismissButton = { TextButton({ adding = null }) { Text("Cancel", color = c.muted) } }, title = { Text("Add to ${goal.name}", style = F.title3) }, containerColor = c.card, text = {
            Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                Text("This is added to what you've already saved.", style = F.subhead, color = c.muted)
                MoneyInput(amount, Modifier.fillMaxWidth().card(12.dp, c.raised).padding(14.dp, 8.dp).heightIn(min = 36.dp)) { amount = it }
            }
        })
    }
}

/** One card as wide as the page with every budget in a row that is swiped sideways. The row runs to the edge of the card, so the next budget peeks in. */
@Composable
private fun BudgetsCard(budgets: List<Triple<Budget, String, BudgetStatus>>) {
    val ui = LocalUi.current
    val pace = budgets.any { it.third.pace != null }
    val row = rememberLazyListState()
    LaunchedEffect(budgets.first().first.id) { row.animateScrollToItem(0) } // a list stays with what it shows, so a new one in front would be out of sight
    val wide = 150.dp * LocalDensity.current.fontScale.coerceIn(1f, 1.7f)
    Column(Modifier.card(22.dp).padding(vertical = 16.dp), Arrangement.spacedBy(14.dp)) {
        Row(Modifier.padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(if (budgets.all { it.third.period == RepeatCycle.MONTHLY }) "Monthly Budgets" else "Budgets", Modifier.weight(1f).semantics { heading() }, style = F.headline, color = c.text)
            AddPill("Add Budget") { ui.push(form = true) { BudgetForm(null) } }
        }
        LazyRow(state = row, contentPadding = PaddingValues(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            moving { items(budgets, { it.first.id }) { (budget, name, status) -> BudgetCard(budget, name, status, pace, Modifier.width(wide)) } }
        }
    }
}

/** A budget: how much is used around its category's icon, then what was spent and what is left. [pace]: whether any of them has that line, so that all are as tall as each other. */
@Composable
private fun BudgetCard(budget: Budget, name: String, status: BudgetStatus, pace: Boolean, modifier: Modifier) {
    val ui = LocalUi.current
    val category = LocalBook.current.category(budget.categoryId)
    val over = status.remainingSen < 0
    val percent = maxOf(status.spentSen * 100 / status.limitSen, 0)
    var asking by remember { mutableStateOf(false) }
    val ring = @Composable { BudgetRing(category?.let { symbolIcon(it.symbol) } ?: R.drawable.ic_speed, category?.let { c.category(it.color) } ?: c.controlAccent, status.spentSen.toFloat() / status.limitSen) }
    val corner = @Composable {
        Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text("$percent%", style = F.caption.semi, color = if (over) c.warning else c.muted)
            if (status.period != RepeatCycle.MONTHLY) Text(status.`when`.replaceFirstChar(Char::uppercase), style = F.caption2, color = c.muted)
        }
    }
    val figures = @Composable {
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Fit(Money.format(status.spentSen), F.headline, c.text)
            Fit(status.left, F.caption, if (over) c.warning else c.muted)
            if (pace) Fit(status.pace ?: " ", F.caption2, c.muted)
        }
    }
    HoldRow(MenuItem("Delete", R.drawable.ic_delete, color = c.error) { asking = true }, { ui.push(form = true) { BudgetForm(budget) } }, modifier.clip(RoundedCornerShape(16.dp)).background(c.raised)) {
        Column(Modifier.clearAndSetSemantics { contentDescription = "$name, $percent%. Spent ${Money.format(status.spentSen)} of ${Money.format(status.limitSen)}. ${status.note}" }.padding(14.dp)) {
            Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween) { ring(); corner() }
            Fit(name, F.subhead, c.text, Modifier.padding(top = 12.dp, bottom = 14.dp))
            figures()
        }
    }
    if (asking) Ask("Delete $name?", "This budget will be removed. Your transactions stay.", "Delete", close = { asking = false }) { ui.write("Couldn't delete") { remove(Kinds.budgets, budget.id) } }
}

/** A category's icon with what is used up around it. Past the limit the ring is closed, in the colour of a warning. */
@Composable
private fun BudgetRing(icon: Int, color: Color, progress: Float) {
    val ink = if (progress > 1) c.expenseIcon else color
    val shown by animateFloatAsState(progress.coerceIn(0f, 1f), tween(400), label = "budget")
    Box(Modifier.size(56.dp).drawBehind {
        drawCircle(color, 21.dp.toPx())
        val line = Stroke(4.dp.toPx(), cap = StrokeCap.Round)
        drawCircle(ink.copy(alpha = 0.22f), size.width / 2 - line.width / 2, style = line)
        if (shown > 0) drawArc(ink, -90f, 360 * shown, false, Offset(line.width / 2, line.width / 2), Size(size.width - line.width, size.height - line.width), style = line)
    }, Alignment.Center) { Icon(painterResource(icon), null, Modifier.size(22.dp), c.onAction) }
}

@Composable
private fun ProgressCard(icon: Int, title: String, part: Long, whole: Long, partName: String, wholeName: String, color: Color, ink: Color, extra: @Composable () -> Unit = {},
    notes: List<String> = emptyList(), noteColor: Color = c.muted, onClick: () -> Unit) =
    Column(Modifier.card(18.dp).clickable(onClickLabel = "Edit", onClick = onClick).padding(16.dp), Arrangement.spacedBy(12.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(painterResource(icon), null, Modifier.size(22.dp), c.text)
            Text(title, Modifier.weight(1f), style = F.headline, color = c.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text("${maxOf(part * 100 / whole, 0)}%", style = F.caption.semi, color = ink)
            extra()
        }
        Track(part.toFloat() / whole, color)
        Row { Note("$partName ${Money.format(part)}", Modifier.weight(1f)); Note("$wholeName ${Money.format(whole)}") }
        for (note in notes) Note(note, color = noteColor)
    }

/** Only for a goal with a deadline or automatic saving. */
private fun goalNotes(goal: SavingsGoal, today: LocalDate): List<String> = goal.extra.run {
    if (this == GoalExtra()) return emptyList()
    if (goal.savedSen >= goal.targetSen) return listOf("Reached")
    listOfNotNull(deadline?.let { deadlineNote(goal.targetSen, goal.savedSen, it, today) },
        if (autoSen != null && autoCycle != null && autoNext != null) "Adds ${Money.format(autoSen)} ${autoCycle.label.lowercase()} · next ${autoNext.short}" else null)
}

private fun deadlineNote(target: Long, saved: Long, deadline: LocalDate, today: LocalDate) = when {
    deadline < today -> "The deadline was ${deadline.short}"
    GoalPlan.monthsLeft(deadline, today) == 1 -> "${Money.format(target - saved)} to go by ${deadline.short}"
    else -> "${Money.format(GoalPlan.monthlySen(target, saved, deadline, today))} a month to get there by ${deadline.short}"
}

@Composable
private fun BudgetForm(budget: Budget?) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val draft = rememberDraft("budget", budget?.id, budget)
    var category by draft.keep("category") { budget?.categoryId }
    var amount by draft.keep("amount") { budget?.limitSen?.let(Money::plain).orEmpty() }
    var period by draft.keep("period") { budget?.extra?.period ?: RepeatCycle.MONTHLY }
    var days by draft.keep("days") { budget?.extra?.days ?: (1..7).toList() }
    val context = androidx.compose.ui.platform.LocalContext.current
    var alerts by remember { mutableStateOf(BudgetAlerts.isOn(context)) }
    var asking by remember { mutableStateOf(false) }
    if (asking && budget != null) Ask("Delete this budget?", "Your transactions stay.", "Delete", close = { asking = false }) { ui.save { remove(Kinds.budgets, budget.id) } }
    FormPage(if (budget == null) "New budget" else "Edit budget", onSave = {
        val sen = Money.parse(amount)
        if (sen == null) ui.problem = "Couldn't save" to Money.problem(amount)
        else ui.save { setBudget(category, sen, budgetExtra(period, days)); if (budget != null && budget.categoryId != category) remove(Kinds.budgets, budget.id) }
    }) {
        Section {
            CategoryPicker(category, "Applies to", "All spending") { id, _ -> category = id }
            val limit = if (period == RepeatCycle.FORTNIGHTLY) "2-week limit" else "${period.label} limit"
            LabelRow(limit) { MoneyInput(amount, label = limit) { amount = it } }
        }
        Section(footer = if (period == RepeatCycle.DAILY) "Only spending on these days counts." else null) {
            Picker("Period", budgetPeriods, period, { it.label }) { period = it }
            if (period == RepeatCycle.DAILY) WeekdayRow(days) { days = it }
        }
        Section(footer = "At 80%, 95% and 100%, for all your budgets on this phone.") {
            SwitchRow("Budget alerts", alerts) { alerts = it; BudgetAlerts.turn(context, it) }
        }
        if (budget != null) TextButton({ asking = true }, Modifier.fillMaxWidth()) { Text("Delete Budget", style = F.headline, color = c.error) }
    }
}

/** The days of the week as seven buttons, 1 = Monday to 7 = Sunday. The last one can't be switched off. */
@Composable
fun WeekdayRow(days: List<Int>, onChange: (List<Int>) -> Unit) = Row(Modifier.fillMaxWidth().padding(12.dp), Arrangement.spacedBy(6.dp)) {
    for (day in java.time.DayOfWeek.entries) {
        val on = day.value in days
        val name = day.getDisplayName(java.time.format.TextStyle.FULL, java.util.Locale.ENGLISH)
        Box(Modifier.weight(1f).heightIn(min = 42.dp).clip(CircleShape).background(if (on) c.actionFill else c.raised)
            .clickable(role = Role.Checkbox) { if (!on) onChange((days + day.value).sorted()) else if (days.size > 1) onChange(days - day.value) }
            .semantics { contentDescription = name; selected = on }, Alignment.Center) {
            Text(name.take(1), Modifier.clearAndSetSemantics {}, style = F.subhead.semi, color = if (on) c.onAction else c.text)
        }
    }
}

@Composable
private fun GoalForm(goal: SavingsGoal?) {
    val ui = LocalUi.current
    val draft = rememberDraft("goal", goal?.id, goal)
    var name by draft.keep("name") { goal?.name.orEmpty() }
    var target by draft.keep("target") { goal?.targetSen?.let(Money::plain).orEmpty() }
    var saved by draft.keep("saved") { goal?.savedSen?.let(Money::plain).orEmpty() }
    val today = Ledger.today()
    val old = goal?.extra ?: GoalExtra()
    var hasDeadline by draft.keep("hasDeadline") { old.deadline != null }
    var deadline by draft.keep("deadline") { old.deadline ?: today.plusYears(1) }
    var savesItself by draft.keep("savesItself") { old.autoSen != null }
    var auto by draft.keep("auto") { old.autoSen?.let(Money::plain).orEmpty() }
    var cycle by draft.keep("cycle") { old.autoCycle ?: RepeatCycle.MONTHLY }
    var next by draft.keep("next") { old.autoNext ?: today }
    FormPage(if (goal == null) "New goal" else "Edit goal", onSave = {
        val to = Money.parse(target)
        val have = optionalSen(saved)
        val each = Money.parse(auto)
        // An unchanged date keeps the chosen day, which a short month may not show.
        val day = if (next != old.autoNext || cycle != old.autoCycle) next.dayOfMonth else old.autoDay
        val extra = GoalExtra(deadline.takeIf { hasDeadline }).let { if (savesItself) it.copy(autoSen = each, autoCycle = cycle, autoNext = next, autoDay = day) else it }
        when {
            to == null -> ui.problem = "Couldn't save" to "Enter a valid target."
            have == null -> ui.problem = "Couldn't save" to "Enter a valid saved amount."
            savesItself && each == null -> ui.problem = "Couldn't save" to "Enter a valid amount to add."
            else -> ui.save { saveGoal(goal?.id, name, to, have, extra) }
        }
    }) {
        Section {
            InputRow(name, "Goal name") { name = it }
            LabelRow("Target") { MoneyInput(target, label = "Target") { target = it } }
            LabelRow("Already saved") { MoneyInput(saved, label = "Already saved") { saved = it } }
        }
        val to = Money.parse(target)
        val have = optionalSen(saved) ?: 0
        Section(footer = if (hasDeadline && to != null && have < to) deadlineNote(to, have, deadline, today) else null) {
            SwitchRow("Deadline", hasDeadline) { hasDeadline = it }
            if (hasDeadline) DateRow("Reach it by", deadline) { deadline = it }
        }
        Section(footer = if (savesItself) "Raises the saved amount until the target is reached. It moves no money and adds no transaction." else null) {
            SwitchRow("Save automatically", savesItself) { savesItself = it }
            if (savesItself) {
                LabelRow("Amount to add") { MoneyInput(auto, label = "Amount to add") { auto = it } }
                Picker("How often", RepeatCycle.entries, cycle, { it.label }) { cycle = it }
                DateRow("Next date", next, from = minOf(next, today)) { next = it }
            }
        }
    }
}

// MARK: Subscriptions

/** [bills]: electricity, water, rent and so on, listed apart from subscriptions. */
@Composable
private fun SubscriptionCard(bills: Boolean = false) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val mine = book.subscriptions.filter { (it.extra.isBill == true) == bills }
    Column(Modifier.card(18.dp).padding(16.dp), Arrangement.spacedBy(8.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Fit("${Money.format(Subscription.monthlyTotal(mine))}/mo", F.headline, c.text, Modifier.weight(1f))
            AddPill(if (bills) "Add Bill" else "Add Subscription") { ui.push(form = true) { SubscriptionForm(newSubscription(book, inBills = bills, isBill = bills), false) } }
        }
        if (mine.isEmpty()) Note(if (bills) "Add electricity, water, rent, internet and other bills." else "Add a subscription to track its monthly cost.")
        Rows(inset = 52.dp) {
            for (s in mine) key(s.id) {
                Row(Modifier.clickable { ui.push(form = true) { SubscriptionForm(s, true) } }.heightIn(min = 58.dp).padding(vertical = 6.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                    Logo(s.logo)
                    Column(Modifier.weight(1f)) {
                        Text(s.name, style = F.subhead.semi, color = c.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Note("${s.cycle.title} · ${if (s.hasEnded()) "Ended" else s.nextDate.dayText}")
                    }
                    Text(s.amountText, style = F.subhead.semi, color = c.text, maxLines = 1)
                }
            }
        }
    }
}

private fun newSubscription(book: Book, inBills: Boolean = false, date: LocalDate = Ledger.today(), isBill: Boolean = false) = Subscription(newId(), scheduled = date, showsInBills = inBills,
    payment = if (isBill) BillPayment.ON_CHECK else BillPayment.REMINDER, categoryId = usualCategory(book, isBill), extra = SubscriptionExtra(isBill = true.takeIf { isBill }))
private fun usualCategory(book: Book, isBill: Boolean) = book.categories.find { CategoryRules.categoryKey(it.name) == CategoryRules.categoryKey(if (isBill) "Bills" else CategoryRules.subscriptions) }?.id

@Composable
private fun SubscriptionForm(start: Subscription, editing: Boolean) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val draft = rememberDraft(if (start.extra.isBill == true) "bill" else "subscription", start.id.takeIf { editing }, start.takeIf { editing })
    var s by draft.keep("s") { start }
    var amount by draft.keep("amount") { if (editing) moneyText(start.amountSen) else "" }
    var date by draft.keep("date") { start.nextDate }
    var deleting by remember { mutableStateOf(false) }
    val pick = rememberLogoPicker { s = s.copy(logo = it) }
    val isBill = s.extra.isBill == true
    val varies = s.extra.varies == true
    val noun = if (isBill) "Bill" else "Subscription"
    FormPage(if (editing) "Edit $noun" else "Add $noun", save = null) {
        if (!editing) Section {
            SegmentRow(listOf(false, true), isBill, { if (it) "Bill" else "Subscription" }) { bill ->
                // The category follows unless the user picked another one.
                val category = if (s.categoryId == usualCategory(book, isBill)) usualCategory(book, bill) else s.categoryId
                s = s.copy(categoryId = category, extra = s.extra.copy(isBill = true.takeIf { bill })).let { if (bill && !it.showsInBills) it.copy(showsInBills = true, payment = BillPayment.ON_CHECK) else it }
            }
        }
        Section(if (isBill) "Bill name" else "Service name") { InputRow(s.name, if (isBill) "e.g. Electricity, Water, Rent" else "e.g. Netflix, Spotify, Gym") { s = s.copy(name = it) } }
        Section(if (varies) "Usual amount (optional)" else "Amount") {
            SwitchRow("Amount changes every time", varies, "Trekk asks for it when you tick the bill.") { on ->
                s = s.copy(extra = s.extra.copy(varies = true.takeIf { on }), payment = if (on && s.payment == BillPayment.AUTOMATIC) BillPayment.ON_CHECK else s.payment)
            }
            Row(Modifier.padding(end = 14.dp), verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.weight(1f)) { MoneyRow(amount) { amount = it } }
                Text("MYR", Modifier.clip(CircleShape).background(c.raised).padding(10.dp, 6.dp), style = F.caption.semi, color = c.text)
            }
        }
        Section("Cover logo (optional)") { LogoRows(s.logo, "logo", pick) { s = s.copy(logo = null) } }
        Section("Billing cycle") {
            SegmentRow(BillingCycle.entries, s.cycle, { it.title }) { s = s.copy(cycle = it) }
            DateRow("Next billing date", date) { date = it }
            SwitchRow("Has an end date", s.extra.endsOn != null) { on -> s = s.copy(extra = s.extra.copy(endsOn = if (on) date.plusYears(1) else null)) }
            s.extra.endsOn?.let { last -> DateRow("Last day", last) { s = s.copy(extra = s.extra.copy(endsOn = it)) } }
        }
        Section {
            if (!isBill) SwitchRow("Show in Bills", s.showsInBills, "Track it in the Bills checklist on Home.") { s = s.copy(showsInBills = it) }
            if (s.showsInBills) {
                Column(Modifier.padding(12.dp), Arrangement.spacedBy(10.dp)) {
                    Segments(if (varies) BillPayment.entries - BillPayment.AUTOMATIC else BillPayment.entries, s.payment, { it.title }) { s = s.copy(payment = it) }
                    Note(when (s.payment) {
                        BillPayment.AUTOMATIC -> "Records an expense on its billing date when Trekk is active."
                        BillPayment.ON_CHECK -> "Tick it in Bills when you pay to record the expense."
                        BillPayment.REMINDER -> "Tick it in Bills to track payment without recording an expense."
                    }, Modifier.padding(horizontal = 4.dp))
                }
                Column(Modifier.padding(vertical = 10.dp)) {
                    Note("Account", Modifier.padding(horizontal = 16.dp))
                    Chips(book.accounts.map { it.id } + null, s.accountId, { book.account(it)?.name ?: "Unassigned" }, Modifier.padding(horizontal = 12.dp, vertical = 8.dp)) { s = s.copy(accountId = it) }
                    if (s.accountId == null && s.payment != BillPayment.REMINDER) Note("Choose an account before this bill can record an expense.", Modifier.padding(horizontal = 16.dp))
                }
                Picker("Paid with", listOf(null) + PaymentMethod.entries, s.method, { it?.label ?: "None" }) { s = s.copy(method = it) }
            }
        }
        Section { CategoryPicker(s.categoryId) { id, _ -> s = s.copy(categoryId = id) } }
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            BigButton(if (editing) "Save changes" else "Add $noun", enabled = !ui.busy) {
                val sen = if (varies && amount.isEmpty()) 0 else Money.parse(amount)
                if (sen == null) ui.problem = "Couldn't save" to Money.problem(amount) else ui.save { saveSubscription(s.copy(amountSen = sen), date, start.nextDate.takeIf { editing }) }
            }
            if (editing) BigButton("Delete $noun", fill = c.card, color = c.error) { deleting = true }
        }
    }
    if (deleting) Ask("Delete $noun?", "Previously recorded expenses stay in Transactions.", "Delete", close = { deleting = false }) { ui.save("Couldn't delete") { remove(Kinds.subscriptions, start.id) } }
}

@Composable
fun LogoRows(logo: String?, noun: String, pick: () -> Unit, clear: () -> Unit) {
    FormRow(Modifier.clickable(role = Role.Button, onClick = pick)) {
        if (logo == null) IconBadge(R.drawable.ic_image, size = 48.dp) else Logo(logo, 48.dp)
        Text(if (logo == null) "Choose $noun" else "Change $noun", style = F.body, color = c.text)
    }
    if (logo != null) ActionRow("Remove $noun", c.error, onClick = clear)
}

// MARK: Bills

private fun ordinal(day: Int) = "$day" + if (day in 11..13) "th" else when (day % 10) { 1 -> "st"; 2 -> "nd"; 3 -> "rd"; else -> "th" }

/** Everything owed on one page: what to pay this month, and the debt behind it. */
@Composable
fun BillsPage() {
    var debt by rememberSaveable { mutableStateOf(false) }
    // Kept here, so a look at Debt doesn't lose the chosen month.
    val month = remember { mutableStateOf(YearMonth.from(Ledger.today())) }
    val switch = @Composable { Segments(listOf(false, true), debt, { if (it) "Debt" else "Bills" }) { debt = it } }
    if (debt) DebtHalf(switch) else BillsHalf(month, switch)
}

/** The monthly checklist. */
@Composable
private fun BillsHalf(chosen: MutableState<YearMonth>, switch: @Composable () -> Unit) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val today = Ledger.today()
    val current = YearMonth.from(today)
    var month by chosen
    var paying by remember { mutableStateOf<BillOccurrence?>(null) }
    val bills = remember(book, month) { BillsMonth(month, book.subscriptions, book.transactions) }
    val plans = remember(book, month) {
        val tracked = book.purchases.filter { it.tracksInBills }.associateBy { it.id }
        book.ledger.lines.filter { it.purchaseId in tracked && YearMonth.from(it.due) == month }.map { tracked.getValue(it.purchaseId) to it }.sortedWith(compareBy({ it.second.due }, { it.first.item }))
    }
    val total = bills.totalSen + plans.sumOf { it.second.amountSen }
    val paid = bills.paidSen + plans.sumOf { (_, line) -> if (line.remainingSen == 0L) line.amountSen else line.paidSen }
    val failed = "Couldn't update bill"
    val felt = feltWhenPaid()

    Page("Bills & Debt", actions = { IconButton({ ui.push(form = true) { SubscriptionForm(newSubscription(book, true, if (month == current) today else month.atDay(1)), false) } }) { Icon(painterResource(R.drawable.ic_add), "Add", tint = c.amber) } }) {
        item { switch() }
        item {
            Row(Modifier.card(), verticalAlignment = Alignment.CenterVertically) {
                IconButton({ month = month.minusMonths(1) }) { Icon(painterResource(R.drawable.ic_chevron_left), "Previous month", tint = c.apricot) }
                Text(month.show("MMMM yyyy"), Modifier.weight(1f).semantics { heading(); liveRegion = LiveRegionMode.Polite }, style = F.headline, color = c.apricot, textAlign = TextAlign.Center)
                IconButton({ month = month.plusMonths(1) }) { Icon(painterResource(R.drawable.ic_chevron_right), "Next month", tint = c.apricot) }
            }
        }
        item {
            val spare = bills.moneyInSen - total
            Column(Modifier.card(22.dp).fillMaxWidth().padding(18.dp), Arrangement.spacedBy(14.dp)) {
                Column { Text(if (month == current) "Remaining this month" else "Remaining", style = F.subhead, color = c.muted); RollingText(Money.format(total - paid), F.largeTitle, c.text, least = 0.7f) }
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    for ((name, sen, color) in listOf(Triple("Paid", paid, c.income), Triple("Total", total, c.text), Triple("Money in", bills.moneyInSen, c.income))) Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}) {
                        Text(name, style = F.subhead.semi, color = c.muted)
                        RollingText(Money.format(sen), F.subhead.semi, color, least = 0.7f)
                    }
                }
                Track(if (total > 0) paid.toFloat() / total else 0f, c.controlAccent, Modifier.semantics { contentDescription = "Bills paid" })
                RollingText(when { total == 0L -> "No bills scheduled."; spare < 0 -> "Bills are ${Money.format(-spare)} more than what came in this month."; spare > 0 -> "Bills are covered with ${Money.format(spare)} to spare."; else -> "Money in covers this month's bills exactly." },
                    F.caption, if (spare < 0 && total != 0L) c.warning else c.muted)
            }
        }
        if (bills.coverage.isNotEmpty()) {
            item { Heading("Bills by account") }
            item {
                Rows(Modifier.card(22.dp).padding(horizontal = 14.dp), inset = 50.dp) {
                    for (row in bills.coverage.sortedWith(compareBy({ it.accountId == null }, { book.account(it.accountId)?.name?.lowercase() }))) {
                        val name = book.account(row.accountId)?.name
                        val short = row.totalSen - row.moneyInSen
                        Row(Modifier.padding(vertical = 10.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
                            IconBadge(if (name == null) R.drawable.ic_help else R.drawable.ic_credit_card)
                            Column(Modifier.weight(1f)) {
                                Text(name ?: "No account set", style = F.subhead.semi, color = c.text)
                                RollingText("${Money.format(row.totalSen)} in bills" + if (name == null) "" else " · ${Money.format(row.moneyInSen)} came in", F.caption, c.muted)
                            }
                            if (name != null) RollingText(if (short > 0) "${Money.format(short)} short" else "Covered", F.caption.semi, if (short > 0) c.warning else c.income)
                        }
                    }
                }
            }
            item { Note("Money in includes incoming transfers for each account.") }
        }
        if (bills.bills.isEmpty() && plans.isEmpty()) emptyBelow("No bills this month", R.drawable.ic_event_available)
        if (bills.bills.isNotEmpty()) item {
            Rows(Modifier.card(22.dp).padding(start = 4.dp, end = 14.dp), inset = 56.dp) {
                for (bill in bills.bills) key(bill.key) {
                    val s = bill.subscription
                    val payment = bill.transaction
                    val late = !bill.isPaid && bill.date < today
                    val needsAccount = !bill.isPaid && s.payment != BillPayment.REMINDER && bill.accountId == null
                    val edit = { ui.push(form = true) { SubscriptionForm(s, true) } }
                    TickRow(bill.isPaid, s.name, bill.isPaid || s.payment != BillPayment.AUTOMATIC || s.asksAmount || bill.date <= today, {
                        when {
                            payment != null -> ui.write(failed) { deleteTransaction(payment.id) }
                            bill.reminderDone -> ui.write(failed) { untickReminder(s.id, bill.date) }
                            needsAccount -> edit()
                            s.asksAmount -> paying = bill
                            else -> ui.write(failed, felt) { tickBill(s.id, bill.date) }
                        }
                    }, { Logo(s.logo, 36.dp) }, when {
                        payment?.subscription?.automatic == true -> "Paid automatically"
                        bill.isPaid -> "Paid"
                        else -> (if (late) "Overdue since " else "Due ") + ordinal(bill.date.dayOfMonth) + if (needsAccount) " · Choose account" else ""
                    }, late || needsAccount, if (payment != null) Money.format(bill.amountSen) else s.amountText, edit)
                }
            }
        }
        if (plans.isNotEmpty()) {
            item { Heading("PayLater & loans") }
            item {
                Rows(Modifier.card(22.dp).padding(start = 4.dp, end = 14.dp), inset = 56.dp) {
                    for ((plan, line) in plans) key(line.key) {
                        val done = line.remainingSen == 0L
                        val late = !done && line.due < today
                        val needsAccount = !done && plan.paymentMode != BillPayment.REMINDER && plan.paidFromAccountId == null
                        val profile = book[Kinds.payLaterAccounts][plan.accountId]
                        val running = profile?.isRunningBalance == true
                        val day = ordinal(line.due.dayOfMonth)
                        TickRow(done, if (running) book.account(plan.accountId)?.name ?: plan.item else plan.item, done || plan.paymentMode != BillPayment.AUTOMATIC || line.due <= today, {
                            ui.write(failed, { it: Unit -> if (!done) felt(it) }) { if (done) untickInstalment(plan.id, line.number) else tickInstalment(plan.id, line.number) }
                        }, { ProviderBadge(profile?.provider, plan.logo ?: profile?.logo, 36.dp) }, (if (running) plan.item else "${line.number} of ${line.count}") + " · " + when {
                            done -> if (line.paidOutside) "Paid" else "Paid · ${Money.format(line.amountSen)}"
                            late -> "Overdue since $day"
                            line.paidSen > 0 -> "${Money.format(line.paidSen)} paid · due $day"
                            else -> "Due $day"
                        } + if (needsAccount) " · Choose account" else "", late || needsAccount, if (done) line.amountSen else line.remainingSen) { ui.push { PlanPage(plan.id) } }
                    }
                }
            }
        }
    }
    paying?.let { PayDialog(it) { paying = null } }
}

/** A bill was paid: the phone confirms it with a tap. */
@Composable
private fun feltWhenPaid(): (Unit) -> Unit {
    val haptic = androidx.compose.ui.platform.LocalHapticFeedback.current
    return { haptic.performHapticFeedback(androidx.compose.ui.hapticfeedback.HapticFeedbackType.Confirm) }
}

/** What a bill whose amount changes was this time. */
@Composable
private fun PayDialog(bill: BillOccurrence, close: () -> Unit) {
    val ui = LocalUi.current
    val felt = feltWhenPaid()
    var amount by remember { mutableStateOf(moneyText(bill.amountSen)) }
    AlertDialog(close, {
        TextButton({
            val sen = Money.parse(amount)
            close()
            if (sen == null) ui.problem = "Couldn't update bill" to Money.problem(amount) else ui.write("Couldn't update bill", felt) { tickBill(bill.subscription.id, bill.date, sen) }
        }) { Text("Mark paid", style = F.subhead.semi, color = c.amber) }
    }, dismissButton = { TextButton(close) { Text("Cancel", color = c.muted) } }, title = { Text("Pay ${bill.subscription.name}", style = F.title3) }, containerColor = c.card, text = {
        Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
            Text("How much was it this time?", style = F.subhead, color = c.muted)
            MoneyInput(amount, Modifier.fillMaxWidth().card(12.dp, c.raised).padding(14.dp, 8.dp).heightIn(min = 36.dp)) { amount = it }
        }
    })
}

// MARK: Recurring

@Composable
fun RecurringPage() {
    val ui = LocalUi.current
    val book = LocalBook.current
    Page("Recurring", actions = { IconButton({ ui.push(form = true) { RecurringForm(null) } }, enabled = book.accounts.isNotEmpty()) { Icon(painterResource(R.drawable.ic_add), "Add recurring transaction", tint = if (book.accounts.isEmpty()) c.muted else c.amber) } }) {
        item { Heading("Subscriptions") }
        item { SubscriptionCard() }
        item { Heading("Bills") }
        item { SubscriptionCard(bills = true) }
        item { Heading("Income, expenses and transfers") }
        if (book.recurring.isEmpty()) emptyBelow("No recurring transactions", R.drawable.ic_calendar_clock)
        items(book.recurring, { it.id }) { item ->
            val income = item.type == TransactionType.INCOME
            val transfer = item.type == TransactionType.TRANSFER
            val from = book.account(item.accountId)?.name
            val to = book.account(item.extra.destinationId)?.name
            val name = item.merchant ?: if (transfer) "${from ?: "Unknown account"} → ${to ?: "Unknown account"}" else item.type.label
            val state = when { !item.isRunning -> "Paused"; transfer && to == null -> "Choose an account"; else -> "Next: ${item.nextDue.short}" }
            SwipeDelete(name, { ui.write("Couldn't delete") { remove(Kinds.recurring, item.id) } }, "Trekk stops adding it. Transactions already recorded stay.") {
                CardRow(if (income) R.drawable.ic_arrow_circle_down else if (transfer) R.drawable.ic_swap_horiz else R.drawable.ic_autorenew, name,
                    (if (item.isPlainMonthly) "" else "${(item.extra.cycle ?: RepeatCycle.MONTHLY).label} · ") + state, highlighted = income, amount = Money.format(item.amountSen),
                    caption = if (transfer) "Transfer" else from, shrink = transfer) { ui.push(form = true) { RecurringForm(item) } }
            }
        }
        if (book.recurring.isNotEmpty()) item { Note("Swipe left to delete.", Modifier.padding(start = 4.dp)) }
    }
}

@Composable
private fun RecurringForm(start: RecurringItem?) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val today = Ledger.today()
    val draft = rememberDraft("recurring", start?.id, start)
    var type by draft.keep("type") { start?.type ?: TransactionType.EXPENSE }
    var amount by draft.keep("amount") { moneyText(start?.amountSen) }
    var cycle by draft.keep("cycle") { start?.extra?.cycle ?: RepeatCycle.MONTHLY }
    /** 1 = Monday to 7 = Sunday. */
    var skipped by draft.keep("skipped") { start?.extra?.skipDays.orEmpty().toSet() }
    var account by draft.keep("account") { if (start == null) book.accounts.firstOrNull()?.id else start.accountId }
    var destination by draft.keep("destination") { start?.extra?.destinationId }
    var category by draft.keep("category") { start?.categoryId }
    var name by draft.keep("name") { start?.merchant.orEmpty() }
    var note by draft.keep("note") { start?.note.orEmpty() }
    var next by draft.keep("next") { start?.nextDue ?: today }
    var paused by draft.keep("paused") { start?.isRunning == false }
    val transfer = type == TransactionType.TRANSFER
    FormPage(if (start == null) "New recurring" else "Edit recurring", onSave = {
        val sen = Money.parse(amount)
        val from = account
        when { from == null -> ui.problem = "Couldn't save" to "Choose an account."; sen == null -> ui.problem = "Couldn't save" to Money.problem(amount)
            else -> {
                val item = RecurringItem(start?.id ?: newId(), type, sen, from, category, name, note, next.dayOfMonth, next, true, 0, 0, RecurringExtra(cycle, skipped.toList(), destination.takeIf { book.account(it) != null }))
                ui.save { saveRecurring(item, !paused); generateDueRecurring() }
            } }
    }) {
        Section {
            SegmentRow(listOf(TransactionType.EXPENSE, TransactionType.INCOME, TransactionType.TRANSFER), type, { it.label }) { type = it }
            MoneyRow(amount) { amount = it }
            Picker("Repeat", RepeatCycle.entries, cycle, { it.label }) { cycle = it }
            if (cycle == RepeatCycle.DAILY) Row(Modifier.fillMaxWidth().padding(12.dp, 8.dp), Arrangement.spacedBy(6.dp)) {
                for ((i, label) in listOf("Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun").withIndex()) {
                    val on = i + 1 !in skipped
                    // At least one day has to stay.
                    Box(Modifier.weight(1f).heightIn(min = 44.dp).clip(androidx.compose.foundation.shape.RoundedCornerShape(10.dp)).background(if (on) c.actionFill else c.raised)
                        .clickable(role = Role.Checkbox) { if (!on) skipped -= i + 1 else if (skipped.size < 6) skipped += i + 1 }.semantics { selected = on }, Alignment.Center) {
                        Fit(label, F.caption.semi, if (on) c.onAction else c.muted)
                    }
                }
            }
            DateRow(if (start == null) "First date" else "Next date", next, from = today) { next = it }
            RecordPicker(if (transfer) "From" else "Account", book.accounts, account, { it.name }, null) { account = it }
            if (transfer) RecordPicker("To", book.accounts, destination, { it.name }, null) { destination = it }
            else CategoryPicker(category, income = type == TransactionType.INCOME) { id, _ -> category = id }
        }
        Section("Details") { InputRow(name, "Name") { name = it }; InputRow(note, "Note (optional)") { note = it } }
        if (start != null) Section(footer = "Nothing is recorded while it is paused, or for that time afterwards.") { SwitchRow("Paused", paused) { paused = it } }
    }
}
