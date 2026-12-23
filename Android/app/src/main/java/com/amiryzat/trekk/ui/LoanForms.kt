package com.amiryzat.trekk.ui

import android.content.Context
import android.content.SharedPreferences
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.amiryzat.trekk.*
import com.amiryzat.trekk.R
import com.amiryzat.trekk.domain.*
import org.json.JSONArray
import org.json.JSONObject
import kotlinx.coroutines.launch
import java.time.LocalDate
import java.time.YearMonth

// MARK: Draft on this phone, so a form closed by the system loses nothing. Cleared on Add, Save and Discard.

private fun draftKey(id: String?) = "trekk.loanFormDraft." + (id ?: "new")

private fun LoanDraft.json() = JSONObject().put("running", running).put("provider", provider.name).put("item", item).put("merchant", merchant).put("purchased", purchased.toString())
    .putOpt("category", category).put("amount", amount).put("discount", discount).put("down", down).putOpt("downFrom", downFrom).putOpt("payer", payer).put("tenure", tenure).put("firstDue", firstDue.toString())
    .put("mode", mode.name).put("rate", rate).put("usesRule", usesRule).put("editingRate", editingRate).put("shopeeZero", shopeeZero).put("monthly", monthly).put("first", first).put("total", total)
    .put("eachMonth", eachMonth).put("rows", JSONArray(rows.map { JSONArray(listOf(it.first.toString(), it.second)) })).put("paidBefore", paidBefore).put("tracks", tracks).put("payment", payment.name).putOpt("logo", logo).toString()

private fun SharedPreferences.loanDraft(id: String?): LoanDraft? = getString(draftKey(id), null)?.let { text ->
    try {
        JSONObject(text).run {
            fun id(name: String) = if (has(name)) getString(name) else null
            fun day(name: String) = LocalDate.parse(getString(name))
            LoanDraft(getBoolean("running"), PayLaterProvider.valueOf(getString("provider")), getString("item"), getString("merchant"), day("purchased"), id("category"), getString("amount"),
                getString("discount"), getString("down"), id("downFrom"), id("payer"), getInt("tenure"), day("firstDue"), ChargeMode.valueOf(getString("mode")), getString("rate"), getBoolean("usesRule"),
                getBoolean("editingRate"), getBoolean("shopeeZero"), getString("monthly"), getString("first"), getString("total"), getBoolean("eachMonth"),
                getJSONArray("rows").let { rows -> List(rows.length()) { i -> rows.getJSONArray(i).let { LocalDate.parse(it.getString(0)) to it.getString(1) } } },
                getString("paidBefore"), getBoolean("tracks"), BillPayment.valueOf(getString("payment")), id("logo"))
        }
    } catch (_: Exception) { null } // written by another version: start fresh
}

// MARK: The form

