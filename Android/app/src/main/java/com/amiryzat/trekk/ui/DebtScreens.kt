package com.amiryzat.trekk.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.*
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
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
import kotlin.math.abs

private fun Book.nameOf(accountId: String?) = account(accountId)?.name ?: "Unknown account"
private fun Book.profile(accountId: String) = this[Kinds.payLaterAccounts][accountId]
private val Book.payLater get() = accounts.filter { it.provider == Provider.PAYLATER }
/** Where payments for this plan, or for this provider's next bill, come from. */
private fun Book.payer(accountId: String, plan: String?) = this[Kinds.purchases][plan ?: ledger.lines.find { it.accountId == accountId && it.remainingSen > 0 }?.purchaseId]?.paidFromAccountId
    ?: (payable.find { it.provider != Provider.CREDIT_CARD } ?: payable.firstOrNull())?.id

/** The 90-day forecast from today's balances. */
fun Book.forecast(today: LocalDate, days: Int = 90) = CashForecast(today, CashForecast.cashBalanceSen(accounts, transactions),
    CashForecast.events(today, today.plusDays(days.toLong()), recurring, subscriptions, ledger), setting(MoneySetting.essential), setting(MoneySetting.buffer), days)

/** A month's bills, the same on Home and in Bills & Debt. */
fun Book.bills(month: YearMonth, today: LocalDate) = BillsOverview(month, today, subscriptions, transactions, purchases, ledger)
fun Book.repayments(today: LocalDate) = RepaymentLoad(ledger, recurring, transactions, setting(MoneySetting.repayment), today)

// MARK: Debt

/** One debt on the Debt page. Together they are the total owed. */
class OpenDebt(val key: String, val provider: PayLaterProvider?, val logo: String?, val title: String, val lender: String, val sen: Long, val next: PayLaterLine? = null,
    /** Paid instalments and all of them, when there is more than one. */ val paid: Pair<Int, Int>? = null, val open: (Ui) -> Unit)

/** The nearest payment first. */
fun Book.debts(): List<OpenDebt> {
    val plans = purchases.filter { profile(it.accountId)?.isRunningBalance != true && ledger.remainingSen(it.id) > 0 }.map { p ->
        val profile = profile(p.accountId)
        val next = ledger.nextLine(p.id)
        val lines = ledger.lines(p.id)
        OpenDebt(p.id, profile?.provider, p.logo ?: profile?.logo, p.title, nameOf(p.accountId), ledger.remainingSen(p.id), next, (ledger.paidCount(p.id) to lines.size).takeIf { lines.size > 1 }) { ui ->
            ui.push { if (p.isCharge && next != null) BillPage(BillId(p.accountId, YearMonth.from(next.due))) else PlanPage(p.id) }
        }
    }
    val lines = payLater.mapNotNull { a ->
        val profile = profile(a.id) ?: return@mapNotNull OpenDebt(a.id, null, null, a.name, "Finish setup", 0) { ui -> ui.push(form = true) { ProviderForm(a.id) } }
        val owed = ledger.outstandingSen(a.id)
        if (!profile.isRunningBalance || owed <= 0) null
        else OpenDebt(a.id, profile.provider, profile.logo, a.name, "Running balance", owed, ledger.lines.find { it.accountId == a.id && it.remainingSen > 0 }) { ui -> ui.push { ProviderPage(a.id) } }
    }
    return (plans + lines).sortedWith(compareBy({ it.next?.due ?: LocalDate.MAX }, { it.title }))
}

/** More are behind Show all. */
private const val visibleDebts = 5

