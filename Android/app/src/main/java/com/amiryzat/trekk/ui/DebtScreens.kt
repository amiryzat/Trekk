package com.amiryzat.trekk.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.amiryzat.trekk.*
import com.amiryzat.trekk.R
import com.amiryzat.trekk.domain.*
import java.time.LocalDate
import java.time.YearMonth

private val BillStatus.color @Composable get() = when (this) {
    BillStatus.OVERDUE -> c.warning
    BillStatus.DUE_TODAY -> c.amber
    BillStatus.PAID, BillStatus.PAID_LATE -> c.income
    BillStatus.PARTIALLY_PAID -> c.apricot
    BillStatus.UPCOMING -> c.muted
}
private val BillStatus.done get() = this == BillStatus.PAID || this == BillStatus.PAID_LATE
private fun Book.nameOf(accountId: String?) = account(accountId)?.name ?: "Unknown account"
private fun Book.profile(accountId: String) = this[Kinds.payLaterAccounts][accountId]
private val Book.payLater get() = accounts.filter { it.provider == Provider.PAYLATER }

/** The 90-day forecast from today's balances. */
fun Book.forecast(today: LocalDate, days: Int = 90) = CashForecast(today, CashForecast.cashBalanceSen(accounts, transactions),
    CashForecast.events(today, today.plusDays(days.toLong()), recurring, subscriptions, ledger), setting(MoneySetting.essential), setting(MoneySetting.buffer), days)

// MARK: Bills & Debt