/** "Loans & BNPL": a new plan or running balance, or a change to [editing]. [accountId] is the provider it was opened from. */
@Composable
fun LoanForm(editing: Purchase? = null, accountId: String? = null, running: Boolean = false) {
    val ui = LocalUi.current
    val screen = LocalScreen.current
    val book = LocalBook.current
    val today = Ledger.today()
    val prefs = LocalContext.current.getSharedPreferences("trekk", Context.MODE_PRIVATE)
    val original = remember { editing?.let { book[Kinds.payLaterAccounts][it.accountId]?.provider ?: PayLaterProvider.CUSTOM } }
    val start = remember {
        if (editing != null) LoanDraft.editing(editing, original!!)
        else {
            val provider = accountId?.let { book[Kinds.payLaterAccounts][it]?.provider } ?: PayLaterProvider.SPAYLATER
            LoanDraft(provider = provider, purchased = today, firstDue = LoanDraft.firstDue(provider, today, book.payLaterAccounts, accountId),
                category = book.categories.find { CategoryRules.categoryKey(it.name) == CategoryRules.categoryKey("Shopping") }?.id,
                payer = book.payable.find { it.provider != Provider.CREDIT_CARD }?.id).withRule().withRunning(running)
        }
    }
    var d by remember {
        mutableStateOf(prefs.loanDraft(editing?.id)?.let { it.copy(running = it.running && editing == null, category = it.category?.takeIf { id -> book.category(id) != null },
            payer = it.payer?.takeIf { id -> book.account(id) != null }, downFrom = it.downFrom?.takeIf { id -> book.account(id) != null }) } ?: start)
    }
    val typed = if (editing == null) d.amount.isNotBlank() || (d.item.isNotBlank() && d.item != start.item) else d != start
    LaunchedEffect(d) { prefs.edit().apply { if (typed) putString(draftKey(editing?.id), d.json()) else remove(draftKey(editing?.id)) }.apply() }
    var discarding by remember { mutableStateOf(false) }
    val close = { if (typed) discarding = true else ui.close(screen) }
    BackHandler(typed && ui.stack.lastOrNull() === screen, close)
    /** New plans follow the provider's cycle; an edited plan keeps its dates. */
    fun LoanDraft.dated() = if (editing != null) this else withFirstDue(LoanDraft.firstDue(provider, purchased, book.payLaterAccounts, accountId))
    val setProvider = { p: PayLaterProvider -> d = d.withProvider(p, original).dated() }

    val plan = remember(d, today) { d.plan(editing, today) }
    val worked = remember(d) { d.worked(editing) }
    val payerName = book.account(d.payer)?.name
    var details by remember { mutableStateOf(d.discount.isNotBlank() || d.down.isNotBlank()) }
    var listing by remember { mutableStateOf(false) }
    val pick = rememberLogoPicker { d = d.copy(logo = it) }

    fun save() {
        fun no(text: String) { ui.problem = "Couldn't save" to text }
        val sen = d.financedSen ?: return no(if (d.running) "Enter this month's bill." else "Enter the amount financed.")
        if (d.tracks && d.payment == BillPayment.AUTOMATIC && d.payer == null) return no(PayLaterProblem.NEEDS_PAYER)
        val done = { _: Any? -> prefs.edit().remove(draftKey(editing?.id)).apply(); ui.close(screen) }
        if (d.running) return ui.write(then = done) { createRunningBalance(d.item.ifBlank { d.provider.title }, d.provider, sen, d.firstDue, d.payer, d.tracks, d.payment, d.logo) }
        val off = optionalSen(d.discount)
        val down = optionalSen(d.down)
        if (off == null || down == null) return no("Enter the discount and down payment as amounts.")
        if (plan.problem != null) return no(plan.problem)
        ui.write(then = done) {
            val account = when {
                editing != null && d.provider == original -> editing.accountId
                accountId != null && this.book[Kinds.payLaterAccounts][accountId]?.provider == d.provider -> accountId
                else -> payLaterAccountId(d.provider, d.firstDue)
            }
            val estimated = plan.method == AmountMethod.ESTIMATE && !d.isFree && d.mode != ChargeMode.NONE
            savePurchase((editing ?: Purchase(accountId = account, purchasedAt = now, createdAt = now, updatedAt = now)).copy(accountId = account, item = d.item, merchant = d.merchant,
                // The time of day only changes with the date.
                purchasedAt = (editing?.purchasedAt ?: now).takeIf { Ledger.day(it) == d.purchased } ?: d.purchased.startMs,
                categoryId = d.category, originalPriceSen = sen + off + down, discountSen = off, downPaymentSen = down, downPaymentAccountId = d.downFrom.takeIf { down > 0 },
                feesSen = plan.charges.feeSen, taxSen = plan.charges.taxSen, method = plan.method, schedule = plan.schedule, tenure = plan.schedule.size, chargeMode = if (d.isFree) ChargeMode.NONE else d.mode,
                ruleId = d.rule?.id.takeIf { estimated && d.usesRule }, monthlyRateBasisPoints = d.rateBasisPoints.takeIf { estimated }, taxBasisPoints = d.taxBasisPoints(editing).takeIf { estimated },
                paidFromAccountId = d.payer, paidBeforeCount = minOf(d.paidCount, plan.schedule.size), tracksInBills = d.tracks, paymentMode = d.payment, logo = d.logo))
            if (d.tracks && d.payment == BillPayment.AUTOMATIC) payDueInstalments()
        }
    }

    FormPage(if (editing == null) "Loans & BNPL" else "Edit plan", if (editing == null) "Add" else "Save", ::save, close = close) {
        if (editing == null) Segments(listOf(false, true), d.running, { if (it) "Running balance" else "Instalment plan" }) { d = d.withRunning(it) }
        HeroAmount(if (d.running) "Bill amount" else "Amount financed", d.amount, { d = d.copy(amount = it) }) {
            val charges = plan.charges.totalSen
            when {
                d.running -> Text("This month's bill. It changes every month.", style = F.subhead, color = c.muted, textAlign = TextAlign.Center)
                plan.problem != null -> Text("Type the amount to see the monthly payment", style = F.subhead, color = c.muted, textAlign = TextAlign.Center)
                else -> {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                        Fit("${Money.format(plan.monthlySen)} a month · ${plural(plan.schedule.size, "month")}", F.subhead, c.muted, Modifier.weight(1f, false))
                        Tag(if (charges == 0L) "No charges" else "${Money.format(charges)} charges", if (charges == 0L) c.income else c.apricot)
                    }
                    if (plan.method == AmountMethod.ESTIMATE && charges > 0) KindTag(AmountKind.ESTIMATE)
                }
            }
        }
        Section("Provider", if (d.running) null else d.provider.summary, if (d.running) null else ({
            Small("Compare rates", R.drawable.ic_swap_horiz) { ui.push { ComparePage({ d }, { d = d.copy(amount = it) }, { d = d.withTenure(it) }, setProvider) } }
        })) {
            Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(12.dp, 10.dp).semantics { selectableGroup() }, Arrangement.spacedBy(8.dp)) {
                for (p in PayLaterProvider.entries) {
                    val on = p == d.provider
                    Row(Modifier.clip(CircleShape).background(if (on) c.actionFill else c.raised).clickable(role = Role.RadioButton) { if (!on) setProvider(p) }.semantics { selected = on }.heightIn(min = 44.dp).padding(start = 8.dp, end = 14.dp, top = 6.dp, bottom = 6.dp),
                        Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                        ProviderBadge(p, size = 28.dp, selected = on)
                        Text(p.title, style = F.subhead.semi, color = if (on) c.onAction else c.text)
                    }
                }
            }
        }
        Section("Name", "As it appears on your bill or statement.") { InputRow(d.item, if (d.running) "e.g. Grab PayLater" else "e.g. Atome, iPhone 15") { d = d.copy(item = it) } }
        Section("Paid from", "The account each ${if (d.running) "bill" else "instalment"} leaves from. Prefilled when you record a payment or tick it in Bills.") { PayerChips(d.payer) { d = d.copy(payer = it) } }
        if (d.running) Section("Bill", "Each month, add the new bill from the provider's screen. It counts as spending when you pay it.") { DateRow("Due date", d.firstDue) { d = d.withFirstDue(it) } }
        else {
            Section("Tenure", trailing = if (d.rule?.freeTenures?.isNotEmpty() == true) ({ Tag("0% available", c.income) }) else null) {
                Tenures(d) { d = d.withTenure(it) }
                if (d.provider == PayLaterProvider.SPAYLATER && d.tenure == 3) SwitchRow("Shopee marketplace checkout (0% profit)", d.shopeeZero) { d = d.copy(shopeeZero = it) }
            }
            Charges(d, worked, d.taxBasisPoints(editing)) { d = it }
            Section("Schedule") {
                if (d.eachMonth) d.rows.forEachIndexed { i, (day, text) ->
                    fun set(row: Pair<LocalDate, String>) { d = d.copy(rows = d.rows.toMutableList().also { it[i] = row }) }
                    FormRow {
                        DateButton(day) { set(it to text) }
                        MoneyInput(text, Modifier.weight(1f), label = "Instalment ${i + 1}") { set(day to it) }
                    }
                } else Column(Modifier.padding(16.dp, 12.dp), Arrangement.spacedBy(8.dp)) {
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        Boxed("Monthly payment", Modifier.weight(1f)) { MoneyInput(d.monthly, hint = worked?.let { Money.plain(it.monthlySen) } ?: "0.00", label = "Monthly payment") { d = d.copy(monthly = it) } }
                        Boxed("First payment", Modifier.weight(1f)) { MoneyInput(d.first, hint = worked?.schedule?.firstOrNull()?.let { Money.plain(it.amountSen) } ?: "0.00", label = "First payment") { d = d.copy(first = it) } }
                    }
                    Note("Worked out for you. Type your lender's figures if they differ.")
                }
                Column(Modifier.padding(16.dp, 12.dp), Arrangement.spacedBy(8.dp)) {
                    Boxed("Instalments already paid") {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Input(d.paidBefore, "0", Modifier.weight(1f), KeyboardType.Number, label = "Instalments already paid") { d = d.copy(paidBefore = it.filter(Char::isDigit).take(2)) }
                            Text("of ${d.tenure}", Modifier.padding(start = 8.dp), style = F.body, color = c.muted)
                        }
                    }
                    Note("Paid before you started tracking. Won't create past transactions.")
                }
                DateRow("First payment date", d.firstDue) { d = d.withFirstDue(it) }
                SwitchRow("Different amount each month", d.eachMonth) { d = d.withEachMonth(it, editing) }
                if (!d.eachMonth) LabelRow("Lender's total") { MoneyInput(d.total, hint = "Optional", label = "Lender's total") { d = d.copy(total = it) } }
                if (plan.problem == null) {
                    ValueRow("Total payable", Money.format(plan.totalSen))
                    val last = plan.schedule.last()
                    if (plan.schedule.size > 1 && last.amountSen != plan.schedule[plan.schedule.size - 2].amountSen) ValueRow("Last one", Money.format(last.amountSen))
                    Expander("All ${plural(plan.schedule.size, "instalment")}", listing) { listing = !listing }
                    if (listing) for (line in plan.schedule) ValueRow("${line.number}. ${line.due.short}" + if (line.number <= d.paidCount) " · paid" else if (editing != null && line.due < today) " · billed" else "", Money.format(line.amountSen))
                } else if (d.financedSen != null) FormText(plan.problem, c.warning)
            }
            Section(footer = "Adding a plan doesn't count as spending. Each instalment becomes an expense when you pay it; a down payment counts on the purchase date.") {
                Expander("Purchase details", details) { details = !details }
                if (details) {
                    InputRow(d.merchant, "Merchant (optional)") { d = d.copy(merchant = it) }
                    DateRow("Purchase date", d.purchased) { d = d.copy(purchased = it).dated() }
                    RecordPicker("Category", book.categories, d.category, { it.name }) { d = d.copy(category = it) }
                    LabelRow("Discount") { MoneyInput(d.discount, label = "Discount") { d = d.copy(discount = it) } }
                    LabelRow("Down payment") { MoneyInput(d.down, label = "Down payment") { d = d.copy(down = it) } }
                    if ((optionalSen(d.down) ?: 0) > 0) RecordPicker("Down payment from", book.payable, d.downFrom, { it.name }, "Not recorded") { d = d.copy(downFrom = it) }
                }
            }
        }
        Section("Options") {
            SwitchRow("Track monthly in Bills", d.tracks, "One tap marks the ${if (d.running) "bill" else "instalment"} paid.", R.drawable.ic_calendar_today) { d = d.copy(tracks = it) }
            if (d.tracks) Column(Modifier.padding(16.dp, 12.dp), Arrangement.spacedBy(8.dp)) {
                Text("HOW IS IT PAID?", style = F.caption.spaced, color = c.muted)
                Segments(if (d.running) listOf(BillPayment.ON_CHECK, BillPayment.REMINDER) else BillPayment.entries, d.payment, { it.title }) { d = d.copy(payment = it) }
                Note(when (d.payment) {
                    BillPayment.AUTOMATIC -> if (payerName != null) "Recorded from $payerName on each due day, with nothing to tick." else "Choose Paid from so Trekk can record each instalment on its due day."
                    BillPayment.ON_CHECK -> "Tick it in Bills when you pay. That records the payment${payerName?.let { " from $it" } ?: ""}."
                    BillPayment.REMINDER -> "Tick it in Bills to mark it paid. No transaction is recorded (use this if your bank alert already logs the payment)."
                })
                if (d.running) Note("The amount changes every month, so it is ticked by hand.")
            }
            FormRow(Modifier.clickable(role = Role.Button, onClick = pick)) {
                if (d.logo == null) IconBadge(R.drawable.ic_image, size = 36.dp) else Logo(d.logo, 36.dp)
                Column(Modifier.weight(1f)) { Text("Cover image", style = F.body, color = c.text); Note(if (d.logo == null) "Optional" else "Tap to change") }
                Icon(painterResource(R.drawable.ic_chevron_right), null, Modifier.size(20.dp), c.muted)
            }
            if (d.logo != null) ActionRow("Remove cover image", c.error) { d = d.copy(logo = null) }
        }
    }
    if (discarding) Ask(if (editing == null) "Discard this plan?" else "Discard your changes?", "What you typed isn't saved yet.", "Discard", close = { discarding = false }) {
        prefs.edit().remove(draftKey(editing?.id)).apply()
        ui.close(screen)
    }
}