/** The other half of [BillsPage]. */
@Composable
fun DebtHalf(switch: @Composable () -> Unit) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val ledger = book.ledger
    val today = Ledger.today()
    var showsAll by rememberSaveable { mutableStateOf(false) }
    var manual by remember { mutableStateOf(false) }
    val late = remember(book, today) { ledger.possibleLateCharges(book.payLaterAccounts, book.purchases, today) }
    val upcoming = remember(book, today) { ledger.upcoming(today) }
    val debts = remember(book) { book.debts() }

    Page("Bills & Debt", top = switch, actions = {
        MenuButton(R.drawable.ic_add, "Add loan or PayLater plan", listOf(MenuItem("Loan or instalment (BNPL)", R.drawable.ic_shopping_bag) { ui.push(form = true) { LoanForm() } },
            MenuItem("Postpaid plan (Grab PayLater, etc.)", R.drawable.ic_calendar_add_on) { ui.push(form = true) { LoanForm(running = true) } },
            MenuItem("PayLater account", R.drawable.ic_credit_card) { ui.push(form = true) { ProviderForm(null) } }))
    }) {
        if (book.payLater.isEmpty() && book.purchases.isEmpty()) return@Page emptyPage("No debts", R.drawable.ic_credit_card, 0.8f)
        item("overview") {
            Column(Modifier.card(22.dp).fillMaxWidth().padding(18.dp), Arrangement.spacedBy(16.dp)) {
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text("Total owed", Modifier.weight(1f), style = F.subhead, color = c.muted)
                        Row(Modifier.clip(CircleShape).clickable(role = Role.Button) { manual = true }.padding(8.dp, 6.dp), Arrangement.spacedBy(4.dp), Alignment.CenterVertically) {
                            Note("Tracked manually")
                            Icon(painterResource(R.drawable.ic_info), null, Modifier.size(16.dp), c.muted)
                        }
                    }
                    RollingText(Money.format(ledger.outstandingSen), F.largeTitle, c.text, least = 0.6f)
                    val credit = ledger.creditSen.values.sum()
                    if (credit > 0) Note("${Money.format(credit)} in credit", color = c.income)
                }
                if (ledger.outstandingSen > 0) Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    val (sure, guess) = ledger.dueWithin(30, today)
                    Figure("Next 30 days", Money.format(sure + guess), Modifier.weight(1f))
                    val overdue = ledger.bills.filter { it.status(today) == BillStatus.OVERDUE }.sumOf { it.remainingSen }
                    if (overdue > 0) Figure("Overdue", Money.format(overdue), Modifier.weight(1f), c.warning)
                    else ledger.nextBill?.let { Figure("Next payment", it.due.dayText, Modifier.weight(1f)) }
                }
            }
        }
        for ((bill, sen) in late) item("late ${bill.id}") {
            Row(Modifier.card(18.dp).padding(start = 14.dp, end = 8.dp, top = 8.dp, bottom = 8.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp)) {
                    Text("Possible late charge", style = F.subhead.semi, color = c.text)
                    Note("${book.nameOf(bill.id.accountId)} · up to ${Money.format(sen)}, not added")
                }
                Pill("Charged", "Add the late charge to this bill") { ui.write { confirmLateCharge(bill.id.accountId, bill.due, sen) } }
            }
        }
        if (upcoming.isNotEmpty()) {
            item("upcoming title") { Heading("Upcoming") { MoreLink("Full schedule") { ui.push { SchedulePage() } } } }
            item("upcoming") {
                // The rows of the Loans & BNPL card in Goals, with no button in them. The logos stand 14 from every edge (4 and the row's 10),
                // and the card's corner runs round theirs: 14 and a logo's 13.
                MovingRows(upcoming, { it.id }, Modifier.movingCard(27.dp).padding(horizontal = 14.dp, vertical = 4.dp), inset = 58.dp) { bill ->
                    val profile = book.profile(bill.id.accountId)
                    val lines = bill.lines.filter { it.remainingSen > 0 }
                    val single = lines.singleOrNull()?.takeIf { profile?.isRunningBalance != true }
                    val title = single?.item ?: book.nameOf(bill.id.accountId)
                    // Its page has the Record payment button; holding the row is the short way.
                    HoldRow(MenuItem("Record payment", R.drawable.ic_check_circle) { ui.push(form = true) { PaymentForm(bill.id.accountId, bill.remainingSen) } },
                        onClick = { ui.push { if (single != null && bill.lines.size == 1 && !single.isCharge) PlanPage(single.purchaseId) else BillPage(bill.id) } }) {
                        DueRow({ ProviderBadge(profile?.provider, single?.let { book[Kinds.purchases][it.purchaseId]?.logo } ?: profile?.logo, 46.dp) }, title,
                            // When it is due and what it holds, in one line. That it is an estimate stands on the plan's and the bill's page.
                            listOfNotNull(bill.due.dueText(today), "${lines.size}\u00a0instalments".takeIf { lines.size > 1 }, "${Money.format(bill.paidSen)} paid".takeIf { bill.paidSen > 0 && lines.size == 1 }).joinToString(" · "),
                            bill.status(today) == BillStatus.OVERDUE, Money.format(bill.remainingSen), oneLine = true)
                    }
                }
            }
        }
        if (debts.isNotEmpty()) {
            item("debts title") { Heading("Active debts") {
                if (debts.size > visibleDebts) Text(if (showsAll) "Show less" else "Show all ${debts.size}", Modifier.tucked().clip(CircleShape).clickable(role = Role.Button) { showsAll = !showsAll }.padding(8.dp, 6.dp), style = F.subhead.semi, color = c.apricot)
            } }
            items(if (showsAll) debts else debts.take(visibleDebts), { "debt ${it.key}" }) { DebtCard(it, today) }
        }
        if (ledger.outstandingSen > 0) {
            item("repayments title") { Heading("Monthly repayments") }
            item("repayments") {
                val load = book.repayments(today)
                Column(Modifier.card(22.dp).clickable(onClickLabel = "Monthly repayments", role = Role.Button) { ui.push { RepaymentsPage() } }.padding(18.dp), Arrangement.spacedBy(14.dp)) {
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        Figure("This month", Money.format(load.dueSen), Modifier.weight(1f))
                        ledger.lastDue()?.let { Figure("Debt-free by", it.show("MMM yyyy"), Modifier.weight(1f)) }
                        Icon(painterResource(R.drawable.ic_chevron_right), null, Modifier.size(18.dp), c.muted)
                    }
                    MonthBars(ledger.monthlyCommitments(today, 12).map { it.confirmedSen + it.estimatedSen })
                    if (load.budgetSen > 0) BudgetLine(load)
                }
            }
        }
        // Plans with nothing left, and providers without a plan, which would otherwise be out of reach.
        val done = book.purchases.filter { !it.isCharge && ledger.remainingSen(it.id) == 0L && book.profile(it.accountId)?.isRunningBalance != true }.sortedByDescending { it.purchasedAt }
        val idle = book.payLater.filter { a -> book.profile(a.id)?.let { p -> ledger.outstandingSen(a.id) <= 0 && (p.isRunningBalance || done.none { it.accountId == a.id }) } == true }
        if (done.isNotEmpty() || idle.isNotEmpty()) item("completed") {
            FoldCard(if (done.isEmpty()) "Nothing owed" else "Completed", "${done.size + idle.size}", Modifier.padding(top = 10.dp)) {
                Column {
                    for (p in done) DueRow({ ProviderBadge(book.profile(p.accountId)?.provider, p.logo ?: book.profile(p.accountId)?.logo) }, p.title, "${p.endTitle} · ${book.nameOf(p.accountId)}", false,
                        Money.format(p.totalRepaymentSen), Modifier.clickable { ui.push { PlanPage(p.id) } }, quiet = true)
                    for (a in idle) DueRow({ ProviderBadge(book.profile(a.id)?.provider, book.profile(a.id)?.logo) }, a.name, "Nothing owed", false, null, Modifier.clickable { ui.push { ProviderPage(a.id) } }, quiet = true)
                }
            }
        }
    }
    if (manual) Say("Tracked manually", "These are the amounts you entered. Trekk doesn't read balances from your providers, and recording a payment here doesn't move any money.") { manual = false }
}

/** An explanation the user asked for. */
@Composable
fun Say(title: String, text: String, close: () -> Unit) =
    AlertDialog(close, { TextButton(close) { Text("OK", color = c.amber) } }, containerColor = c.card, title = { Text(title, style = F.title3) }, text = { Text(text, style = F.subhead, color = c.muted) })

@Composable
private fun Figure(title: String, value: String, modifier: Modifier, color: Color = c.text) = Column(modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(3.dp)) {
    Note(title); RollingText(value, F.headline, color)
}

@Composable
private fun DebtCard(debt: OpenDebt, today: LocalDate) {
    val ui = LocalUi.current
    val stacked = LocalDensity.current.fontScale >= 1.5f
    val next = debt.next
    val overdue = next?.status(today) == LineStatus.OVERDUE
    Column(Modifier.card(20.dp).clickable { debt.open(ui) }.padding(16.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp)) {
        val amount = @Composable { if (debt.sen > 0) Column(horizontalAlignment = if (stacked) Alignment.Start else Alignment.End, verticalArrangement = Arrangement.spacedBy(3.dp)) { RollingText(Money.format(debt.sen), F.headline, c.text, maxLines = 1); Note("remaining") } }
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            ProviderBadge(debt.provider, debt.logo, 44.dp)
            Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp)) {
                Text(debt.title, style = F.headline, color = c.text, maxLines = 2, overflow = TextOverflow.Ellipsis)
                if (debt.lender != debt.title) Text(debt.lender, style = F.caption, color = c.muted, maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (stacked) amount()
            }
            if (!stacked) amount()
        }
        debt.paid?.let { (paid, of) -> Track(paid.toFloat() / of, c.controlAccent) }
        if (next != null) {
            val due = @Composable { modifier: Modifier -> DueText(if (overdue || debt.paid == null) next.due.dueText(today) else "${Money.format(next.amountSen)}/month", overdue, modifier) }
            val count = @Composable { debt.paid?.let { (paid, of) -> RollingText("$paid of $of paid", F.caption, c.muted) } ?: Unit }
            if (stacked) Column { due(Modifier); count() } else Row { due(Modifier.weight(1f)); count() }
        }
    }
}

// MARK: A bill

