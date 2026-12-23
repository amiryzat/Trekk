package com.amiryzat.trekk.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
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
    val month = YearMonth.from(Ledger.today())
    var adding by remember { mutableStateOf<SavingsGoal?>(null) }
    val title = { b: Budget -> book.category(b.categoryId)?.name ?: "Overall budget" }
    val budgets = remember(book, month) {
        book.budgets.sortedBy { title(it).lowercase() }.map { b -> Triple(b, title(b), Ledger.totals(if (b.categoryId == null) book.confirmed else book.confirmed.filter { it.categoryId == b.categoryId }, month).spendingSen) }
    }
    TabList(gap = 10.dp) {
        item {
            TabTitle("Goals") {
                MenuButton(R.drawable.ic_add, "Add", listOf(MenuItem("Add Budget", R.drawable.ic_speed) { ui.push(form = true) { BudgetForm(null) } },
                    MenuItem("Add Savings Goal", R.drawable.ic_target) { ui.push(form = true) { GoalForm(null) } }))
            }
        }
        item { Heading("Subscriptions") }
        item { SubscriptionCard() }
        item { Heading("Loans & BNPL") }
        item { LoansCard() }
        if (budgets.isEmpty() && book.goals.isEmpty()) item { Empty("No budgets or goals", R.drawable.ic_target, "Add a monthly budget or savings goal.") }
        if (budgets.isNotEmpty()) item { Heading("Monthly Budgets") }
        items(budgets, { it.first.id }) { (budget, name, spent) ->
            val over = spent > budget.limitSen
            SwipeDelete(name, { ui.write("Couldn't delete") { remove(Kinds.budgets, budget.id) } }, "This budget will be removed. Your transactions stay.") {
                ProgressCard(R.drawable.ic_speed, name, spent, budget.limitSen, "Spent", "Limit", if (over) c.expenseIcon else c.controlAccent, if (over) c.burntOrange else c.apricot) { ui.push(form = true) { BudgetForm(budget) } }
            }
        }
        if (book.goals.isNotEmpty()) item { Heading("Savings Goals") }
        items(book.goals, { it.id }) { goal ->
            SwipeDelete(goal.name, { ui.write("Couldn't delete") { remove(Kinds.goals, goal.id) } }, "This goal will be removed. Your transactions stay.") {
                ProgressCard(R.drawable.ic_target, goal.name, goal.savedSen, goal.targetSen, "Saved", "Goal", c.income, c.income, { AddPill("Add to ${goal.name}") { adding = goal } }) { ui.push(form = true) { GoalForm(goal) } }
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

@Composable
private fun ProgressCard(icon: Int, title: String, part: Long, whole: Long, partName: String, wholeName: String, color: Color, ink: Color, extra: @Composable () -> Unit = {}, onClick: () -> Unit) =
    Column(Modifier.card(18.dp).clickable(onClickLabel = "Edit", onClick = onClick).padding(16.dp), Arrangement.spacedBy(12.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(painterResource(icon), null, Modifier.size(22.dp), c.text)
            Text(title, Modifier.weight(1f), style = F.headline, color = c.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text("${maxOf(part * 100 / whole, 0)}%", style = F.caption.semi, color = ink)
            extra()
        }
        Track(part.toFloat() / whole, color)
        Row { Note("$partName ${Money.format(part)}", Modifier.weight(1f)); Note("$wholeName ${Money.format(whole)}") }
    }

@Composable
private fun BudgetForm(budget: Budget?) {
    val ui = LocalUi.current
    val book = LocalBook.current
    var category by remember { mutableStateOf(budget?.categoryId) }
    var amount by remember { mutableStateOf(budget?.limitSen?.let(Money::plain).orEmpty()) }
    FormPage(if (budget == null) "New budget" else "Edit budget", onSave = {
        val sen = Money.parse(amount)
        if (sen == null) ui.problem = "Couldn't save" to Money.problem(amount)
        else ui.save { setBudget(category, sen); if (budget != null && budget.categoryId != category) remove(Kinds.budgets, budget.id) }
    }) {
        Section {
            RecordPicker("Applies to", book.categories, category, { it.name }, "All spending") { category = it }
            LabelRow("Monthly limit") { MoneyInput(amount, label = "Monthly limit") { amount = it } }
        }
    }
}

@Composable
private fun GoalForm(goal: SavingsGoal?) {
    val ui = LocalUi.current
    var name by remember { mutableStateOf(goal?.name.orEmpty()) }
    var target by remember { mutableStateOf(goal?.targetSen?.let(Money::plain).orEmpty()) }
    var saved by remember { mutableStateOf(goal?.savedSen?.let(Money::plain).orEmpty()) }
    FormPage(if (goal == null) "New goal" else "Edit goal", onSave = {
        val to = Money.parse(target)
        val have = optionalSen(saved)
        when { to == null -> ui.problem = "Couldn't save" to "Enter a valid target."; have == null -> ui.problem = "Couldn't save" to "Enter a valid saved amount."; else -> ui.save { saveGoal(goal?.id, name, to, have) } }
    }) {
        Section {
            InputRow(name, "Goal name") { name = it }
            LabelRow("Target") { MoneyInput(target, label = "Target") { target = it } }
            LabelRow("Already saved") { MoneyInput(saved, label = "Already saved") { saved = it } }
        }
    }
}

// MARK: Subscriptions

@Composable
private fun SubscriptionCard() {
    val ui = LocalUi.current
    val book = LocalBook.current
    Column(Modifier.card(18.dp).padding(16.dp), Arrangement.spacedBy(8.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Fit("${Money.format(Subscription.monthlyTotal(book.subscriptions))}/mo", F.headline, c.text, Modifier.weight(1f))
            AddPill("Add Subscription") { ui.push(form = true) { SubscriptionForm(newSubscription(book), false) } }
        }
        if (book.subscriptions.isEmpty()) Note("Add a subscription to track its monthly cost.")
        Rows(inset = 52.dp) {
            for (s in book.subscriptions) key(s.id) {
                Row(Modifier.clickable { ui.push(form = true) { SubscriptionForm(s, true) } }.heightIn(min = 58.dp).padding(vertical = 6.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                    Logo(s.logo)
                    Column(Modifier.weight(1f)) {
                        Text(s.name, style = F.subhead.semi, color = c.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Note("${s.cycle.title} · ${s.nextDate.dayText}")
                    }
                    Text(Money.format(s.amountSen), style = F.subhead.semi, color = c.text, maxLines = 1)
                }
            }
        }
    }
}

private fun newSubscription(book: Book, inBills: Boolean = false, date: LocalDate = Ledger.today()) = Subscription(newId(), scheduled = date, showsInBills = inBills,
    categoryId = book.categories.find { CategoryRules.categoryKey(it.name) == CategoryRules.categoryKey(CategoryRules.subscriptions) }?.id)

@Composable
private fun SubscriptionForm(start: Subscription, editing: Boolean) {
    val ui = LocalUi.current
    val book = LocalBook.current
    var s by remember { mutableStateOf(start) }
    var amount by remember { mutableStateOf(if (editing) Money.plain(start.amountSen) else "") }
    var date by remember { mutableStateOf(start.nextDate) }
    var deleting by remember { mutableStateOf(false) }
    val pick = rememberLogoPicker { s = s.copy(logo = it) }
    FormPage(if (editing) "Edit Subscription" else "Add Subscription", save = null) {
        Section("Service name") { InputRow(s.name, "e.g. Netflix, Spotify, Gym") { s = s.copy(name = it) } }
        Section("Amount") {
            Row(Modifier.padding(end = 14.dp), verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.weight(1f)) { MoneyRow(amount) { amount = it } }
                Text("MYR", Modifier.clip(CircleShape).background(c.raised).padding(10.dp, 6.dp), style = F.caption.semi, color = c.text)
            }
        }
        Section("Cover logo (optional)") { LogoRows(s.logo, "logo", pick) { s = s.copy(logo = null) } }
        Section("Billing cycle") {
            SegmentRow(BillingCycle.entries, s.cycle, { it.title }) { s = s.copy(cycle = it) }
            DateRow("Next billing date", date) { date = it }
        }
        Section {
            SwitchRow("Show in Bills", s.showsInBills, "Track it in the Bills checklist on Home.") { s = s.copy(showsInBills = it) }
            if (s.showsInBills) {
                Column(Modifier.padding(12.dp), Arrangement.spacedBy(10.dp)) {
                    Segments(BillPayment.entries, s.payment, { it.title }) { s = s.copy(payment = it) }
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
        Section("Category (optional)") {
            Row(Modifier.horizontalScroll(rememberScrollState()).padding(8.dp, 12.dp).semantics { selectableGroup() }) {
                for (item in listOf(null) + book.categories) {
                    val on = s.categoryId == item?.id
                    Column(Modifier.width(84.dp).clip(androidx.compose.foundation.shape.RoundedCornerShape(12.dp)).clickable(role = Role.RadioButton) { s = s.copy(categoryId = item?.id) }.semantics { selected = on }.padding(2.dp, 4.dp),
                        Arrangement.spacedBy(5.dp), Alignment.CenterHorizontally) {
                        IconBadge(item?.let { symbolIcon(it.symbol) } ?: R.drawable.ic_cancel, on)
                        Text(item?.name ?: "None", style = F.caption2, color = if (on) c.apricot else c.muted, maxLines = 2, textAlign = TextAlign.Center)
                    }
                }
            }
        }
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            BigButton(if (editing) "Save changes" else "Add Subscription", enabled = !ui.busy) {
                val sen = Money.parse(amount)
                if (sen == null) ui.problem = "Couldn't save" to Money.problem(amount) else ui.save { saveSubscription(s.copy(amountSen = sen), date, start.nextDate.takeIf { editing }) }
            }
            if (editing) BigButton("Delete Subscription", fill = c.card, color = c.error) { deleting = true }
        }
    }
    if (deleting) Ask("Delete Subscription?", "Previously recorded expenses stay in Transactions.", "Delete", close = { deleting = false }) { ui.save("Couldn't delete") { remove(Kinds.subscriptions, start.id) } }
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

@Composable
fun BillsPage() {
    val ui = LocalUi.current
    val book = LocalBook.current
    val today = Ledger.today()
    val current = YearMonth.from(today)
    var month by remember { mutableStateOf(current) }
    val bills = remember(book, month) { BillsMonth(month, book.subscriptions, book.transactions) }
    val plans = remember(book, month) {
        val tracked = book.purchases.filter { it.tracksInBills }.associateBy { it.id }
        book.ledger.lines.filter { it.purchaseId in tracked && YearMonth.from(it.due) == month }.map { tracked.getValue(it.purchaseId) to it }.sortedWith(compareBy({ it.second.due }, { it.first.item }))
    }
    val total = bills.totalSen + plans.sumOf { it.second.amountSen }
    val paid = bills.paidSen + plans.sumOf { (_, line) -> if (line.remainingSen == 0L) line.amountSen else line.paidSen }
    val failed = "Couldn't update bill"

    Page("Bills", actions = { TextButton({ ui.push(form = true) { SubscriptionForm(newSubscription(book, true, if (month == current) today else month.atDay(1)), false) } }) { Text("Add", style = F.headline, color = c.amber) } }) {
        item { Text("Monthly paid / unpaid checklist", Modifier.fillMaxWidth(), style = F.subhead, color = c.muted, textAlign = TextAlign.Center) }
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
                Column { Text(if (month == current) "Remaining this month" else "Remaining", style = F.subhead, color = c.muted); Fit(Money.format(total - paid), F.largeTitle, c.text) }
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    for ((name, sen, color) in listOf(Triple("Paid", paid, c.income), Triple("Total", total, c.text), Triple("Money in", bills.moneyInSen, c.income))) Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}) {
                        Text(name, style = F.subhead.semi, color = c.muted)
                        Fit(Money.format(sen), F.subhead.semi, color)
                    }
                }
                Track(if (total > 0) paid.toFloat() / total else 0f, c.controlAccent, Modifier.semantics { contentDescription = "Bills paid" })
                Note(when { total == 0L -> "No bills scheduled."; spare < 0 -> "Bills are ${Money.format(-spare)} more than what came in this month."; spare > 0 -> "Bills are covered with ${Money.format(spare)} to spare."; else -> "Money in covers this month's bills exactly." },
                    color = if (spare < 0 && total != 0L) c.warning else c.muted)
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
                                Note("${Money.format(row.totalSen)} in bills" + if (name == null) "" else " · ${Money.format(row.moneyInSen)} came in")
                            }
                            if (name != null) Text(if (short > 0) "${Money.format(short)} short" else "Covered", style = F.caption.semi, color = if (short > 0) c.warning else c.income)
                        }
                    }
                }
            }
            item { Note("Money in includes incoming transfers for each account.") }
        }
        if (bills.bills.isEmpty() && plans.isEmpty()) item { Empty("No bills this month", R.drawable.ic_event_available, "Add a bill or enable Show in Bills for a subscription.") }
        if (bills.bills.isNotEmpty()) item {
            Rows(Modifier.card(22.dp).padding(start = 4.dp, end = 14.dp), inset = 56.dp) {
                for (bill in bills.bills) key(bill.key) {
                    val s = bill.subscription
                    val payment = bill.transaction
                    val late = !bill.isPaid && bill.date < today
                    val needsAccount = !bill.isPaid && s.payment != BillPayment.REMINDER && bill.accountId == null
                    val edit = { ui.push(form = true) { SubscriptionForm(s, true) } }
                    TickRow(bill.isPaid, s.name, bill.isPaid || s.payment != BillPayment.AUTOMATIC || bill.date <= today, {
                        when {
                            payment != null -> ui.write(failed) { deleteTransaction(payment.id) }
                            bill.reminderDone -> ui.write(failed) { untickReminder(s.id, bill.date) }
                            needsAccount -> edit()
                            else -> ui.write(failed) { tickBill(s.id, bill.date) }
                        }
                    }, { Logo(s.logo, 36.dp) }, when {
                        payment?.subscription?.automatic == true -> "Paid automatically"
                        bill.isPaid -> "Paid"
                        else -> (if (late) "Overdue since " else "Due ") + ordinal(bill.date.dayOfMonth) + if (needsAccount) " · Choose account" else ""
                    }, late || needsAccount, bill.amountSen, edit)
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
                            ui.write(failed) { if (done) untickInstalment(plan.id, line.number) else tickInstalment(plan.id, line.number) }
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
}

// MARK: Recurring

@Composable
fun RecurringPage() {
    val ui = LocalUi.current
    val book = LocalBook.current
    Page("Recurring", actions = { IconButton({ ui.push(form = true) { RecurringForm() } }, enabled = book.accounts.isNotEmpty()) { Icon(painterResource(R.drawable.ic_add), "Add recurring transaction", tint = if (book.accounts.isEmpty()) c.muted else c.amber) } }) {
        item { Heading("Subscriptions") }
        item { SubscriptionCard() }
        item { Heading("Monthly income and expenses") }
        if (book.recurring.isEmpty()) item { Empty("No recurring transactions", R.drawable.ic_calendar_clock, "Add monthly salary or other recurring transactions.") }
        items(book.recurring, { it.id }) { item ->
            val income = item.type == TransactionType.INCOME
            val name = item.merchant ?: item.type.label
            SwipeDelete(name, { ui.write("Couldn't delete") { remove(Kinds.recurring, item.id) } }, "Trekk stops adding it each month. Transactions already recorded stay.") {
                CardRow(if (income) R.drawable.ic_arrow_circle_down else R.drawable.ic_autorenew, name, "Next: ${item.nextDue.short}", highlighted = income, amount = Money.format(item.amountSen), caption = book.account(item.accountId)?.name)
            }
        }
        if (book.recurring.isNotEmpty()) item { Note("Swipe left to delete.", Modifier.padding(start = 4.dp)) }
    }
}

@Composable
private fun RecurringForm() {
    val ui = LocalUi.current
    val book = LocalBook.current
    val today = Ledger.today()
    var type by remember { mutableStateOf(TransactionType.EXPENSE) }
    var amount by remember { mutableStateOf("") }
    var account by remember { mutableStateOf(book.accounts.firstOrNull()?.id) }
    var category by remember { mutableStateOf<String?>(null) }
    var name by remember { mutableStateOf("") }
    var note by remember { mutableStateOf("") }
    var first by remember { mutableStateOf(today) }
    FormPage("New recurring", onSave = {
        val sen = Money.parse(amount)
        val from = account
        when { from == null -> ui.problem = "Couldn't save" to "Choose an account."; sen == null -> ui.problem = "Couldn't save" to Money.problem(amount)
            else -> ui.save { createRecurring(type, sen, from, category, name, note, first); generateDueRecurring() } }
    }) {
        Section {
            SegmentRow(listOf(TransactionType.EXPENSE, TransactionType.INCOME), type, { it.label }) { type = it }
            MoneyRow(amount) { amount = it }
            DateRow("First date", first, from = today) { first = it }
            RecordPicker("Account", book.accounts, account, { it.name }, null) { account = it }
            RecordPicker("Category", book.categories, category, { it.name }) { category = it }
        }
        Section("Details") { InputRow(name, "Name") { name = it }; InputRow(note, "Note (optional)") { note = it } }
    }
}