@Composable
private fun Small(title: String, icon: Int? = null, onClick: () -> Unit) = Row(Modifier.clip(CircleShape).clickable(role = Role.Button, onClick = onClick).padding(8.dp, 6.dp), Arrangement.spacedBy(4.dp), Alignment.CenterVertically) {
    if (icon != null) Icon(painterResource(icon), null, Modifier.size(16.dp), c.amber)
    Text(title, style = F.caption.semi, color = c.amber)
}

@Composable
private fun Boxed(title: String, modifier: Modifier = Modifier, content: @Composable () -> Unit) = Column(modifier, Arrangement.spacedBy(6.dp)) {
    Note(title)
    Box(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(c.raised).heightIn(min = 48.dp).padding(horizontal = 12.dp, vertical = 6.dp), Alignment.CenterStart) { content() }
}

@Composable
private fun Expander(title: String, open: Boolean, onClick: () -> Unit) = FormRow(Modifier.clickable(role = Role.Button, onClick = onClick).semantics { stateDescription = if (open) "Expanded" else "Collapsed" }) {
    Text(title, Modifier.weight(1f), style = F.body, color = c.text)
    Icon(painterResource(if (open) R.drawable.ic_keyboard_arrow_down else R.drawable.ic_chevron_right), null, Modifier.size(20.dp), c.apricot)
}