/** Payments for a provider's plans, and transfers into it from old builds. */
private fun Book.payments(accountId: String): List<Transaction> {
    val plans = purchases.filter { it.accountId == accountId }.map { it.id }.toSet()
    return confirmed.filter { it.payLaterPurchaseId in plans || it.planParts.any { part -> part.purchaseId in plans } || (it.type == TransactionType.TRANSFER && it.destinationId == accountId) }
}

@Composable
private fun PaymentsCard(title: String, rows: List<Transaction>, plan: String? = null) = FoldCard(title, "${rows.size}") {
    if (rows.isEmpty()) Text("No payments recorded", Modifier.padding(vertical = 8.dp), style = F.subhead, color = c.muted)
    else MovingRows(rows, { it.id }) { TransactionRow(it, showDate = true, remove = "Reverse payment", inside = 16.dp, of = plan) }
}

/** One instalment in a schedule or a bill: what it is, when it is due and how it stands. */
@Composable
fun ScheduleRow(title: String, line: PayLaterLine, badge: (@Composable () -> Unit)? = null, onClick: (() -> Unit)? = null) {
    val status = line.status(Ledger.today())
    DueRow(badge, title, listOfNotNull("${line.number} of ${line.count}".takeIf { line.count > 1 && !title.startsWith("Instalment") }, line.due.show("d MMM yyyy"), status.title.takeIf { status != LineStatus.UPCOMING && line.remainingSen > 0 },
        "${Money.format(line.paidSen)} paid".takeIf { line.remainingSen > 0 && line.paidSen > 0 }, "Estimate".takeIf { line.isEstimate && line.remainingSen > 0 }).joinToString(" · "),
        status == LineStatus.OVERDUE, Money.format(if (line.remainingSen > 0) line.remainingSen else line.amountSen), if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier, quiet = line.remainingSen == 0L,
        paid = status.title.takeIf { line.remainingSen == 0L })
}

@Composable
fun BillPage(id: BillId) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val today = Ledger.today()
    val bill = book.ledger.bills.find { it.id == id }
    Page("${book.nameOf(id.accountId)} · ${id.month.show("MMM yyyy")}", bottom = if (bill != null && bill.remainingSen > 0) ({ BigButton("Record payment") { ui.push(form = true) { PaymentForm(id.accountId, bill.remainingSen) } } }) else null) {
        if (bill == null) return@Page emptyPage("Bill not found", R.drawable.ic_calendar_today)
        item {
            Column(Modifier.card(22.dp).fillMaxWidth().padding(18.dp), Arrangement.spacedBy(6.dp)) {
                if (bill.remainingSen > 0) DueText(bill.due.dueText(today), bill.status(today) == BillStatus.OVERDUE)
                RollingText(if (bill.remainingSen > 0) Money.format(bill.remainingSen) else "Paid", F.largeTitle, c.text, least = 0.6f)
                RollingText("${Money.format(bill.paidSen)} paid of ${Money.format(bill.totalSen)}", F.subhead, c.muted)
            }
        }
        item { Heading("In this bill") }
        item { Rows(Modifier.card(20.dp).padding(horizontal = 14.dp), inset = 0.dp) { for (line in bill.lines) key(line.key) { ScheduleRow(line.item, line, onClick = { ui.push { PlanPage(line.purchaseId) } }, badge = {
            val purchase = book[Kinds.purchases][line.purchaseId]
            val profile = book.profile(line.accountId)
            ProviderBadge(profile?.provider, purchase?.logo ?: profile?.logo)
        }) } } }
        item { PaymentsCard("Payments to ${book.nameOf(id.accountId)}", book.payments(id.accountId)) }
    }
}

// MARK: A plan

@Composable
private fun PlanTitle(provider: PayLaterProvider?, logo: String?, title: String, subtitle: String) = Row(Modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
    ProviderBadge(provider, logo, 34.dp)
    // A name too long for one line takes two, in the lender's place.
    var wraps by remember(title) { mutableStateOf(false) }
    Column {
        Text(title, style = if (wraps) F.subhead.semi else F.headline, color = c.text, maxLines = if (wraps) 2 else 1, overflow = TextOverflow.Ellipsis,
            onTextLayout = { if (!wraps && it.hasVisualOverflow) wraps = true })
        if (!wraps && subtitle != title) Note(subtitle)
    }
}

/** Where the total comes from, so an estimate is never taken for the lender's figure. */
internal fun methodNote(p: Purchase) = when (p.method) {
    AmountMethod.EXACT_SCHEDULE -> "Instalments you entered"
    AmountMethod.CONFIRMED_TOTAL -> "Total you entered, split equally"
    AmountMethod.ESTIMATE -> if (p.chargeMode == ChargeMode.NONE) "No charges" else "Estimate at " + (p.monthlyRateBasisPoints?.let { "${Money.plain(it.toLong())}% a ${if (p.chargeMode == ChargeMode.PER_MONTH) "month" else "year"}" } ?: "your own rate") +
        (p.taxBasisPoints?.takeIf { it > 0 }?.let { " plus ${Money.plain(it.toLong())}% tax on the fee" } ?: "")
}