/** The other half of [BillsPage]. */
@Composable
fun DebtHalf(switch: @Composable () -> Unit) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val ledger = book.ledger
    val today = Ledger.today()
    val forecast = remember(book, today) { book.forecast(today) }
    val late = remember(book, today) { ledger.possibleLateCharges(book.payLaterAccounts, book.purchases, today) }
    val bills = ledger.bills.filter { it.remainingSen > 0 || it.month >= YearMonth.from(today) }.take(12)
    val plans = book.purchases.filter { !it.isCharge }.sortedByDescending { it.purchasedAt }
    val ready = book.payLater.filter { book.profile(it.id) != null }
    val addAccount = { ui.push(form = true) { ProviderForm(null) } }
    val addPlan = { ui.push(form = true) { LoanForm() } }
    val cash = { ui.push(form = true) { CashForm() } }

    Page("Bills & Debt", actions = {
        MenuButton(R.drawable.ic_add, "Add", listOfNotNull(MenuItem("Add PayLater Account", R.drawable.ic_calendar_add_on, action = addAccount), MenuItem("Add Plan", R.drawable.ic_shopping_bag, ready.isNotEmpty(), action = addPlan),
            ready.firstOrNull()?.let { first -> MenuItem("Record Payment", R.drawable.ic_arrow_circle_right) { ui.push(form = true) { PaymentForm(ledger.nextBill?.id?.accountId ?: first.id, null) } } },
            MenuItem("Cash Forecast Settings", R.drawable.ic_tune, action = cash)))
    }) {
        item { switch() }
        item {
            Column(Modifier.card(22.dp).fillMaxWidth().padding(18.dp), Arrangement.spacedBy(14.dp)) {
                val credit = ledger.creditSen.values.sum()
                Column {
                    Text("PayLater debt", style = F.subhead, color = c.muted)
                    Fit(Money.format(ledger.outstandingSen), F.largeTitle, c.text)
                    if (credit > 0) Note("Plus ${Money.format(credit)} paid in advance (credit)", color = c.income)
                }
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    for (days in listOf(7, 30, 90)) {
                        val (sure, guess) = ledger.dueWithin(days, today)
                        Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}) {
                            Note("Next $days days")
                            Fit(Money.format(sure + guess), F.subhead.semi, c.text)
                            if (guess > 0) Text("${Money.format(guess)} est.", style = F.caption2, color = c.apricot)
                        }
                    }
                }
                ledger.nextBill?.let { bill ->
                    val status = bill.status(today)
                    Row(Modifier.clip(RoundedCornerShape(12.dp)).clickable(onClickLabel = "Record payment") { ui.push(form = true) { PaymentForm(bill.id.accountId, bill.remainingSen) } }, Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
                        IconBadge(R.drawable.ic_calendar_today, status == BillStatus.OVERDUE || status == BillStatus.DUE_TODAY)
                        Column(Modifier.weight(1f)) {
                            Text("Next bill · ${book.nameOf(bill.id.accountId)}", style = F.subhead.semi, color = c.text)
                            Note("${status.title} · due ${bill.due.dayText}", color = status.color)
                        }
                        Column(horizontalAlignment = Alignment.End) { Text(Money.format(bill.remainingSen), style = F.subhead.semi, color = c.text); Text("Pay", style = F.caption.semi, color = c.apricot) }
                    }
                }
                Text("From amounts you entered in Trekk. Shopee and TikTok balances do not update here automatically.", style = F.caption2, color = c.muted)
            }
        }
        if (late.isNotEmpty()) item {
            Column(Modifier.card(18.dp).padding(16.dp), Arrangement.spacedBy(10.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) { Text("Possible late charges", Modifier.weight(1f), style = F.headline, color = c.text); KindTag(AmountKind.POSSIBLE) }
                for ((bill, sen) in late) Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text("${book.nameOf(bill.id.accountId)} · ${bill.month.show("MMM yyyy")} bill", style = F.subhead.semi, color = c.text)
                        Note("Up to ${Money.format(sen)} if the provider charges it. Not added to your debt.")
                    }
                    Text("Charged", Modifier.clip(CircleShape).background(c.raised).clickable(!ui.busy, onClickLabel = "Add the late charge to this bill", role = Role.Button) { ui.write { confirmLateCharge(bill.id.accountId, bill.due, sen) } }.padding(14.dp, 10.dp), style = F.caption.semi, color = c.apricot)
                }
            }
        }
        item {
            Column(Modifier.card(18.dp).padding(16.dp), Arrangement.spacedBy(10.dp)) {
                Text("Monthly commitments", Modifier.semantics { heading() }, style = F.headline, color = c.text)
                for (month in ledger.monthlyCommitments(today, 6)) Row(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}, Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                    Text(month.month.show("MMM yyyy"), Modifier.weight(1f), style = F.subhead, color = c.muted)
                    if (month.estimatedSen > 0) Note("+${Money.format(month.estimatedSen)} est.", color = c.apricot)
                    Text(Money.format(month.confirmedSen), style = F.subhead.semi, color = c.text)
                }
                Text("Instalments due each month, before payments. Each instalment counts as spending when you pay it.", style = F.caption2, color = c.muted)
            }
        }
        item {
            Column(Modifier.card(18.dp).clickable(onClickLabel = "Cash forecast settings", onClick = cash).padding(16.dp), Arrangement.spacedBy(10.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) { Text("Cash forecast · 90 days", Modifier.weight(1f), style = F.headline, color = c.text); Icon(painterResource(R.drawable.ic_tune), null, Modifier.size(20.dp), c.apricot) }
                forecast.lowest?.let {
                    Row { Text("Lowest balance", Modifier.weight(1f), style = F.subhead.semi, color = c.muted)
                        Text("${Money.format(it.balanceSen)} on ${it.date.dayText}", style = F.subhead.semi, color = if (it.balanceSen < forecast.bufferSen) c.warning else c.text) }
                }
                val short = forecast.shortfalls.firstOrNull()
                val low = forecast.bufferBreaches.firstOrNull()
                Note(when { short != null -> "Shortfall from ${short.dayText}, even if the month ends positive."; low != null -> "Below your ${Money.format(forecast.bufferSen)} buffer from ${low.dayText}."; else -> "Stays above your ${Money.format(forecast.bufferSen)} buffer." },
                    color = if (short != null || low != null) c.warning else c.income)
                Text(if (forecast.assumesIncome) "Uses current balances, recurring income and expenses, subscriptions, essential spending and unpaid instalments." else "No expected income is set up in More → Recurring, so none is assumed.", style = F.caption2, color = c.muted)
            }
        }
        if (bills.isNotEmpty()) {
            item { Heading("PayLater bills") }
            item {
                Rows(Modifier.card(20.dp).padding(horizontal = 14.dp), inset = 50.dp) {
                    for (bill in bills) key(bill.id) {
                        val status = bill.status(today)
                        Row(Modifier.clickable { ui.push { BillPage(bill.id) } }.padding(vertical = 10.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
                            IconBadge(if (status.done) R.drawable.ic_check_circle else R.drawable.ic_calendar_today, status == BillStatus.OVERDUE)
                            Column(Modifier.weight(1f)) { Text("${book.nameOf(bill.id.accountId)} · ${bill.month.show("MMM yyyy")}", style = F.subhead.semi, color = c.text); Note("${status.title} · due ${bill.due.dayText}", color = status.color) }
                            Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(3.dp)) {
                                Text(Money.format(if (status.done) bill.totalSen else bill.remainingSen), style = F.subhead.semi, color = if (status.done) c.muted else c.text)
                                if (bill.hasEstimate) KindTag(AmountKind.ESTIMATE)
                            }
                        }
                    }
                }
            }
        }
        item { Heading("PayLater accounts") { AddPill("Add to PayLater accounts", addAccount) } }
        if (book.payLater.isEmpty()) item { Text("Add your SPayLater, TikTok PayLater or other PayLater account to start tracking purchases.", style = F.subhead, color = c.muted) }
        items(book.payLater, { "account ${it.id}" }) { account ->
            val p = book.profile(account.id)
            Column(Modifier.card(18.dp).clickable { if (p == null) ui.push(form = true) { ProviderForm(account.id) } else ui.push { ProviderPage(account.id) } }.padding(14.dp, 6.dp)) {
                CardRow(R.drawable.ic_calendar_clock, account.name, p?.let { listOfNotNull(it.provider.title, it.creditLimitSen?.let { s -> "Limit ${Money.format(s)}" }, it.availableLimitSen?.let { s -> "Available ${Money.format(s)}" }).joinToString(" · ") } ?: "Tap to finish setup",
                    amount = Money.format(ledger.outstandingSen(account.id)), caption = "owed", small = true)
                p?.limitsUpdatedAt?.let { Text("Limits entered by you, updated ${stamp(it)}", Modifier.padding(start = 50.dp, bottom = 6.dp), style = F.caption2, color = c.muted) }
            }
        }
        item { Heading("Purchases") { if (ready.isNotEmpty()) AddPill("Add to Purchases", addPlan) } }
        if (plans.isEmpty()) item { Text(if (ready.isEmpty()) "Add a PayLater account first." else "No purchases yet.", style = F.subhead, color = c.muted) }
        items(plans, { "plan ${it.id}" }) { p ->
            val next = ledger.nextLine(p.id)
            CardRow(R.drawable.ic_shopping_bag, p.item, "${book.nameOf(p.accountId)} · " + (next?.let { "Next ${Money.format(it.remainingSen)} on ${it.due.dayText}" } ?: if (p.totalRepaymentSen == 0L) "Cancelled or refunded" else "Fully paid"),
                amount = Money.format(ledger.remainingSen(p.id)), caption = if (p.method == AmountMethod.ESTIMATE) "left · est." else "left") { ui.push { PlanPage(p.id) } }
        }
        item { Heading("Tools") }
        item { CardRow(R.drawable.ic_balance, "Can I afford it?", "Check a new instalment against your cash") { ui.push { AffordPage() } } }
        item { CardRow(R.drawable.ic_lightbulb, "Spending insights", "Patterns, bill clusters and low-cash dates") { ui.push { InsightsPage() } } }
    }
}

/** Payments for a provider's plans, and transfers into it from old builds. */
private fun Book.payments(accountId: String): List<Transaction> {
    val plans = purchases.filter { it.accountId == accountId }.map { it.id }.toSet()
    return confirmed.filter { it.payLaterPurchaseId in plans || (it.type == TransactionType.TRANSFER && it.destinationId == accountId) }
}