/** Rounded tiles: "3 / mo · 0%", "6 / months", and one for any other length. */
@Composable
private fun Tenures(d: LoanDraft, onSelect: (Int) -> Unit) {
    val options = d.provider.tenures.let { all -> all.filter { it <= 24 || all.size <= 6 } }
    val free = d.rule?.freeTenures.orEmpty()
    var choosing by remember { mutableStateOf(false) }
    @Composable fun Tile(on: Boolean, label: String, below: String, isFree: Boolean, onClick: () -> Unit, top: @Composable () -> Unit) =
        Column(Modifier.size(74.dp).clip(RoundedCornerShape(18.dp)).background(if (on) c.actionFill else c.raised).clickable(role = Role.RadioButton, onClick = onClick).clearAndSetSemantics { contentDescription = label; selected = on; role = Role.RadioButton; onClick { onClick(); true } },
            Arrangement.Center, Alignment.CenterHorizontally) {
            top()
            Text(below, style = F.caption.semi, color = if (on) c.onAction else if (isFree) c.income else c.muted, maxLines = 1)
        }
    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(12.dp).semantics { selectableGroup() }, Arrangement.spacedBy(8.dp)) {
        for (n in options) {
            val on = n == d.tenure
            Tile(on, plural(n, "month") + if (n in free) ", no charges" else "", if (n in free) "mo · 0%" else "months", n in free, { onSelect(n) }) { Text("$n", style = F.title2.bold, color = if (on) c.onAction else c.text) }
        }
        val custom = d.tenure !in options
        Box {
            Tile(custom, "Custom length" + if (custom) ", ${plural(d.tenure, "month")}" else "", if (custom) "months" else "Custom", false, { choosing = true }) {
                if (custom) Text("${d.tenure}", style = F.title2.bold, color = c.onAction) else Icon(painterResource(R.drawable.ic_edit_square), null, Modifier.size(24.dp), c.text)
            }
            DropdownMenu(choosing, { choosing = false }, Modifier.heightIn(max = 420.dp), containerColor = c.card, shape = RoundedCornerShape(16.dp)) {
                for (n in 1..60) DropdownMenuItem({ Text(plural(n, "month"), style = F.subhead, color = if (n == d.tenure) c.apricot else c.text) }, { choosing = false; onSelect(n) })
            }
        }
    }
}