/** One debt: what is left and what comes next. Its schedule, payments and figures unfold. */
@Composable
fun PlanPage(id: String, showsSchedule: Boolean = false) {
    val ui = LocalUi.current
    val screen = LocalScreen.current
    val book = LocalBook.current
    var today by remember { mutableStateOf(Ledger.today()) }
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    DisposableEffect(lifecycle) {
        val observer = LifecycleEventObserver { _, event -> if (event == Lifecycle.Event.ON_RESUME) today = Ledger.today() }
        lifecycle.addObserver(observer)
        onDispose { lifecycle.removeObserver(observer) }
    }
    LaunchedEffect(today) {
        val nextDay = today.plusDays(1).startMs
        delay(maxOf(1L, nextDay - System.currentTimeMillis()))
        today = Ledger.today()
    }
    var deleting by remember { mutableStateOf(false) }
    val found = book[Kinds.purchases][id]
    LaunchedEffect(found == null) { if (found == null) ui.close(screen) }
    val p = lastKnown(found) ?: return
    val ledger = book.ledger
    val profile = book.profile(p.accountId)
    val running = profile?.isRunningBalance == true
    val lines = ledger.lines(id)
    val paid = ledger.paidCount(id)
    val left = ledger.remainingSen(id)
    val dues = p.effectiveInstalments
    val next = ledger.nextLine(id)
    val adjust = { kind: AdjustmentKind -> ui.push(form = true) { AdjustmentForm(p, kind) } }

    Page(p.title, { PlanTitle(profile?.provider, p.logo ?: profile?.logo, p.title, book.nameOf(p.accountId)) }, {
        MenuButton(R.drawable.ic_more_vert, "Manage plan", listOfNotNull(
            MenuItem(if (running) "Edit bill" else "Edit plan", R.drawable.ic_edit_square) { ui.push(form = true) { if (running) StatementForm(p.accountId, p) else LoanForm(p) } }.takeIf { !p.isCharge && (!running || p.schedule.size == 1) },
            MenuItem("Settle in full", R.drawable.ic_verified) { ui.push(form = true) { SettleForm(p) } }.takeIf { !p.isCharge && left > 0 },
            MenuItem("Cancel plan", R.drawable.ic_cancel) { adjust(AdjustmentKind.CANCELLATION) }.takeIf { !p.isCharge && left > 0 },
            MenuItem("Refund", R.drawable.ic_undo) { adjust(AdjustmentKind.REFUND) }.takeIf { !p.isCharge },
            MenuItem("Fee correction", R.drawable.ic_exposure) { adjust(AdjustmentKind.FEE_CORRECTION) }.takeIf { !p.isCharge },
            MenuItem("All plans with ${book.nameOf(p.accountId)}", R.drawable.ic_list) { ui.push { ProviderPage(p.accountId) } },
            MenuItem("Provider settings", R.drawable.ic_tune) { ui.push(form = true) { ProviderForm(p.accountId) } }.takeIf { profile != null },
            MenuItem("Delete plan", R.drawable.ic_delete, color = c.error) { deleting = true }))
    }, if (left > 0) ({ BigButton("Record payment") { ui.push(form = true) { PaymentForm(p.accountId, next?.remainingSen, p) } } }) else null) {
        item("hero") {
            Column(Modifier.card(22.dp).fillMaxWidth().padding(18.dp), Arrangement.spacedBy(12.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) { Text("Remaining", Modifier.weight(1f), style = F.subhead, color = c.muted); if (p.isEstimate && left > 0) KindTag(AmountKind.ESTIMATE) }
                RollingText(if (left > 0) Money.format(left) else p.endTitle, F.largeTitle, c.text, least = 0.6f)
                if (lines.size > 1) { Track(paid.toFloat() / lines.size, c.controlAccent); RollingText("$paid of ${lines.size} paid", F.subhead, c.muted) }
            }
        }
        item("facts") {
            BoxWithConstraints(Modifier.card(20.dp).fillMaxWidth().padding(18.dp)) {
                val stacked = maxWidth / LocalDensity.current.fontScale < 270.dp
                val payer = book.account(p.paidFromAccountId)
                val last = if (lines.size > 1) ledger.lastDue(id) else null
                @Composable fun metric(label: String, value: String, modifier: Modifier = Modifier, primary: Boolean = false, detail: String? = null, detailColor: Color = c.muted) {
                    Column(modifier, Arrangement.spacedBy(4.dp)) {
                        Text(label, style = F.caption, color = c.muted)
                        Text(value, style = if (primary) F.headline.semi else F.subhead.semi, color = c.text)
                        if (detail != null) Text(detail, style = F.caption, color = detailColor)
                    }
                }
                @Composable fun pair(first: @Composable (Modifier) -> Unit, second: @Composable (Modifier) -> Unit) {
                    if (stacked) Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                        first(Modifier.fillMaxWidth()); second(Modifier.fillMaxWidth())
                    } else Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                        first(Modifier.weight(1f)); second(Modifier.weight(1f))
                    }
                }
                Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(14.dp)) {
                    if (next != null) {
                        val late = next.status(today) == LineStatus.OVERDUE
                        val days = java.time.temporal.ChronoUnit.DAYS.between(today, next.due)
                        pair(
                            { modifier -> metric("Next payment", Money.format(next.remainingSen), modifier, primary = true,
                                detail = if (next.count > 1) "Instalment ${next.number} of ${next.count}" else null) },
                            { modifier -> metric("Due date", next.due.show("d MMM yyyy"), modifier, primary = true,
                                detail = if (days > 7) "Upcoming" else next.due.dueText(today), detailColor = if (late) c.warning else c.muted) }
                        )
                    } else {
                        Text(if (left > 0) "No upcoming payment" else p.endTitle, style = F.subhead.semi, color = c.muted)
                    }
                    HorizontalDivider(thickness = 0.5.dp, color = c.divider)
                    pair(
                        { modifier -> metric("Paid so far", Money.format(ledger.paidSen(id)), modifier) },
                        { modifier -> metric("Total repayment", Money.format(p.totalRepaymentSen), modifier) }
                    )
                    @Composable fun account(modifier: Modifier) {
                        Column(modifier, Arrangement.spacedBy(4.dp)) {
                            Text("Paid from", style = F.caption, color = c.muted)
                            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                                payer?.let { CardLogo(it.style, 24.dp, c.badge, c.text) }
                                Text(payer?.name ?: if (p.paidFromAccountId == null) "None" else "Unknown account", style = F.subhead.semi, color = c.text)
                            }
                        }
                    }
                    if (last != null) pair(
                        { modifier -> metric("Final unpaid", last.show("MMM yyyy"), modifier) },
                        { modifier -> account(modifier) }
                    ) else account(Modifier.fillMaxWidth())
                }
            }
        }
        if (dues.size > 1) item("schedule") {
            FoldCard("Schedule", "${dues.size}", opensByItself = showsSchedule) {
                Rows(inset = 0.dp) {
                    for (due in dues) key(due.number) {
                        val line = lines.find { it.number == due.number }
                        if (line != null && due.amountSen > 0) ScheduleRow("Instalment ${due.number}", line)
                        else DueRow(null, "Instalment ${due.number}", "${due.due.show("d MMM yyyy")} · ${p.emptyInstalmentTitle}", false, null, quiet = true)
                    }
                }
            }
        }
        item("payments") { PaymentsCard("Payments", book.confirmed.filter { it.pays(id) }, id) }
        if (p.adjustments.isNotEmpty()) item("changes") {
            FoldCard("Changes", "${p.adjustments.size}") {
                MovingRows(p.adjustments.sortedByDescending { it.at }, { it.id }, inset = 0.dp) { a ->
                    SwipeDelete(a.kind.title, { ui.write("Couldn't update") { deleteAdjustment(id, a.id) } }, 16.dp, "Undo", R.drawable.ic_undo) {
                        DueRow(null, a.kind.title, listOfNotNull(Ledger.day(a.at).show("d MMM yyyy"), a.note).joinToString(" · "), false, (if (a.totalDeltaSen > 0) "+" else "") + Money.format(a.totalDeltaSen))
                    }
                }
            }
        }

    }
    if (deleting) Ask("Delete ${p.title}?", "Its payments stay in Transactions.", "Delete", close = { deleting = false }) { ui.write("Couldn't update") { deletePurchase(id) } }
}