@Composable
private fun Payments(rows: List<Transaction>, none: String) {
    if (rows.isEmpty()) return Text(none, Modifier.card(20.dp).fillMaxWidth().padding(18.dp), style = F.subhead, color = c.muted)
    Rows(Modifier.card(20.dp).padding(horizontal = 14.dp, vertical = 4.dp), inset = 50.dp) { for (t in rows) key(t.id) { TransactionRow(t, showDate = true, remove = "Reverse payment") } }
}

@Composable
private fun BillPage(id: BillId) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val today = Ledger.today()
    val bill = book.ledger.bills.find { it.id == id }
    Page("${book.nameOf(id.accountId)} · ${id.month.show("MMM yyyy")}") {
        if (bill == null) item { Empty("Bill not found", R.drawable.ic_calendar_today, "It may have been changed or deleted.") }
        else {
            item {
                val status = bill.status(today)
                Column(Modifier.card(22.dp).fillMaxWidth().padding(18.dp), Arrangement.spacedBy(8.dp)) {
                    Text("${status.title} · due ${bill.due.short}", style = F.subhead.semi, color = status.color)
                    Fit(Money.format(bill.remainingSen), F.largeTitle, c.text)
                    Text("left of ${Money.format(bill.totalSen)} · ${Money.format(bill.paidSen)} paid", style = F.subhead, color = c.muted)
                    if (bill.remainingSen > 0) BigButton("Record payment") { ui.push(form = true) { PaymentForm(id.accountId, bill.remainingSen) } }
                }
            }
            item { Heading("In this bill") }
            item {
                Rows(Modifier.card(20.dp).padding(horizontal = 14.dp), inset = 0.dp) {
                    for (line in bill.lines) Row(Modifier.padding(vertical = 10.dp).semantics(mergeDescendants = true) {}, verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) { Text(line.item, style = F.subhead.semi, color = c.text); Note(if (line.isCharge) "Confirmed late charge" else "Instalment ${line.number} of ${line.count} · due ${line.due.dayText}") }
                        Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(3.dp)) {
                            Text(Money.format(line.amountSen), style = F.subhead.semi, color = c.text)
                            if (line.paidSen > 0) Note(if (line.remainingSen == 0L) "Paid" else "${Money.format(line.paidSen)} paid", color = c.income)
                            if (line.isEstimate) KindTag(AmountKind.ESTIMATE)
                        }
                    }
                }
            }
            book.ledger.possibleLateCharges(book.payLaterAccounts, book.purchases, today).find { it.first.id == id }?.let { (_, sen) ->
                item {
                    Row(Modifier.card().padding(14.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
                        KindTag(AmountKind.POSSIBLE)
                        Note("A late charge of up to ${Money.format(sen)} may apply. It isn't added until you confirm it was charged.")
                    }
                }
            }
        }
        item { Heading("Payment history", note = "Payments clear the oldest unpaid instalment first. Tap to edit, hold to reverse.") }
        item { Payments(book.payments(id.accountId), "No payments recorded for this account.") }
    }
}

// MARK: A plan

/** White on charcoal in both appearances, like an account card. */
@Composable
private fun Hero(content: @Composable ColumnScope.() -> Unit) = Column(Modifier.card(24.dp, Color(0xFF191919), Color.White.copy(alpha = 0.12f)).fillMaxWidth().padding(22.dp), Arrangement.spacedBy(10.dp), content = content)
private val soft = Color.White.copy(alpha = 0.62f)

@Composable
private fun PlanTitle(provider: PayLaterProvider?, logo: String?, title: String, subtitle: String) = Row(Modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
    ProviderBadge(provider, logo, 34.dp)
    Column { Text(title, style = F.headline, color = c.text, maxLines = 1, overflow = TextOverflow.Ellipsis); Note(subtitle) }
}

@Composable
private fun Figure(title: String, value: String, modifier: Modifier, note: String? = null) = Column(modifier.semantics(mergeDescendants = true) {}) {
    Note(title); Fit(value, F.headline, c.text); if (note != null) Note(note)
}

private fun lateWarning(provider: PayLaterProvider) = when (provider) {
    PayLaterProvider.SPAYLATER -> "Miss a payment and SPayLater charges RM10, or the bill principal if that's lower. The account is frozen until it's paid."
    PayLaterProvider.TIKTOK -> "Miss a payment and TikTok PayLater charges RM10 for each missed bill or instalment."
    else -> null
}

private fun methodNote(p: Purchase) = when (p.method) {
    AmountMethod.EXACT_SCHEDULE -> "Confirmed: instalments and due dates entered from checkout or a statement."
    AmountMethod.CONFIRMED_TOTAL -> "Confirmed: total repayment from the provider, split by Trekk into equal instalments (the last one carries any leftover sen)."
    AmountMethod.ESTIMATE -> "Estimate by Trekk at " + (p.monthlyRateBasisPoints?.let { "${Money.plain(it.toLong())}% a month" } ?: "custom rate") +
        (p.taxBasisPoints?.takeIf { it > 0 }?.let { " plus ${Money.plain(it.toLong())}% tax on the fee" } ?: "") + "." +
        (PayLaterRule.all.find { it.id == p.ruleId }?.let { " Rule ${it.id}, ${it.sourceDate}." } ?: "") + " Replace it with your checkout or statement amounts when you have them."
}