@Composable
private fun Charges(d: LoanDraft, worked: LoanDraft.Plan?, tax: Int, set: (LoanDraft) -> Unit) {
    val rule = d.rule
    val own = rule != null && (d.editingRate || !d.usesRule)
    fun percent(points: Int) = Money.plain(points.toLong()) + "%"
    @Composable fun Line(icon: Int, text: String, note: String? = null, good: Boolean = false) = FormRow {
        Icon(painterResource(icon), null, Modifier.size(22.dp), if (good) c.income else c.accentIcon)
        Column { Text(text, style = F.body, color = c.text); if (note != null) Note(note) }
    }
    Section("Charges", when {
        rule == null -> "Trekk has no sourced rate for this provider. Enter the charges from your checkout or statement."
        d.usesRule -> "Default from ${rule.id}, ${rule.sourceDate}. An estimate until you enter your lender's figures."
        else -> "Your own rate. Still an estimate until you enter your lender's figures."
    }, { Small(if (own) "Use default" else "Change rate") { set(if (own) d.withRule() else d.copy(editingRate = true)) } }) {
        when {
            d.isFree && !d.editingRate -> Line(R.drawable.ic_check, "No charges at this tenure", good = true)
            rule != null && d.usesRule && !d.editingRate -> Line(R.drawable.ic_percent, "${percent(rule.monthlyRateBasisPoints)} a month" + if (rule.taxBasisPoints > 0) " + ${percent(rule.taxBasisPoints)} SST on the fee" else "",
                worked?.let { "${Money.format(it.charges.totalSen)} charges on this plan" })
            rule == null && d.mode == ChargeMode.NONE && !d.editingRate -> Line(R.drawable.ic_check, "No charges entered", "Tap Change rate if your checkout shows a fee or profit rate.", true)
            else -> {
                SegmentRow(ChargeMode.entries, d.mode, { it.title }) { set(d.withMode(it)) }
                if (d.mode != ChargeMode.NONE) {
                    LabelRow(if (d.mode == ChargeMode.PER_MONTH) "Rate per month (%)" else "Rate per year (%)") { Input(d.rate, "0.00", keyboard = KeyboardType.Decimal, label = "Rate") { set(d.withRate(Money.limitDecimals(it))) } }
                    if (tax > 0) ValueRow("Tax on the fee", percent(tax))
                }
                if (worked != null && worked.charges.totalSen > 0) ValueRow("Worked-out charges", Money.format(worked.charges.totalSen))
            }
        }
    }
}