/** One provider: what is due, each plan in that bill, and the payment button. */
@Composable
fun ProviderPage(id: String) {
    val ui = LocalUi.current
    val screen = LocalScreen.current
    val book = LocalBook.current
    val ledger = book.ledger
    val today = Ledger.today()
    val now = YearMonth.from(today)
    LaunchedEffect(book.account(id) == null) { if (book.account(id) == null) ui.close(screen) }
    val account = lastKnown(book.account(id)) ?: return
    val profile = book.profile(id)
    val running = profile?.isRunningBalance == true
    val open = ledger.bills.filter { it.id.accountId == id && it.remainingSen > 0 }
    // An overdue bill comes before this month's.
    val bill = open.firstOrNull()
    val plans = book.purchases.filter { it.accountId == id && !it.isCharge }
    val others = plans.filter { p -> bill?.lines?.none { it.purchaseId == p.id } ?: true }.sortedByDescending { it.purchasedAt }
    val addBill = { ui.push(form = true) { StatementForm(id) } }

    Page(account.name, { PlanTitle(profile?.provider, profile?.logo, account.name, if (running) "Running balance" else plural(plans.count { ledger.remainingSen(it.id) > 0 }, "plan")) }, {
        MenuButton(R.drawable.ic_more_vert, "More options", listOf(if (running) MenuItem("Add this month's bill", R.drawable.ic_add, action = addBill) else MenuItem("Add plan", R.drawable.ic_shopping_bag) { ui.push(form = true) { LoanForm(accountId = id) } },
            MenuItem("Provider settings", R.drawable.ic_tune) { ui.push(form = true) { ProviderForm(id) } }))
    }, when {
        bill != null -> ({ BigButton("Record payment") { ui.push(form = true) { PaymentForm(id, bill.remainingSen) } } })
        running -> ({ BigButton("Add this month's bill", onClick = addBill) })
        else -> null
    }) {
        item {
            Column(Modifier.card(22.dp).fillMaxWidth().padding(18.dp), Arrangement.spacedBy(6.dp)) {
                val owed = ledger.outstandingSen(id)
                if (bill != null) DueText(bill.due.dueText(today), bill.status(today) == BillStatus.OVERDUE)
                RollingText(bill?.let { Money.format(it.remainingSen) } ?: "Nothing due", F.largeTitle, c.text, least = 0.6f)
                if (owed > 0 && owed != bill?.remainingSen) RollingText("${Money.format(owed)} owed in total", F.subhead, c.muted)
            }
        }
        if (bill != null) {
            item { Heading(if (bill.month > now) "Next bill" else "This bill") }
            item { Rows(Modifier.card(20.dp).padding(horizontal = 14.dp), inset = 0.dp) { for (line in bill.lines) key(line.key) { ScheduleRow(line.item, line, badge = {
                val purchase = book[Kinds.purchases][line.purchaseId]
                val profile = book.profile(line.accountId)
                ProviderBadge(profile?.provider, purchase?.logo ?: profile?.logo)
            }) { ui.push { PlanPage(line.purchaseId) } } } } }
        }
        for ((title, some) in listOf("Other plans" to others.filter { ledger.remainingSen(it.id) > 0 }, "Completed" to others.filter { ledger.remainingSen(it.id) <= 0 })) if (some.isNotEmpty()) {
            item(title) { Heading(title) }
            item("$title rows") {
                Rows(Modifier.card(20.dp).padding(horizontal = 14.dp), inset = 0.dp) {
                    for (p in some) key(p.id) {
                        val left = ledger.remainingSen(p.id)
                        DueRow(null, p.title, if (left > 0) "${ledger.paidCount(p.id)} of ${ledger.lines(p.id).size} paid" else p.endTitle, false, Money.format(if (left > 0) left else p.totalRepaymentSen),
                            Modifier.clickable { ui.push { PlanPage(p.id) } }, quiet = left <= 0)
                    }
                }
            }
        }
    }
}

// MARK: The months ahead

/** The next twelve months as small bars. */
@Composable
private fun MonthBars(sen: List<Long>) {
    val current = if (c.dark) c.controlAccent else c.amber
    val future = if (c.dark && !c.strong) c.controlAccent.copy(alpha = 0.5f) else c.controlAccent
    val none = c.muted.copy(alpha = 0.3f)
    Spacer(Modifier.fillMaxWidth().height(44.dp).drawBehind {
        val top = maxOf(sen.max(), 1)
        val step = size.width / sen.size
        sen.forEachIndexed { i, amount ->
            val height = maxOf(3.dp.toPx(), size.height * maxOf(amount, 0) / top)
            drawRoundRect(if (amount == 0L) none else if (i == 0) current else future, Offset(step * (i + 0.2f), size.height - height), Size(step * 0.6f, height), CornerRadius(3.dp.toPx()))
        }
    })
}

/** How this month's instalments stand against the repayment budget. */
@Composable
private fun BudgetLine(load: RepaymentLoad) = Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
    val over = load.budgetLeftSen < 0
    Track(load.dueSen.toFloat() / maxOf(load.budgetSen, 1), if (over) c.budgetOver else c.budgetWithin)
    DueText("${Money.format(abs(load.budgetLeftSen))} ${if (over) "over your" else "left of your"} ${Money.format(load.budgetSen)} budget", over)
}

/** What the repayments mean for the months ahead: the chart, the coming weeks, the budget, the share of income and the cash forecast. */
@Composable
private fun RepaymentsPage() {
    val ui = LocalUi.current
    val book = LocalBook.current
    val ledger = book.ledger
    val today = Ledger.today()
    var explaining by remember { mutableStateOf(false) }
    val load = remember(book, today) { book.repayments(today) }
    val forecast = remember(book, today) { book.forecast(today) }
    val last = ledger.lastDue()
    // Up to the last instalment, at least half a year and at most two.
    val months = remember(book, today) {
        ledger.monthlyCommitments(today, last?.let { YearMonth.from(today).until(YearMonth.from(it), java.time.temporal.ChronoUnit.MONTHS).toInt() + 1 }?.coerceIn(6, 24) ?: 6).map { DailySpend(it.month.atDay(1), it.confirmedSen + it.estimatedSen) }
    }
    Page("Repayments") {
        item("chart") {
            val spoken = months.joinToString { "${it.day.show("MMMM yyyy")} ${Money.format(it.amountSen)}" }
            Bars("Monthly repayments", spoken, months, true, c.controlAccent) { Money.format(months[it].amountSen) }
        }
        item("soon") {
            Column(Modifier.card(22.dp).padding(18.dp), Arrangement.spacedBy(14.dp)) {
                for (days in listOf(7, 30, 90)) {
                    val (sure, guess) = ledger.dueWithin(days, today)
                    FigureRow("Next $days days", Money.format(sure + guess), if (guess > 0) "${Money.format(guess)} of it estimated" else null)
                }
                if (last != null) FigureRow("Debt-free by", last.show("MMM yyyy"))
                Box(Modifier.offset(x = (-8).dp)) { MoreLink("Full schedule") { ui.push { SchedulePage() } } }
            }
        }
        item("budget") {
            Card("Repayment budget", if (load.budgetSen > 0) "Edit" else "Set", { ui.push(form = true) { RepaymentForm() } }) {
                if (load.budgetSen > 0) { FigureRow("This month", Money.format(load.dueSen)); BudgetLine(load) }
            }
        }
        item("ratio") {
            Card("Debt service ratio", "About", { explaining = true }) {
                FigureRow("Instalments of income", load.ratio?.let { "$it%" } ?: "No income yet", if (load.ratio == null) null else "${Money.format(load.dueSen)} of ${Money.format(load.incomeSen)} a month",
                    if (load.ratio == null) c.muted else c.text)
            }
        }
        item("cash") {
            val trouble = forecast.shortfalls.firstOrNull()?.let { "Below zero from ${it.dayText}" } ?: forecast.bufferBreaches.firstOrNull()?.let { "Below your ${Money.format(forecast.bufferSen)} buffer from ${it.dayText}" }
            Card("Cash forecast", "Edit", { ui.push(form = true) { CashForm() } }) {
                val lowest = forecast.lowest
                if (lowest == null || book.accounts.none { it.provider != Provider.PAYLATER && it.provider != Provider.CREDIT_CARD }) Text("No bank or cash account", style = F.subhead, color = c.muted)
                else {
                    FigureRow("Lowest in 90 days", Money.format(lowest.balanceSen), lowest.date.dayText, if (trouble == null) c.text else c.warning)
                    if (trouble != null) DueText(trouble, true)
                    if (!forecast.assumesIncome) Note("No expected income")
                }
            }
        }
    }
    if (explaining) Say("Debt service ratio", if (load.incomeSen > 0) "This month's instalments as a share of your monthly income. Income comes from More → Recurring, or from last month when none is set up."
        else "Add your salary in More → Recurring, or record income, to compare your instalments with what you earn.") { explaining = false }
}