@Composable
fun PlanPage(id: String) {
    val ui = LocalUi.current
    val screen = LocalScreen.current
    val book = LocalBook.current
    val today = Ledger.today()
    var deleting by remember { mutableStateOf(false) }
    val found = book[Kinds.purchases][id]
    LaunchedEffect(found == null) { if (found == null) ui.close(screen) }
    val p = lastKnown(found) ?: return
    val ledger = book.ledger
    val profile = book.profile(p.accountId)
    val lines = ledger.lines(id)
    val paid = ledger.paidCount(id)
    val left = ledger.remainingSen(id)
    val dues = p.effectiveInstalments
    val monthly = (dues.getOrNull(1) ?: dues.firstOrNull())?.amountSen ?: 0
    val payments = book.confirmed.filter { it.payLaterPurchaseId == id }

    Page(p.item, { PlanTitle(profile?.provider, p.logo ?: profile?.logo, p.item, book.nameOf(p.accountId)) }, {
        val running = profile?.isRunningBalance == true
        if (!p.isCharge && (!running || p.schedule.size == 1)) IconButton({ ui.push(form = true) { if (running) StatementForm(p.accountId, p) else LoanForm(p) } }) { Icon(painterResource(R.drawable.ic_edit_square), if (running) "Edit bill" else "Edit plan", tint = c.amber) }
    }, {
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Box(Modifier.size(56.dp).card().clickable(role = Role.Button) { deleting = true }, Alignment.Center) { Icon(painterResource(R.drawable.ic_delete), "Delete plan", tint = c.error) }
            BigButton("Open Bills checklist", Modifier.weight(1f)) { ui.push { BillsPage() } }
        }
    }) {
        item {
            Hero {
                Row(verticalAlignment = Alignment.CenterVertically) { Text("Outstanding", Modifier.weight(1f), style = F.subhead.semi, color = soft); if (p.method == AmountMethod.ESTIMATE) Tag("Estimate", Color(0xFFFFAA70)) }
                Fit(Money.format(left), F.largeTitle, Color.White)
                Track(paid.toFloat() / maxOf(lines.size, 1), Color.White, track = Color.White.copy(alpha = 0.16f))
                Text("$paid of ${lines.size} instalments paid", style = F.subhead, color = soft)
            }
        }
        item {
            Column(Modifier.card(20.dp).padding(18.dp), Arrangement.spacedBy(14.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                    Figure("Monthly", Money.format(monthly), Modifier.weight(1f), dues.lastOrNull()?.takeIf { it.amountSen != monthly && dues.size > 1 }?.let { "Last one ${Money.format(it.amountSen)}" })
                    Figure("Total payable", Money.format(p.totalRepaymentSen), Modifier.weight(1f))
                }
                HorizontalDivider(color = c.divider)
                Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                    Figure("Amount financed", Money.format(p.financedSen), Modifier.weight(1f))
                    Figure("Next due", ledger.nextLine(id)?.due?.short ?: "Paid off", Modifier.weight(1f))
                }
            }
        }
        if (!p.isCharge && left > 0) item { CardRow(R.drawable.ic_verified, "Settle in full", "Paying it off early? Record the quote.") { ui.push(form = true) { SettleForm(p) } } }

        item { Heading("Payment history") { Note(plural(payments.size, "record")) } }
        item { Payments(payments, "No payments recorded for this plan yet.") }
        item {
            val outside = lines.count { it.paidOutside }
            Note((if (outside > 0) "$outside instalment${if (outside == 1) " was" else "s were"} paid outside Trekk. " else "") + "General payments to ${book.nameOf(p.accountId)} clear its oldest instalment first.")
        }
        item {
            val provider = profile?.provider ?: PayLaterProvider.CUSTOM
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                lateWarning(provider)?.let {
                    Row(Modifier.clip(RoundedCornerShape(16.dp)).background(c.amberWash).fillMaxWidth().padding(14.dp), Arrangement.spacedBy(10.dp)) {
                        Icon(painterResource(R.drawable.ic_error_fill), null, Modifier.size(22.dp), c.amber)
                        Text(it, style = F.subhead, color = c.text)
                    }
                }
                Column(Modifier.card(18.dp).fillMaxWidth().padding(16.dp), Arrangement.spacedBy(8.dp)) {
                    Text("HOW IT WORKS", style = F.caption.spaced, color = c.muted)
                    Text(provider.summary, style = F.subhead, color = c.text)
                    provider.rule?.let { rule ->
                        Text("CHARGES", Modifier.padding(top = 4.dp), style = F.caption.spaced, color = c.muted)
                        for (note in rule.notes) Text(note, style = F.subhead, color = c.text)
                        Note("Source: ${rule.sourceDate}. Your checkout or statement always takes priority.")
                    }
                }
            }
        }
        item { Heading("Figures") }
        item {
            val guess = p.method == AmountMethod.ESTIMATE
            Column(Modifier.card(20.dp).padding(horizontal = 14.dp, vertical = 6.dp)) {
                for ((title, sen, strong) in listOfNotNull(Triple("Original price", p.originalPriceSen, false), Triple("Discount", -p.discountSen, false).takeIf { p.discountSen > 0 },
                    Triple("Down payment" + (p.downPaymentAccountId?.let { " · ${book.nameOf(it)}" } ?: ""), -p.downPaymentSen, false).takeIf { p.downPaymentSen > 0 }, Triple("Financed", p.financedSen, false),
                    Triple(if (guess) "Estimated fees" else "Fees entered", p.feesSen, false).takeIf { p.feesSen > 0 || p.taxSen > 0 }, Triple(if (guess) "Estimated tax" else "Tax entered", p.taxSen, false).takeIf { p.feesSen > 0 || p.taxSen > 0 },
                    Triple("Total fees (extra cost)", p.extraCostSen, true), Triple("Total repayment", p.totalRepaymentSen, true), Triple("Amount paid", ledger.paidSen(id), false), Triple("Remaining debt", left, true)))
                    Row(Modifier.padding(vertical = 8.dp).semantics(mergeDescendants = true) {}) {
                        Text(title, Modifier.weight(1f), style = if (strong) F.subhead.semi else F.subhead, color = if (strong) c.text else c.muted)
                        Text(Money.format(sen), style = if (strong) F.subhead.semi else F.subhead, color = c.text)
                    }
            }
        }
        item { Note(methodNote(p)) }
        item { Heading("Schedule") }
        item {
            Rows(Modifier.card(20.dp).padding(horizontal = 14.dp), inset = 0.dp) {
                for (due in dues) Row(Modifier.padding(vertical = 10.dp).semantics(mergeDescendants = true) {}) {
                    Column(Modifier.weight(1f)) { Text("Instalment ${due.number}", style = F.subhead.semi, color = c.text); Note("Due ${due.due.short}") }
                    Column(horizontalAlignment = Alignment.End) { Text(Money.format(due.amountSen), style = F.subhead.semi, color = c.text); Note(lineStatus(lines.find { it.number == due.number }, due.amountSen, today)) }
                }
            }
        }
        item { Heading("Adjustments", note = if (p.adjustments.isEmpty()) null else "Hold one to undo it.") }
        if (p.adjustments.isEmpty()) item { Text("No refunds, cancellations or fee corrections.", style = F.subhead, color = c.muted) }
        items(p.adjustments.sortedByDescending { it.at }, { it.id }) { a ->
            HoldRow(MenuItem("Undo adjustment", R.drawable.ic_delete, color = c.error) { ui.write("Couldn't update") { deleteAdjustment(id, a.id) } }, {}, Modifier.clip(RoundedCornerShape(16.dp))) {
                CardRow(if (a.totalDeltaSen < 0) R.drawable.ic_undo else R.drawable.ic_add_circle, a.kind.title, listOfNotNull(Ledger.day(a.at).short, a.note).joinToString(" · "), amount = (if (a.totalDeltaSen > 0) "+" else "") + Money.format(a.totalDeltaSen))
            }
        }
        if (!p.isCharge) item {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                val adjust = { kind: AdjustmentKind -> ui.push(form = true) { AdjustmentForm(p, kind) } }
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    SmallButton("Refund", R.drawable.ic_undo, Modifier.weight(1f)) { adjust(AdjustmentKind.REFUND) }
                    SmallButton("Fee correction", R.drawable.ic_exposure, Modifier.weight(1f)) { adjust(AdjustmentKind.FEE_CORRECTION) }
                }
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    SmallButton("Cancel", R.drawable.ic_cancel, Modifier.weight(1f)) { adjust(AdjustmentKind.CANCELLATION) }
                    SmallButton("Pay early", R.drawable.ic_bolt, Modifier.weight(1f)) { ui.push(form = true) { PaymentForm(p.accountId, left) } }
                }
            }
        }
    }
    if (deleting) Ask("Delete ${p.item}?", "The plan and its schedule are removed. Payments and any down payment stay in Transactions, because that money really left your account.", "Delete", close = { deleting = false }) { ui.write("Couldn't update") { deletePurchase(id) } }
}