// MARK: Compare rates

/** Ranks the providers with a sourced rule by total cost. The others are listed, never with invented numbers. */
@Composable
private fun ComparePage(draft: () -> LoanDraft, setAmount: (String) -> Unit, setTenure: (Int) -> Unit, pick: (PayLaterProvider) -> Unit) {
    val ui = LocalUi.current
    val screen = LocalScreen.current
    val d = draft()
    val choose = { p: PayLaterProvider -> pick(p); ui.close(screen) }
    @Composable fun Line(p: PayLaterProvider, note: String? = null, right: @Composable () -> Unit = {}, cheapest: Boolean = false, onClick: (() -> Unit)?) =
        FormRow(if (onClick != null) Modifier.clickable(role = Role.Button, onClick = onClick) else Modifier) {
            ProviderBadge(p, size = 36.dp)
            Column(Modifier.weight(1f)) {
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) { Text(p.title, style = F.subhead.semi, color = c.text); if (cheapest) Text("Cheapest", style = F.caption2.semi, color = c.income) }
                if (note != null) Note(note)
            }
            right()
        }
    Page("Compare rates", gap = 22.dp) {
        item { HeroAmount("Amount financed", d.amount, setAmount) }
        item { Section("Tenure (months)") { Chips((listOf(3, 6, 12, 24, 36) + d.tenure).distinct(), d.tenure, { "$it" }, onSelect = setTenure) } }
        val sen = d.financedSen
        if (sen == null) item { Empty("Enter an amount above", R.drawable.ic_function, "Trekk ranks providers by total cost so you can pick the cheapest plan.") }
        else {
            item {
                val ranked = PayLaterRule.all.filter { d.tenure in it.tenures }.map { rule ->
                    rule.provider to PayLaterMath.estimatedCharges(sen, d.tenure, rule.monthlyRateBasisPoints, rule.taxBasisPoints, d.tenure in rule.freeTenures).totalSen
                }.sortedWith(compareBy({ it.second }, { it.first.title }))
                Section("Ranked by total cost", "Estimates from each provider's published rate (${PayLaterRule.all.joinToString("; ") { it.sourceDate }}). Your checkout may differ.") {
                    ranked.forEachIndexed { i, (p, charges) ->
                        Line(p, "${Money.format(PayLaterMath.split(sen + charges, d.tenure).first())}/mo · ${if (charges == 0L) "no charges" else "${Money.format(charges)} charges"}", {
                            Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(3.dp)) { Text(Money.format(sen + charges), style = F.subhead.semi, color = c.text); KindTag(AmountKind.ESTIMATE) }
                        }, i == 0) { choose(p) }
                    }
                    for (rule in PayLaterRule.all) if (d.tenure !in rule.tenures) Line(rule.provider, right = { Note("No ${d.tenure}-month plan") }, onClick = null)
                }
            }
            item {
                Section("Check at checkout", "Trekk has no published rate for these, so it doesn't rank them. Pick one and enter the charges your checkout shows.") {
                    for (p in PayLaterProvider.entries) if (p.rule == null) Line(p, right = { Note("Rate not sourced") }) { choose(p) }
                }
            }
        }
    }
}

// MARK: Running balance

/** This month's bill for a running balance, or changes to one. */
@Composable
fun StatementForm(accountId: String, editing: Purchase? = null) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val today = Ledger.today()
    val previous = remember { editing ?: book.purchases.filter { it.accountId == accountId && !it.isCharge }.maxByOrNull { it.purchasedAt } }
    var amount by remember { mutableStateOf(editing?.let { Money.plain(it.agreedTotalSen) }.orEmpty()) }
    var due by remember { mutableStateOf(editing?.schedule?.firstOrNull()?.due ?: maxOf((previous?.schedule?.firstOrNull()?.due ?: today).plusMonths(1), today)) }
    var payer by remember { mutableStateOf(if (previous != null) previous.paidFromAccountId else book.payable.firstOrNull()?.id) }
    FormPage(if (editing == null) "Add this month's bill" else "Edit bill", if (editing == null) "Add" else "Save", {
        val sen = Money.parse(amount)
        if (sen == null) ui.problem = "Couldn't save" to Money.problem(amount) else ui.save { addStatement(accountId, sen, due, payer, previous?.tracksInBills ?: true, previous?.paymentMode ?: BillPayment.ON_CHECK, editing) }
    }) {
        HeroAmount("Bill amount", amount, { amount = it })
        Section(footer = "Copy this month's bill from the provider's app. It shows in Bills and counts as spending when you pay it.") {
            DateRow("Due date", due) { due = it }
            PayerChips(payer) { payer = it }
        }
    }
}