@Composable
private fun Card(title: String, action: String, onClick: () -> Unit, content: @Composable ColumnScope.() -> Unit) = Column(Modifier.card(22.dp).fillMaxWidth().padding(18.dp, 12.dp), Arrangement.spacedBy(8.dp)) {
    Row(verticalAlignment = Alignment.CenterVertically) { Text(title, Modifier.weight(1f).semantics { heading() }, style = F.headline, color = c.text); Pill(action, "$action, $title", onClick) }
    content()
}

private enum class Order(val title: String) { MONTH("Month"), PROVIDER("Provider") }

/** More are behind Show all. */
private const val visibleGroups = 6

/** Every instalment, folded by month or by provider. The next month is open, and so is one with something overdue. What is paid comes last. */
@Composable
private fun SchedulePage() {
    val ui = LocalUi.current
    val book = LocalBook.current
    val today = Ledger.today()
    var chosen by rememberSaveable { mutableStateOf(Order.MONTH) }
    var showsAll by rememberSaveable { mutableStateOf(false) }
    val lines = remember(book) { book.ledger.lines.sortedWith(compareBy({ it.due }, { it.item })) }
    // With one plan both orders would say the same.
    val hasChoice = remember(lines) { lines.filter { it.remainingSen > 0 && !it.isCharge }.distinctBy { it.purchaseId }.size > 1 }
    val order = if (hasChoice) chosen else Order.MONTH
    fun group(line: PayLaterLine): Any = when (order) { Order.MONTH -> YearMonth.from(line.due); Order.PROVIDER -> line.accountId }
    val open = remember(lines, order) { lines.filter { it.remainingSen > 0 }.groupBy(::group).toList() }
    // In the same order as the open ones, so a provider's stay together.
    val paid = remember(lines, order) { lines.filter { it.remainingSen == 0L }.groupBy(::group).values.flatten() }
    Page("Schedule", moves = false, top = if (hasChoice) ({ Segments(Order.entries, order, { it.title }) { chosen = it } }) else null) {
        if (lines.isEmpty()) return@Page emptyPage("No instalments", R.drawable.ic_calendar_today)
        for ((i, group) in open.take(visibleGroups).withIndex()) {
            item("$order ${group.first}") { ScheduleGroup(group, order, i == 0, today) }
        }
        if (open.size > visibleGroups) item("all") {
            Column {
                Folds(showsAll, fades = false) {
                    Column(Modifier.padding(bottom = 10.dp), Arrangement.spacedBy(10.dp)) {
                        for (group in open.drop(visibleGroups)) key(order, group.first) {
                            ScheduleGroup(group, order, first = false, today)
                        }
                    }
                }
                Text(if (showsAll) "Show less" else "Show all ${open.size}",
                    Modifier.fillMaxWidth().clip(CircleShape).clickable(role = Role.Button) { showsAll = !showsAll }.padding(12.dp),
                    style = F.subhead.semi, color = c.apricot, textAlign = TextAlign.Center)
            }
        }
        if (paid.isNotEmpty()) item("paid") {
            FoldCard("Paid", "${paid.size}", Modifier.padding(top = 10.dp), foldsInPlace = true) {
                ScheduleRows(paid, order, paid = true, today)
            }
        }
    }
}

@Composable
private fun ScheduleGroup(group: Pair<Any, List<PayLaterLine>>, order: Order, first: Boolean, today: LocalDate) {
    val book = LocalBook.current
    val (key, lines) = group
    FoldCard(if (order == Order.MONTH) (key as YearMonth).show("MMM yyyy") else book.nameOf(key as String),
        Money.format(lines.sumOf { it.remainingSen }),
        opensByItself = order == Order.MONTH && (first || lines.any { it.status(today) == LineStatus.OVERDUE }),
        foldsInPlace = true) { ScheduleRows(lines, order, paid = false, today) }
}

@Composable
private fun ScheduleRows(lines: List<PayLaterLine>, order: Order, paid: Boolean, today: LocalDate) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val byPlan = remember(lines, order, paid) {
        if (paid || order == Order.PROVIDER) lines.filterNot { it.isCharge }.groupBy { it.purchaseId } else emptyMap()
    }
    val visible = remember(lines, byPlan) { lines.filter { it.isCharge || byPlan[it.purchaseId]?.firstOrNull()?.key == it.key || it.purchaseId !in byPlan } }
    Rows(inset = 52.dp) {
        for (line in visible) key(line.key) {
            val profile = book.profile(line.accountId)
            val logo = book[Kinds.purchases][line.purchaseId]?.logo ?: profile?.logo
            val badge = @Composable { ProviderBadge(profile?.provider, logo) }
            val parts = byPlan[line.purchaseId].takeUnless { line.isCharge }
            if (parts == null) {
                ScheduleRow(line.item, line, badge) {
                    ui.push { if (line.isCharge) BillPage(BillId(line.accountId, YearMonth.from(line.due))) else PlanPage(line.purchaseId) }
                }
            } else {
                val status = line.status(today)
                val count = if (paid) "${parts.size} of ${line.count}" else plural(parts.size, "instalment")
                val next = when (status) {
                    LineStatus.OVERDUE -> "Overdue since ${line.due.show("d MMM yyyy")}"
                    LineStatus.DUE_TODAY -> "Due today"
                    else -> "Next ${line.due.show("d MMM yyyy")}"
                }
                val sen = parts.sumOf { if (paid) it.amountSen else it.remainingSen }
                val progress = when {
                    !paid -> count
                    order == Order.PROVIDER -> "$count · ${book.nameOf(line.accountId)}"
                    else -> "$count · ${parts.last().due.show("d MMM yyyy")}"
                }
                DueRow(badge, line.item, progress,
                    !paid && status == LineStatus.OVERDUE, Money.format(sen),
                    Modifier.clickable(role = Role.Button) { ui.push { PlanPage(line.purchaseId, showsSchedule = true) } },
                    quiet = paid, paid = if (paid) "Paid" else null, detail = next.takeUnless { paid }, compactStatus = paid)
            }
        }
    }
}

// MARK: Forms