private fun lineStatus(line: PayLaterLine?, sen: Long, today: LocalDate): String {
    val paidOn = line?.paidOn
    return when {
        sen <= 0 -> "Nothing due"
        line == null -> ""
        line.remainingSen == 0L -> if (paidOn != null && paidOn > line.due) "Paid late" else if (paidOn != null && paidOn < line.due) "Paid early" else "Paid"
        line.paidSen > 0 -> "${Money.format(line.paidSen)} paid"
        else -> if (line.due < today) "Overdue" else if (line.due == today) "Due today" else "Upcoming"
    }
}

@Composable
private fun SmallButton(title: String, icon: Int, modifier: Modifier, onClick: () -> Unit) = Row(modifier.card(14.dp).clickable(role = Role.Button, onClick = onClick).heightIn(min = 48.dp).padding(8.dp), Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
    Icon(painterResource(icon), null, Modifier.size(18.dp), c.apricot)
    Text(title, style = F.subhead.semi, color = c.apricot)
}

// MARK: Goals card and provider

@Composable
fun LoansCard() {
    val ui = LocalUi.current
    val book = LocalBook.current
    val ledger = book.ledger
    val today = Ledger.today()
    var explaining by remember { mutableStateOf(false) }
    val due = ledger.monthlyCommitments(today, 1).firstOrNull()?.let { it.confirmedSen + it.estimatedSen } ?: 0
    val income = remember(book, today) { book.recurring.filter { it.isRunning && it.type == TransactionType.INCOME }.sumOf { it.monthlySen }.takeIf { it > 0 } ?: Ledger.totals(book.confirmed, YearMonth.from(today).minusMonths(1)).incomeSen }
    val budget = book.setting(MoneySetting.repayment)
    Column(Modifier.card(18.dp).padding(16.dp), Arrangement.spacedBy(12.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
            Row(Modifier.weight(1f), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
                Fit("${Money.format(ledger.outstandingSen)} left", F.headline, c.text, Modifier.weight(1f, false))
                Row(Modifier.clip(CircleShape).clickable(onClickLabel = "What is this?", role = Role.Button) { explaining = true }.padding(4.dp), Arrangement.spacedBy(3.dp), Alignment.CenterVertically) {
                    Text(if (income > 0) "DSR ${due * 100 / income}%" else "DSR –", Modifier.semantics { contentDescription = if (income > 0) "Debt service ratio ${due * 100 / income} percent" else "Debt service ratio unavailable" }, style = F.caption.semi, color = c.muted)
                    Icon(painterResource(R.drawable.ic_info), null, Modifier.size(16.dp), c.muted)
                }
            }
            var open by remember { mutableStateOf(false) }
            Box {
                AddPill("Add loan or PayLater plan") { open = true }
                Menu(open, { open = false }, listOf(MenuItem("Loan or instalment (BNPL)", R.drawable.ic_shopping_bag) { ui.push(form = true) { LoanForm() } },
                    MenuItem("Postpaid plan (Grab PayLater, etc.)", R.drawable.ic_calendar_add_on) { ui.push(form = true) { LoanForm(running = true) } }))
            }
        }
        if (budget > 0) Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            val over = due > budget
            Track(due.toFloat() / budget, if (over) c.warning else c.controlAccent)
            Note("${Money.format(due)} due this month of a ${Money.format(budget)} repayment budget", color = if (over) c.warning else c.muted)
        }
        // Running balances stay listed between bills, so the next bill can be added.
        val groups = book.payLater.map { a -> a to book.purchases.filter { it.accountId == a.id && !it.isCharge && ledger.remainingSen(it.id) > 0 } }
            .filter { (a, plans) -> plans.isNotEmpty() || book.profile(a.id)?.isRunningBalance == true || ledger.outstandingSen(a.id) > 0 }
        if (groups.isEmpty()) Note("Add a PayLater plan or loan to see what's left and what's due each month.")
        Rows(inset = 56.dp) {
            for ((account, plans) in groups) key(account.id) {
                val p = book.profile(account.id)
                val running = p?.isRunningBalance == true
                val only = plans.singleOrNull()?.takeIf { !running }
                val bill = ledger.bills.find { it.id.accountId == account.id && it.remainingSen > 0 }
                val late = bill?.status(today) == BillStatus.OVERDUE
                if (only != null) {
                    val next = ledger.nextLine(only.id)
                    LoanRow(p?.provider, only.logo, only.item, listOfNotNull(account.name, "${ledger.paidCount(only.id)} of ${ledger.lines(only.id).size} paid", next?.let { "due ${it.due.dayText}" }).joinToString(" · "),
                        ledger.remainingSen(only.id), next?.remainingSen, next != null && next.due < today) { ui.push { PlanPage(only.id) } }
                } else LoanRow(p?.provider, p?.logo, account.name, listOfNotNull(if (running) "Running balance" else plural(plans.size, "plan"), bill?.let { "due ${it.due.dayText}" }).joinToString(" · "),
                    ledger.outstandingSen(account.id), bill?.remainingSen.takeIf { !running }, late) { ui.push { ProviderPage(account.id) } }
            }
        }
        Row(Modifier.clip(CircleShape).clickable(role = Role.Button) { ui.push(form = true) { RepaymentForm() } }.padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(if (budget > 0) "Repayment budget ${Money.format(budget)}/mo" else "Set a repayment budget", style = F.subhead.semi, color = c.apricot)
            Icon(painterResource(R.drawable.ic_chevron_right), null, Modifier.size(18.dp), c.apricot)
        }
    }
    if (explaining) AlertDialog({ explaining = false }, { TextButton({ explaining = false }) { Text("OK", color = c.amber) } }, containerColor = c.card, title = { Text("Debt service ratio", style = F.title3) }, text = {
        Text(if (income > 0) "PayLater and loan instalments due this month (${Money.format(due)}) as a share of monthly income (${Money.format(income)}). Income comes from More → Recurring, or last month's income when none is set up."
            else "Add your salary in More → Recurring, or record income, so Trekk can compare instalments with what you earn.", style = F.subhead, color = c.muted)
    })
}