// MARK: Can I afford it?

/** Days in a row as "3 Feb – 9 Feb". */
private fun ranges(days: List<LocalDate>): List<String> {
    val found = mutableListOf<Pair<LocalDate, LocalDate>>()
    for (day in days) if (found.lastOrNull()?.second?.plusDays(1) == day) found[found.lastIndex] = found.last().first to day else found += day to day
    return found.map { (a, b) -> if (a == b) a.dayText else "${a.dayText} – ${b.dayText}" }
}

@Composable
fun AffordPage() {
    val ui = LocalUi.current
    val book = LocalBook.current
    val today = Ledger.today()
    var price by remember { mutableStateOf("") }
    var provider by remember { mutableStateOf(PayLaterProvider.SPAYLATER) }
    var tenure by remember { mutableIntStateOf(3) }
    var fees by remember { mutableStateOf("") }
    var rate by remember { mutableStateOf("") }
    var shopeeZero by remember { mutableStateOf(false) }
    var firstDue by remember { mutableStateOf(today.plusMonths(1)) }
    val buffer = book.setting(MoneySetting.buffer)
    val essential = book.setting(MoneySetting.essential)
    val cash = remember(book) { CashForecast.cashBalanceSen(book.accounts, book.transactions) }
    val events = remember(book, today) { CashForecast.events(today, today.plusDays(800), book.recurring, book.subscriptions, book.ledger) }
    val proposal = Proposal(Money.parse(price) ?: 0, provider, tenure, fees.takeIf { it.isNotBlank() }?.let(::optionalSen), optionalSen(rate)?.coerceAtMost(1_000_000)?.toInt() ?: 0, shopeeZero, firstDue)
    val result = remember(proposal, events, cash, buffer, essential) { Affordability(proposal, today, cash, CashForecast.cashAccounts(book.accounts).isNotEmpty(), events, essential, buffer) }
    val settings = { ui.push(form = true) { CashForm() } }

    Page("Can I afford it?", gap = 22.dp) {
        item {
            Section("Proposed instalment") {
                LabelRow("Price") { MoneyInput(price, label = "Price") { price = it } }
                Picker("Provider", PayLaterProvider.entries, provider, { it.title }) { provider = it }
                Chips((provider.tenures + tenure).distinct().sorted(), tenure, { "$it mo" }, detail = { if (it in provider.rule?.freeTenures.orEmpty()) "0%" else null }) { tenure = it }
                Picker("Other length", (1..60).toList(), tenure, { plural(it, "month") }) { tenure = it }
                LabelRow("Checkout fees") { MoneyInput(fees, hint = "Optional", label = "Checkout fees") { fees = it } }
                if (provider == PayLaterProvider.CUSTOM && fees.isBlank()) LabelRow("Rate per month (%)") { Input(rate, "1.50", keyboard = KeyboardType.Decimal, label = "Rate per month") { rate = Money.limitDecimals(it) } }
                if (provider == PayLaterProvider.SPAYLATER && tenure == 3 && fees.isBlank()) SwitchRow("Shopee marketplace checkout (0% profit)", shopeeZero) { shopeeZero = it }
                DateRow("First due date", firstDue) { firstDue = it }
            }
        }
        item {
            Section("Your numbers", "PayLater available limits are never treated as proof that you can afford a purchase.") {
                ValueRow("Cash buffer", Money.format(buffer), onClick = settings)
                ValueRow("Essential spending / month", Money.format(essential), onClick = settings)
                ValueRow("Cash now", Money.format(cash))
                ValueRow("Existing PayLater debt", Money.format(book.ledger.outstandingSen))
            }
        }
        item {
            Section("Result") {
                Column(Modifier.padding(16.dp, 14.dp).semantics { liveRegion = LiveRegionMode.Polite }, Arrangement.spacedBy(8.dp)) {
                    Text(result.verdict.title, style = F.title2.bold, color = when (result.verdict) { Verdict.AFFORDABLE -> c.income; Verdict.TIGHT -> c.amber; Verdict.SHORTFALL -> c.error; Verdict.UNKNOWN -> c.muted })
                    for (reason in result.reasons) Text(reason, style = F.subhead, color = c.text)
                }
            }
        }
        if (proposal.priceSen > 0) {
            item {
                Section("Payment schedule") {
                    FormRow {
                        Text("Extra cost", Modifier.weight(1f), style = F.subhead.semi, color = c.text)
                        KindTag(if (result.feesAreEstimate) AmountKind.ESTIMATE else AmountKind.CONFIRMED)
                        Text(Money.format(result.extraCostSen), style = F.subhead.semi, color = c.text)
                    }
                    for (line in result.schedule) ValueRow("${line.number}. ${line.due.short}", Money.format(line.amountSen))
                }
            }
            item {
                Section("Cash forecast with this purchase", "Runs to a month after the last instalment. Possible late fees are not included.") {
                    result.withProposal.lowest.let { ValueRow("Lowest balance", "${Money.format(it.balanceSen)} on ${it.date.dayText}") }
                    val low = ranges(result.withProposal.bufferBreaches)
                    if (low.isEmpty()) FormText("Never below your buffer in this forecast.", c.income) else for (range in low.take(5)) FormText("Below buffer: $range", c.warning)
                }
            }
            item {
                Section("Effect on future months", "PayLater instalments due each month: now → with this purchase. Each instalment counts as spending in the month you pay it.") {
                    ValueRow("Total to repay", Money.format(proposal.priceSen + result.extraCostSen))
                    val first = result.schedule.first()
                    book.budgets.find { it.categoryId == null }?.let { BudgetPlan.status(it, today, book.confirmed) }?.takeIf { !it.isRestDay }?.let { ValueRow("Overall budget left ${it.`when`}", Money.format(it.remainingSen - if (first.due in it) first.amountSen else 0)) }
                    for (month in book.ledger.monthlyCommitments(first.due, result.schedule.size)) {
                        val have = month.confirmedSen + month.estimatedSen
                        ValueRow(month.month.show("MMM yyyy"), "${Money.format(have)} → ${Money.format(have + result.schedule.filter { YearMonth.from(it.due) == month.month }.sumOf { it.amountSen })}")
                    }
                }
            }
        }
        item { ExplainCard(listOf(result.verdict.title) + result.reasons) }
    }
}