@Composable
private fun ProviderForm(id: String?) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val old = remember { id?.let { book.profile(it) } }
    val draft = rememberDraft("provider", id, old)
    var provider by draft.keep("provider") { old?.provider ?: PayLaterProvider.SPAYLATER }
    var name by draft.keep("name") { book.account(id)?.name ?: provider.title }
    var cycle by draft.keep("cycle") { if (old?.billingDay == 21) 21 to 1 else 1 to 10 }
    var next by draft.keep("next") { PayLaterMath.nextDueDate(Ledger.today(), old?.dueDay ?: 10) }
    var limit by draft.keep("limit") { moneyText(old?.creditLimitSen) }
    var available by draft.keep("available") { moneyText(old?.availableLimitSen) }
    var remind by draft.keep("remind") { old?.remindersOn ?: true }
    var days by draft.keep("days") { old?.reminderDaysBefore ?: 3 }
    var deleting by remember { mutableStateOf(false) }
    val tiktok = provider == PayLaterProvider.TIKTOK
    val asking = rememberAsking()
    FormPage(if (id == null) "New provider" else "Provider settings", onSave = {
        val most = optionalSen(limit)
        val left = optionalSen(available)
        val unnamed = NameRules.problem(name)
        if (unnamed != null) asking.ask(Spot.NAME, unnamed)
        else if (most == null || left == null) asking.ask(if (most == null) Spot.LIMIT else Spot.AVAILABLE, "Limits must be amounts like 1500.00.")
        else {
            // Outside TikTok's published cycles the due date is all Trekk needs. Bill day = due day means "not set".
            val settings = PayLaterAccount(id.orEmpty(), provider, most.takeIf { limit.isNotBlank() }, left.takeIf { available.isNotBlank() }, null, if (tiktok) cycle.first else next.dayOfMonth, if (tiktok) cycle.second else next.dayOfMonth,
                remind, days, old?.isRunningBalance ?: false, old?.logo)
            ui.save { if (id == null) createPayLaterAccount(name, settings) else updatePayLaterAccount(name, settings) }
        }
    }) {
        Section("Provider", provider.summary) {
            Chips(PayLaterProvider.entries, provider, { it.title }) { if (name.isEmpty() || name == provider.title) name = it.title; provider = it }
            Asked(asking, Spot.NAME, name) { InputRow(name, "Account name") { name = it } }
        }
        Section("Due date", if (tiktok) "TikTok PayLater publishes these two cycles. You pick one when you activate it." else "Pick the next due date shown in your PayLater app. Trekk repeats it every month; short months use their last day.") {
            if (tiktok) Chips(PayLaterProvider.TIKTOK.publishedCycles, cycle, { "Bill ${ordinalDay(it.first)} · due ${ordinalDay(it.second)}" }) { cycle = it } else DateRow("Next payment due", next) { next = it }
        }
        Section("Limits", "Entered by you, not read from ${if (provider == PayLaterProvider.CUSTOM) "the provider" else provider.title}." + (old?.limitsUpdatedAt?.let { " Last updated ${stamp(it)}." } ?: "") + " An available limit is not money you can afford to spend.") {
            Asked(asking, Spot.LIMIT, limit) { LabelRow("Credit limit") { MoneyInput(limit, hint = "Optional", label = "Credit limit") { limit = it } } }
            Asked(asking, Spot.AVAILABLE, available) { LabelRow("Available limit") { MoneyInput(available, hint = "Optional", label = "Available limit") { available = it } } }
        }
        Section("Reminders") {
            SwitchRow("Remind me before bills are due", remind) { remind = it }
            if (remind) Picker("Remind me", (listOf(0, 1, 2, 3, 5, 7) + days).distinct().sorted(), days, { if (it == 0) "On the due date" else "${plural(it, "day")} before" }) { days = it }
        }
        if (remind) NotifyHint()
        if (id != null) Section { ActionRow("Delete", c.error, center = true) { deleting = true } }
    }
    if (deleting && id != null) Ask("Delete $name?", "Purchases and payments must be deleted first.", "Delete", close = { deleting = false }) { ui.save("Couldn't delete") { deleteAccount(id) } }
}
private fun ordinalDay(day: Int) = "$day" + when (day) { 1, 21 -> "st"; else -> "th" }

/** Reminders can't show until Android's notification permission is on. */
@Composable
fun NotifyHint() {
    if (android.os.Build.VERSION.SDK_INT < 33) return
    val context = androidx.compose.ui.platform.LocalContext.current
    var on by remember { mutableStateOf(context.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) == android.content.pm.PackageManager.PERMISSION_GRANTED) }
    val ask = androidx.activity.compose.rememberLauncherForActivityResult(androidx.activity.result.contract.ActivityResultContracts.RequestPermission()) { on = it }
    if (!on) Section(footer = "Reminders arrive at about 9 am on the day you chose.") { ActionRow("Allow Trekk to send notifications", icon = R.drawable.ic_notifications) { ask.launch(android.Manifest.permission.POST_NOTIFICATIONS) } }
}

@Composable
private fun PaymentForm(accountId: String, suggested: Long?, /** Only this plan is paid. Without it the provider's oldest instalments are. */ plan: Purchase? = null) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val draft = rememberDraft("loanPayment", plan?.id ?: accountId, listOf(suggested))
    var account by draft.keep("account") { accountId }
    var payer by draft.keep("payer") { book.payer(accountId, plan?.id) }
    var amount by draft.keep("amount") { moneyText(suggested) }
    var at by draft.keep("at") { System.currentTimeMillis() }
    var note by draft.keep("note") { "" }
    val sen = Money.parse(amount)
    val asking = rememberAsking()
    FormPage("Record payment", onSave = {
        val from = payer
        when { sen == null -> asking.ask(Spot.AMOUNT, Money.problem(amount)); from == null -> asking.ask(Spot.ACCOUNT, "Choose the account the payment came from."); else -> ui.save { recordPayment(account, from, sen, at, note, plan?.id) } }
    }) {
        Section {
            val owed = if (plan != null) book.ledger.remainingSen(plan.id) else book.ledger.outstandingSen(account)
            Asked(asking, Spot.AMOUNT, amount) { MoneyRow(amount, large = true) { amount = it } }
            if (plan != null) ValueRow("Plan", plan.title) else AccountPicker("PayLater account", book.payLater, account) { if (it != null) account = it }
            ValueRow("Remaining", Money.format(owed))
            if (sen != null && sen > owed) FormText("${Money.format(sen - owed)} more than is left", c.financialHighlight, F.caption)
        }
        Section(footer = "Records an expense in Trekk. No money is moved.") {
            Asked(asking, Spot.ACCOUNT, payer) { AccountPicker("Paid from", book.payable, payer) { payer = it } }
            MomentRow("Paid on", at) { at = it }
            InputRow(note, "Note (optional)") { note = it }
        }
    }
}