@Composable
private fun LoanRow(provider: PayLaterProvider?, logo: String?, title: String, subtitle: String, sen: Long, monthly: Long?, late: Boolean, onClick: () -> Unit) =
    Row(Modifier.clickable(onClick = onClick).padding(vertical = 8.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        ProviderBadge(provider, logo, 44.dp)
        Column(Modifier.weight(1f)) { Text(title, style = F.subhead.semi, color = c.text, maxLines = 1, overflow = TextOverflow.Ellipsis); Text(subtitle, style = F.caption, color = if (late) c.warning else c.muted, maxLines = 2) }
        Column(horizontalAlignment = Alignment.End) { Text(Money.format(sen), style = F.subhead.semi, color = c.text); if (monthly != null) Note("${Money.format(monthly)}/mo") }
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
    val bill = open.find { it.month == now } ?: open.firstOrNull()
    val plans = book.purchases.filter { it.accountId == id && !it.isCharge }
    val unpaid = plans.filter { ledger.remainingSen(it.id) > 0 }
    val addBill = { ui.push(form = true) { StatementForm(id) } }

    Page(account.name, { PlanTitle(profile?.provider, profile?.logo, account.name, if (running) "Running balance" else plural(unpaid.size, "plan")) }, {
        MenuButton(R.drawable.ic_more_vert, "More options", listOfNotNull(if (running) MenuItem("Add this month's bill", R.drawable.ic_add, action = addBill) else MenuItem("Add plan", R.drawable.ic_shopping_bag) { ui.push(form = true) { LoanForm(accountId = id) } },
            bill?.let { MenuItem("Bill details", R.drawable.ic_list) { ui.push { BillPage(it.id) } } }, MenuItem("Provider settings", R.drawable.ic_tune) { ui.push(form = true) { ProviderForm(id) } }))
    }, when {
        bill != null -> ({ BigButton("Pay ${Money.format(bill.remainingSen)}") { ui.push(form = true) { PaymentForm(id, bill.remainingSen) } } })
        running -> ({ BigButton("Add this month's bill", onClick = addBill) })
        else -> null
    }) {
        item {
            Hero {
                Text(if (bill == null) "Nothing due" else if (bill.month == now) "Due this month" else "Next bill", style = F.subhead.semi, color = soft)
                Fit(Money.format(bill?.remainingSen ?: 0), F.largeTitle, Color.White)
                if (bill == null) Text(if (running) "Add this month's bill when it arrives." else "Nothing left to pay.", style = F.subhead, color = soft)
                else {
                    val late = bill.status(today) == BillStatus.OVERDUE
                    Text("${plural(bill.lines.count { it.remainingSen > 0 }, if (running) "bill" else "instalment")}, ${if (late) "overdue since" else "due"} ${bill.due.dayText}", style = F.subhead, color = if (late) Color(0xFFFFAA70) else soft)
                }
            }
        }
        if (bill != null) {
            item { Heading("This bill") { Note("${Money.format(ledger.outstandingSen(id))} left in total") } }
            item {
                Rows(Modifier.card(20.dp).padding(horizontal = 14.dp), inset = 0.dp) {
                    for (line in bill.lines) key(line.key) {
                        val paid = ledger.paidCount(line.purchaseId)
                        val count = maxOf(ledger.lines(line.purchaseId).size, 1)
                        val done = line.remainingSen == 0L
                        Column(Modifier.clickable(!line.isCharge) { ui.push { PlanPage(line.purchaseId) } }.padding(vertical = 12.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(8.dp)) {
                            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                                Text(line.item, Modifier.weight(1f), style = F.subhead.semi, color = c.text)
                                if (line.isEstimate) KindTag(AmountKind.ESTIMATE)
                                Text(Money.format(if (done) line.amountSen else line.remainingSen), style = F.subhead.semi, color = if (done) c.muted else c.text)
                            }
                            if (!running) Track(paid.toFloat() / count, c.controlAccent)
                            Note(if (line.isCharge) "Confirmed late charge" else (if (running) "" else "$paid of $count paid · ") + (if (done) "paid" else "due ${line.due.dayText}").let { if (running) it.replaceFirstChar(Char::uppercase) else it })
                        }
                    }
                }
            }
        }
        val others = unpaid.filter { p -> bill?.lines?.none { it.purchaseId == p.id } ?: true }.sortedByDescending { ledger.remainingSen(it.id) }
        if (others.isNotEmpty()) {
            item { Heading("Other plans") }
            item {
                Rows(Modifier.card(20.dp).padding(horizontal = 14.dp), inset = 56.dp) {
                    for (p in others) key(p.id) { LoanRow(profile?.provider, p.logo, p.item, "${ledger.paidCount(p.id)} of ${ledger.lines(p.id).size} paid", ledger.remainingSen(p.id), ledger.nextLine(p.id)?.remainingSen, false) { ui.push { PlanPage(p.id) } } }
                }
            }
        }
        if (profile != null && !running) item { Note(profile.provider.summary) }
    }
}

// MARK: Forms

@Composable
private fun ProviderForm(id: String?) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val old = remember { id?.let { book.profile(it) } }
    var provider by remember { mutableStateOf(old?.provider ?: PayLaterProvider.SPAYLATER) }
    var name by remember { mutableStateOf(book.account(id)?.name ?: provider.title) }
    var cycle by remember { mutableStateOf(if (old?.billingDay == 21) 21 to 1 else 1 to 10) }
    var next by remember { mutableStateOf(PayLaterMath.nextDueDate(Ledger.today(), old?.dueDay ?: 10)) }
    var limit by remember { mutableStateOf(moneyText(old?.creditLimitSen)) }
    var available by remember { mutableStateOf(moneyText(old?.availableLimitSen)) }
    var remind by remember { mutableStateOf(old?.remindersOn ?: true) }
    var days by remember { mutableIntStateOf(old?.reminderDaysBefore ?: 3) }
    var deleting by remember { mutableStateOf(false) }
    val tiktok = provider == PayLaterProvider.TIKTOK
    FormPage(if (id == null) "New provider" else "Provider settings", onSave = {
        val most = optionalSen(limit)
        val left = optionalSen(available)
        if (most == null || left == null) ui.problem = "Couldn't save" to "Limits must be amounts like 1500.00."
        else {
            // Outside TikTok's published cycles the due date is all Trekk needs. Bill day = due day means "not set".
            val settings = PayLaterAccount(id.orEmpty(), provider, most.takeIf { limit.isNotBlank() }, left.takeIf { available.isNotBlank() }, null, if (tiktok) cycle.first else next.dayOfMonth, if (tiktok) cycle.second else next.dayOfMonth,
                remind, days, old?.isRunningBalance ?: false, old?.logo)
            ui.save { if (id == null) createPayLaterAccount(name, settings) else updatePayLaterAccount(name, settings) }
        }
    }) {
        Section("Provider", provider.summary) {
            Chips(PayLaterProvider.entries, provider, { it.title }) { if (name.isEmpty() || name == provider.title) name = it.title; provider = it }
            InputRow(name, "Account name") { name = it }
        }
        Section("Due date", if (tiktok) "TikTok PayLater publishes these two cycles. You pick one when you activate it." else "Pick the next due date shown in your PayLater app. Trekk repeats it every month; short months use their last day.") {
            if (tiktok) Chips(PayLaterProvider.TIKTOK.publishedCycles, cycle, { "Bill ${ordinalDay(it.first)} · due ${ordinalDay(it.second)}" }) { cycle = it } else DateRow("Next payment due", next) { next = it }
        }
        Section("Limits", "Entered by you, not read from ${if (provider == PayLaterProvider.CUSTOM) "the provider" else provider.title}." + (old?.limitsUpdatedAt?.let { " Last updated ${stamp(it)}." } ?: "") + " An available limit is not money you can afford to spend.") {
            LabelRow("Credit limit") { MoneyInput(limit, hint = "Optional", label = "Credit limit") { limit = it } }
            LabelRow("Available limit") { MoneyInput(available, hint = "Optional", label = "Available limit") { available = it } }
        }
        Section("Reminders") {
            SwitchRow("Remind me before bills are due", remind) { remind = it }
            if (remind) Picker("Remind me", (listOf(0, 1, 2, 3, 5, 7) + days).distinct().sorted(), days, { if (it == 0) "On the due date" else "${plural(it, "day")} before" }) { days = it }
        }
        if (remind) NotifyHint()
        if (id != null) Section { ActionRow("Delete account", c.error, center = true) { deleting = true } }
    }
    if (deleting && id != null) Ask("Delete $name?", "Purchases and payments must be deleted first.", "Delete", close = { deleting = false }) { ui.save("Couldn't delete") { deleteAccount(id) } }
}
private fun ordinalDay(day: Int) = "$day" + when (day) { 1, 21 -> "st"; else -> "th" }