// MARK: Spending insights

/** Plain words for the figures above it. Trekk does every calculation; the phone's model only rewords. */
@Composable
fun ExplainCard(facts: List<String>) {
    val status by LocalAi.status.collectAsState()
    val scope = rememberCoroutineScope()
    var text by remember(facts) { mutableStateOf<String?>(null) }
    var busy by remember(facts) { mutableStateOf(false) }
    var failed by remember(facts) { mutableStateOf(false) }
    LaunchedEffect(Unit) { LocalAi.check() }
    if (status != LocalAi.Status.READY) return
    Column(Modifier.card(18.dp).fillMaxWidth().padding(16.dp).semantics { liveRegion = LiveRegionMode.Polite }, Arrangement.spacedBy(8.dp)) {
        Text("Explain with on-device AI", style = F.subhead.semi, color = c.text)
        val shown = text
        if (shown != null) { Text(shown, style = F.subhead, color = c.text); Note("AI wording. Check it against the figures above.") }
        else {
            Note("Runs on this phone. It only rewords the figures above.")
            BigButton(if (busy) "Reading…" else "Explain", enabled = !busy, fill = c.raised, color = c.text) {
                busy = true; failed = false
                scope.launch { text = LocalAi.explain(facts); failed = text == null; busy = false }
            }
            if (failed) Note("Couldn't create an explanation. The figures above are unaffected.")
        }
    }
}

@Composable
fun InsightsPage() {
    val book = LocalBook.current
    val today = Ledger.today()
    val result = remember(book, today) {
        SpendingInsights.build(book.transactions, book.categories, CashForecast.events(today, today.plusDays(30), book.recurring, book.subscriptions, book.ledger),
            book.forecast(today).takeIf { CashForecast.cashAccounts(book.accounts).isNotEmpty() }, today)
    }
    Page("Spending insights") {
        if (result.insights.isEmpty()) item { Text("No patterns stand out yet.", style = F.subhead, color = c.muted) }
        items(result.insights) { insight ->
            Column(Modifier.card(18.dp).fillMaxWidth().padding(16.dp), Arrangement.spacedBy(8.dp)) {
                Text(insight.title, Modifier.semantics { heading() }, style = F.headline, color = c.text)
                for (figure in insight.figures) Text(figure, style = F.subhead, color = c.text)
                Text(insight.period, style = F.caption.semi, color = c.apricot)
                for (note in insight.assumptions) Note(note)
            }
        }
        if (result.notEnoughData.isNotEmpty()) {
            item { Heading("Not enough data yet") }
            item { Column(Modifier.card(18.dp).fillMaxWidth().padding(16.dp), Arrangement.spacedBy(6.dp)) { for (line in result.notEnoughData) Text(line, style = F.subhead, color = c.muted) } }
        }
        item { ExplainCard(result.insights.flatMap { listOf(it.title) + it.figures + "Period: ${it.period}" + it.assumptions } + result.notEnoughData.map { "Not enough data: $it" }) }
    }
}