@Composable
private fun AdjustmentForm(p: Purchase, kind: AdjustmentKind) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val cancel = kind == AdjustmentKind.CANCELLATION
    val fix = kind == AdjustmentKind.FEE_CORRECTION
    var principal by remember { mutableStateOf(if (cancel) moneyText(maxOf(p.financedSen + p.adjustments.sumOf { it.principalDeltaSen }, 0)) else "") }
    var fee by remember { mutableStateOf(if (cancel) moneyText(maxOf(p.extraCostSen, 0)) else "") }
    var up by remember { mutableStateOf(true) }
    var date by remember { mutableStateOf(Ledger.today()) }
    var note by remember { mutableStateOf("") }
    val asking = rememberAsking()
    FormPage(kind.title, onSave = {
        val main = optionalSen(principal)
        val extra = optionalSen(fee)
        if (main == null || extra == null) asking.ask(if (!fix && main != null) Spot.FEE else Spot.AMOUNT, "Enter amounts like 12.50.")
        else ui.save { addAdjustment(p.id, Adjustment(kind = kind, at = date.startMs, principalDeltaSen = if (fix) 0 else -main, feeDeltaSen = if (fix && up) extra else -extra, note = note)) }
    }) {
        Section(footer = if (fix) "Use the figure from your statement. Future instalments change; recorded payments stay as they are."
            else "Future instalments shrink first; any rest comes off the latest ones. Payments you already made stay, and anything beyond what is owed shows as credit. ${Money.format(book.ledger.remainingSen(p.id))} is unpaid on this purchase." +
                if (book.profile(p.accountId)?.provider == PayLaterProvider.TIKTOK) " TikTok's guide: cancelled before the bill date, principal and fees are refunded; after it, principal only." else "") {
            if (fix) { SegmentRow(listOf(true, false), up, { if (it) "Fees went up" else "Fees went down" }) { up = it }; Asked(asking, Spot.AMOUNT, fee) { LabelRow("Amount") { MoneyInput(fee) { fee = it } } } }
            else { Asked(asking, Spot.AMOUNT, principal) { LabelRow("Principal refunded") { MoneyInput(principal, label = "Principal refunded") { principal = it } } }; Asked(asking, Spot.FEE, fee) { LabelRow("Fees refunded") { MoneyInput(fee, label = "Fees refunded") { fee = it } } } }
            DateRow("Date", date) { date = it }
            InputRow(note, "Note (optional)") { note = it }
        }
    }
}

@Composable
private fun SettleForm(p: Purchase) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val left = book.ledger.remainingSen(p.id)
    var quote by remember { mutableStateOf(Money.plain(left)) }
    var payer by remember { mutableStateOf(p.paidFromAccountId ?: book.payable.firstOrNull()?.id) }
    var date by remember { mutableStateOf(Ledger.today()) }
    val sen = Money.parse(quote)
    val asking = rememberAsking()
    FormPage("Settle in full", onSave = {
        val from = payer
        // Today keeps the time, so it sorts with the day's other payments.
        val at = if (date == Ledger.today()) System.currentTimeMillis() else date.startMs
        when { sen == null -> asking.ask(Spot.AMOUNT, Money.problem(quote)); from == null -> asking.ask(Spot.ACCOUNT, "Choose the account the payment came from."); else -> ui.save { settlePurchase(p.id, sen, at, from) } }
    }) {
        Section(footer = "${Money.format(left)} is left on this plan. Enter the amount your lender quoted to pay it off now." + when {
            sen == null || sen == left -> ""
            sen < left -> " The ${Money.format(left - sen)} you save is recorded as an early-settlement rebate."
            else -> " The extra ${Money.format(sen - left)} is recorded as a fee correction."
        }) {
            Asked(asking, Spot.AMOUNT, quote) { LabelRow("Amount quoted") { MoneyInput(quote, label = "Amount quoted") { quote = it } } }
            Asked(asking, Spot.ACCOUNT, payer) { AccountPicker("Paid from", book.payable, payer) { payer = it } }
            DateRow("Paid on", date) { date = it }
        }
    }
}

@Composable
fun CashForm() {
    val ui = LocalUi.current
    val book = LocalBook.current
    var buffer by remember { mutableStateOf(moneyText(book.setting(MoneySetting.buffer))) }
    var essential by remember { mutableStateOf(moneyText(book.setting(MoneySetting.essential))) }
    val asking = rememberAsking()
    FormPage("Cash forecast", onSave = {
        val keep = optionalSen(buffer)
        val need = optionalSen(essential)
        if (keep == null || need == null) asking.ask(if (keep == null) Spot.BUFFER else Spot.ESSENTIAL, "Enter amounts like 500.00.") else ui.save { setMoney(MoneySetting.buffer, keep); setMoney(MoneySetting.essential, need) }
    }) {
        Section(footer = "The least you want to keep across bank, cash and e-wallet accounts. Forecasts warn when they would dip below it.") { Asked(asking, Spot.BUFFER, buffer) { LabelRow("Minimum cash buffer") { MoneyInput(buffer, label = "Minimum cash buffer") { buffer = it } } } }
        Section(footer = "Food, transport and other everyday costs not already in More → Recurring or Subscriptions. Spread evenly over each day of the month.") { Asked(asking, Spot.ESSENTIAL, essential) { LabelRow("Essential spending a month") { MoneyInput(essential, label = "Essential spending") { essential = it } } } }
    }
}

@Composable
private fun RepaymentForm() {
    val ui = LocalUi.current
    val book = LocalBook.current
    var amount by remember { mutableStateOf(moneyText(book.setting(MoneySetting.repayment))) }
    val asking = rememberAsking()
    FormPage("Repayment budget", onSave = {
        val sen = if (amount.isBlank()) 0 else Money.parse(amount)
        if (sen == null) asking.ask(Spot.AMOUNT, Money.problem(amount)) else ui.save { setMoney(MoneySetting.repayment, sen) }
    }) {
        Section(footer = "The most you want to spend on instalments each month.") { Asked(asking, Spot.AMOUNT, amount) { LabelRow("Monthly repayment budget") { MoneyInput(amount, label = "Monthly repayment budget") { amount = it } } } }
    }
}

/** Says which instalments Trekk ticked by itself, once no form is open. */
@Composable
fun PlanTickNotice(store: Store, book: Book) {
    val ui = LocalUi.current
    var payments by remember(store) { mutableStateOf(emptyList<Transaction>()) }
    LaunchedEffect(book) { payments = withContext(Dispatchers.IO) { store.writableDatabase.untoldPlanPayments(book) } }
    if (payments.isEmpty() || ui.stack.any { it.form }) return
    val ids = payments.map { it.id }
    fun close(block: Edit.() -> Unit) { payments = emptyList(); ui.write { block() } }
    AlertDialog({ close { toldPlanPayments(ids) } },
        { TextButton({ close { toldPlanPayments(ids) } }) { Text("OK", color = c.amber) } },
        dismissButton = { TextButton({ close { undoPlanTicks(ids) } }) { Text("Undo", color = c.amber) } },
        title = { Text("Marked as paid", style = F.title3) },
        text = { Text(PlanPayments.report(payments, book.purchases), Modifier.verticalScroll(rememberScrollState()), style = F.subhead, color = c.muted) },
        containerColor = c.card)
}