/** Reminders can't show until Android's notification permission is on. */
@Composable
fun NotifyHint(footer: String = "Reminders arrive at about 9 am on the day you chose.") {
    if (android.os.Build.VERSION.SDK_INT < 33) return
    val context = androidx.compose.ui.platform.LocalContext.current
    var on by remember { mutableStateOf(context.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) == android.content.pm.PackageManager.PERMISSION_GRANTED) }
    val ask = androidx.activity.compose.rememberLauncherForActivityResult(androidx.activity.result.contract.ActivityResultContracts.RequestPermission()) { on = it }
    if (!on) Section(footer = footer) { ActionRow("Allow Trekk to send notifications", icon = R.drawable.ic_notifications) { ask.launch(android.Manifest.permission.POST_NOTIFICATIONS) } }
}

@Composable
private fun PaymentForm(accountId: String, suggested: Long?) {
    val ui = LocalUi.current
    val book = LocalBook.current
    var account by remember { mutableStateOf(accountId) }
    var payer by remember { mutableStateOf((book.payable.find { it.provider != Provider.CREDIT_CARD } ?: book.payable.firstOrNull())?.id) }
    var amount by remember { mutableStateOf(moneyText(suggested)) }
    var at by remember { mutableLongStateOf(System.currentTimeMillis()) }
    var note by remember { mutableStateOf("") }
    val sen = Money.parse(amount)
    FormPage("Record payment", onSave = {
        val from = payer
        when { from == null -> ui.problem = "Couldn't save" to "Choose the account the payment came from."; sen == null -> ui.problem = "Couldn't save" to Money.problem(amount); else -> ui.save { recordPayment(account, from, sen, at, note) } }
    }) {
        Section("Pay") {
            RecordPicker("PayLater account", book.payLater, account, { it.name }, null) { if (it != null) account = it }
            RecordPicker("Paid from", book.payable, payer, { it.name }, null) { payer = it }
            MoneyRow(amount, large = true) { amount = it }
            MomentRow("Paid on", at) { at = it }
            InputRow(note, "Note (optional)") { note = it }
        }
        Section(footer = "Recorded as an expense from ${book.nameOf(payer)} in each plan's category: it lowers that balance and your ${book.nameOf(account)} debt, and counts as spending now. Partial, early and late payments all work the same way.") {
            val owed = book.ledger.outstandingSen(account)
            ValueRow("Owed on this account", Money.format(owed))
            if (sen != null && sen > owed) FormText("This is ${Money.format(sen - owed)} more than you owe. The extra shows as credit.", c.apricot, F.caption)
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
    FormPage(kind.title, onSave = {
        val main = optionalSen(principal)
        val extra = optionalSen(fee)
        if (main == null || extra == null) ui.problem = "Couldn't save" to "Enter amounts like 12.50."
        else ui.save { addAdjustment(p.id, Adjustment(kind = kind, at = date.startMs, principalDeltaSen = if (fix) 0 else -main, feeDeltaSen = if (fix && up) extra else -extra, note = note)) }
    }) {
        Section(footer = if (fix) "Use the figure from your statement. Future instalments change; recorded payments stay as they are."
            else "Future instalments shrink first; any rest comes off the latest ones. Payments you already made stay, and anything beyond what is owed shows as credit. ${Money.format(book.ledger.remainingSen(p.id))} is unpaid on this purchase." +
                if (book.profile(p.accountId)?.provider == PayLaterProvider.TIKTOK) " TikTok's guide: cancelled before the bill date, principal and fees are refunded; after it, principal only." else "") {
            if (fix) { SegmentRow(listOf(true, false), up, { if (it) "Fees went up" else "Fees went down" }) { up = it }; LabelRow("Amount") { MoneyInput(fee) { fee = it } } }
            else { LabelRow("Principal refunded") { MoneyInput(principal, label = "Principal refunded") { principal = it } }; LabelRow("Fees refunded") { MoneyInput(fee, label = "Fees refunded") { fee = it } } }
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
    FormPage("Settle in full", onSave = {
        val from = payer
        // Today keeps the time, so it sorts with the day's other payments.
        val at = if (date == Ledger.today()) System.currentTimeMillis() else date.startMs
        when { from == null -> ui.problem = "Couldn't save" to "Choose the account the payment came from."; sen == null -> ui.problem = "Couldn't save" to Money.problem(quote); else -> ui.save { settlePurchase(p.id, sen, at, from) } }
    }) {
        Section(footer = "${Money.format(left)} is left on this plan. Enter the amount your lender quoted to pay it off now." + when {
            sen == null || sen == left -> ""
            sen < left -> " The ${Money.format(left - sen)} you save is recorded as an early-settlement rebate."
            else -> " The extra ${Money.format(sen - left)} is recorded as a fee correction."
        }) {
            LabelRow("Amount quoted") { MoneyInput(quote, label = "Amount quoted") { quote = it } }
            RecordPicker("Paid from", book.payable, payer, { it.name }, null) { payer = it }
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
    FormPage("Cash forecast", onSave = {
        val keep = optionalSen(buffer)
        val need = optionalSen(essential)
        if (keep == null || need == null) ui.problem = "Couldn't save" to "Enter amounts like 500.00." else ui.save { setMoney(MoneySetting.buffer, keep); setMoney(MoneySetting.essential, need) }
    }) {
        Section(footer = "The least you want to keep across bank, cash and e-wallet accounts. Forecasts warn when they would dip below it.") { LabelRow("Minimum cash buffer") { MoneyInput(buffer, label = "Minimum cash buffer") { buffer = it } } }
        Section(footer = "Food, transport and other everyday costs not already in More → Recurring or Subscriptions. Spread evenly over each day of the month.") { LabelRow("Essential spending a month") { MoneyInput(essential, label = "Essential spending") { essential = it } } }
    }
}

@Composable
private fun RepaymentForm() {
    val ui = LocalUi.current
    val book = LocalBook.current
    var amount by remember { mutableStateOf(moneyText(book.setting(MoneySetting.repayment))) }
    FormPage("Repayment budget", onSave = {
        val sen = if (amount.isBlank()) 0 else Money.parse(amount)
        if (sen == null) ui.problem = "Couldn't save" to Money.problem(amount) else ui.save { setMoney(MoneySetting.repayment, sen) }
    }) {
        Section(footer = "The most you want to spend on PayLater and loan instalments each month. Goals shows how this month's instalments compare. Leave empty to turn it off.") { LabelRow("Monthly repayment budget") { MoneyInput(amount, label = "Monthly repayment budget") { amount = it } } }
    }
}
