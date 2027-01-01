package com.amiryzat.trekk.ui

import android.content.Context
import android.content.SharedPreferences
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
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
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.io.IOException
import java.time.LocalDate
import java.time.YearMonth

// MARK: Draft on this phone, so a form closed by the system loses nothing. Cleared on Add, Save and Discard.

private fun draftKey(id: String?) = "trekk.loanFormDraft." + (id ?: "new")

private fun LoanDraft.json() = JSONObject().put("running", running).put("provider", provider.name).put("item", item).put("merchant", merchant).put("purchased", purchased.toString())
    .putOpt("category", category.categoryId).putOpt("subcategory", category.subcategoryId).putOpt("detail", category.detail).put("amount", amount).put("discount", discount).put("down", down).putOpt("downFrom", downFrom).putOpt("payer", payer).put("tenure", tenure).put("firstDue", firstDue.toString())
    .put("mode", mode.name).put("rate", rate).put("ownCharges", ownCharges).put("monthly", monthly).put("first", first).put("total", total)
    .put("eachMonth", eachMonth).put("rows", JSONArray(rows.map { JSONArray(listOf(it.first.toString(), it.second)) })).put("paidBefore", paidBefore).put("tracks", tracks).put("payment", payment.name).putOpt("logo", logo).put("quantity", quantity).put("at", System.currentTimeMillis()).toString()

private fun SharedPreferences.loanDraft(id: String?): LoanDraft? = getString(draftKey(id), null)?.let { text ->
    try {
        JSONObject(text).run {
            if (!FormDraft.isFresh(optLong("at"))) return null
            fun id(name: String) = if (has(name)) getString(name) else null
            fun day(name: String) = LocalDate.parse(getString(name))
            LoanDraft(getBoolean("running"), PayLaterProvider.valueOf(getString("provider")), getString("item"), getString("merchant"), day("purchased"), CategoryPick(id("category"), id("subcategory"), id("detail")), getString("amount"),
                getString("discount"), getString("down"), id("downFrom"), id("payer"), getInt("tenure"), day("firstDue"), ChargeMode.valueOf(getString("mode")), getString("rate"), optBoolean("ownCharges", true),
                getString("monthly"), getString("first"), getString("total"), getBoolean("eachMonth"),
                getJSONArray("rows").let { rows -> List(rows.length()) { i -> rows.getJSONArray(i).let { LocalDate.parse(it.getString(0)) to it.getString(1) } } },
                getString("paidBefore"), getBoolean("tracks"), BillPayment.valueOf(getString("payment")), id("logo"), quantity = optInt("quantity", 1))
        }
    } catch (_: Exception) { null } // written by another version: start fresh
}

// MARK: The form

/** "Loans & BNPL": a new plan or running balance, or a change to [saved]. [accountId] is the provider it was opened from. */
@Composable
fun LoanForm(saved: Purchase? = null, accountId: String? = null, running: Boolean = false) {
    // One order of the plan, as it is typed in. [saved] is all of them.
    val editing = remember { saved?.single }
    val ui = LocalUi.current
    val screen = LocalScreen.current
    val book = LocalBook.current
    val today = Ledger.today()
    val prefs = ui.settings
    val original = remember { editing?.let { book[Kinds.payLaterAccounts][it.accountId]?.provider ?: PayLaterProvider.CUSTOM } }
    val start = remember {
        if (editing != null) LoanDraft.editing(editing, original!!).copy(quantity = saved!!.count)
        else {
            val provider = accountId?.let { book[Kinds.payLaterAccounts][it]?.provider } ?: PayLaterProvider.SPAYLATER
            val tenure = provider.offered(3)
            LoanDraft(provider = provider, tenure = tenure, purchased = today, firstDue = LoanDraft.firstDue(provider, today, tenure, book.payLaterAccounts, accountId),
                category = CategoryPick(book.categories.find { CategoryRules.categoryKey(it.name) == CategoryRules.categoryKey("Shopping") }?.id),
                payer = book.payable.find { it.provider != Provider.CREDIT_CARD }?.id).usual().withRunning(running)
        }
    }
    var d by remember {
        mutableStateOf(prefs.loanDraft(editing?.id)?.let { it.copy(running = it.running && editing == null, original = original, category = it.category.takeIf { pick -> book.category(pick.categoryId) != null } ?: CategoryPick(),
            payer = it.payer?.takeIf { id -> book.account(id) != null }, downFrom = it.downFrom?.takeIf { id -> book.account(id) != null }) } ?: start)
    }
    val typed = if (editing == null) d.amount.isNotBlank() || (d.item.isNotBlank() && d.item != start.item) else d != start
    val key = draftKey(editing?.id)
    SideEffect { screen?.endDraft = { prefs.edit().remove(key).apply() } }
    LaunchedEffect(d) {
        if (screen?.closing != true) {
            prefs.edit().apply { if (typed) putString(key, d.json()) else remove(key) }.apply()
        }
    }
    var discarding by remember { mutableStateOf(false) }
    val close = { if (typed) discarding = true else ui.close(screen) }
    BackHandler(typed && ui.stack.lastOrNull() === screen, close)
    /** New plans follow the provider's cycle; an edited plan keeps its dates. */
    fun LoanDraft.suggested() = LoanDraft.firstDue(provider, purchased, tenure, book.payLaterAccounts, accountId)
    fun LoanDraft.dated() = if (editing != null) this else withFirstDue(suggested())

    /** Instalments of the saved plan that were paid or ticked after tracking began. */
    val settled = remember(book, editing) { editing?.let { old -> book.ledger.lines(old.id).filter { it.remainingSen == 0L && it.number > old.paidBeforeCount }.map { it.number } }.orEmpty().toSet() }
    val plan = remember(d, today, settled) { d.plan(editing, today, settled) }
    val worked = remember(d) { d.worked(editing) }
    // A lender's total decides what is paid each month.
    val shown = if (d.total.isBlank()) worked else plan.takeIf { it.problem == null }
    var listing by remember { mutableStateOf(false) }
    val context = LocalContext.current
    val scope = rememberCoroutineScope() // ends with the form
    /** The user chose the category, or the plan has one, so what is typed or shown doesn't change it. */
    var ownCategory by rememberSaveable { mutableStateOf(editing != null || d.category != start.category) }
    /** What it is while the name says nothing: Shopping, or what the model read in the picture. */
    var unnamed by remember { mutableStateOf(start.category) }
    /** The category a name points to, from what the user chose before or from its words. Other is no answer. */
    fun known(name: String) = AlertPipeline.suggestCategory(name, book.transactions, book.categories)
        ?.takeIf { pick -> book.category(pick.categoryId)?.let { CategoryRules.categoryKey(it.name) != CategoryRules.categoryKey(CategoryRules.other) } == true }
    /** When the name says nothing, the model on the phone looks at the picture and the name. */
    suspend fun look(picture: String?) {
        fun open() = editing == null && !d.running && !ownCategory && known(d.item) == null
        if (!open()) return
        val pick = LocalAi.category(d.item, picture, book.categories) ?: return
        if (open()) { d = d.copy(category = pick); unnamed = pick }
    }
    LaunchedEffect(d.item) { if (!d.running && !ownCategory) d = d.copy(category = known(d.item) ?: unnamed) }
    val chooser = rememberPictureChooser(CropUse.LOGO) { d = d.copy(logo = it); scope.launch { look(it) } }
    var reading by remember { mutableStateOf(false) }
    /** What came of the screenshots, and whether that is a problem. */
    var note by remember { mutableStateOf<Pair<String, Boolean>?>(null) }
    /** More than one plan was found, so the user says which one. */
    var found by remember { mutableStateOf(emptyList<TikTokPlan>()) }
    /** Above 0 while the cards arrive after screenshots filled the form in. */
    var fills by remember { mutableIntStateOf(0) }
    // Back to 0, or a card that leaves and returns would arrive again.
    LaunchedEffect(fills) { if (fills > 0) { delay(1500); fills = 0 } }
    fun fill(plan: TikTokPlan) {
        if (editing != null) {
            val (new, text) = d.corrected(plan, editing, settled, today)
            d = new; note = text to false; fills++
            return
        }
        val pick = plan.name?.let(::known)
        val (new, check) = d.filled(plan, pick, today) { bought, tenure -> LoanDraft.firstDue(PayLaterProvider.TIKTOK, bought, tenure, book.payLaterAccounts, accountId) }
        d = new
        // Words that say nothing: the model on the phone reads the name, and the picture if there is one.
        if (pick == null) scope.launch { look(d.logo) }
        fills++
        note = "Filled in. Check: ${check.joinToString(", ")}." to false
    }
    val screenshots = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia(10)) { chosen ->
        if (chosen.isNotEmpty() && !reading) {
            reading = true; note = null
            scope.launch {
                // The cap is for the older picker, which ignores it.
                var result = try { TikTokParser.read(chosen.take(10).map { ReceiptOcr.text(context, it) }) } catch (_: IOException) { null }
                result = result?.let { r -> r.copy(plans = r.plans.map { plan -> plan.copy(shortName = plan.name?.let { LocalAi.productName(it) }) }) }
                reading = false
                if (editing != null) result = result?.let { r -> if (r.problem != null) r else r.plans.filter { it.mayBe(editing) }.let { its -> if (its.isEmpty()) TikTokParser.Result(problem = TikTokProblem.OTHER_PLAN) else r.copy(plans = its) } }
                // The user went on to a running balance meanwhile.
                if (!d.running) when {
                    result == null -> note = "An image couldn't be opened. Try again." to true
                    result.problem != null -> note = result.problem.text to true
                    result.plans.size == 1 -> fill(result.plans.single())
                    else -> found = result.plans
                }
            }
        }
    }

    val asking = rememberAsking()
    fun save() {
        fun no(spot: Spot, text: String) { asking.ask(spot, text) }
        val sen = d.financedSen ?: return no(Spot.AMOUNT, if (d.running) "Enter this month's bill." else "Enter the amount financed.")
        if (d.tracks && d.payment == BillPayment.AUTOMATIC && d.payer == null) return no(Spot.ACCOUNT, PayLaterProblem.NEEDS_PAYER)
        val done = { _: Any? -> ui.close(screen) }
        if (d.running) return ui.write(then = done) { createRunningBalance(d.item.ifBlank { d.provider.title }, d.provider, sen, d.firstDue, d.payer, d.tracks, d.payment, d.logo) }
        val off = optionalSen(d.discount)
        val down = optionalSen(d.down)
        if (off == null || down == null) return no(if (off == null) Spot.DISCOUNT else Spot.DOWN, "Enter the discount and down payment as amounts.")
        if (plan.problem != null) return no(Spot.SCHEDULE, plan.problem)
        ui.write(then = done) {
            val account = when {
                editing != null && d.provider == original -> editing.accountId
                accountId != null && this.book[Kinds.payLaterAccounts][accountId]?.provider == d.provider -> accountId
                else -> payLaterAccountId(d.provider, d.firstDue)
            }
            savePurchase((editing ?: Purchase(accountId = account, purchasedAt = now, createdAt = now, updatedAt = now)).copy(accountId = account, item = d.item.ifBlank { d.provider.title }, merchant = d.merchant,
                // The time of day only changes with the date.
                purchasedAt = (editing?.purchasedAt ?: now).takeIf { Ledger.day(it) == d.purchased } ?: d.purchased.startMs,
                originalPriceSen = sen + off + down, discountSen = off, downPaymentSen = down, downPaymentAccountId = d.downFrom.takeIf { down > 0 },
                feesSen = plan.charges.feeSen, taxSen = plan.charges.taxSen, method = plan.method, schedule = plan.schedule, tenure = plan.schedule.size, chargeMode = d.mode,
                // Kept with typed amounts too, so that the form opens again as it was saved.
                ruleId = d.rule?.id.takeIf { plan.method == AmountMethod.ESTIMATE && d.mode != ChargeMode.NONE && d.isUsual }, monthlyRateBasisPoints = d.rateBasisPoints.takeIf { d.mode != ChargeMode.NONE },
                taxBasisPoints = d.taxBasisPoints(editing).takeIf { d.mode != ChargeMode.NONE },
                paidFromAccountId = d.payer, paidBeforeCount = minOf(d.paidCount, plan.schedule.size), tracksInBills = d.tracks, paymentMode = d.payment, logo = d.logo).with(d.category).times(d.quantity))
            if (d.tracks && d.payment == BillPayment.AUTOMATIC) payDueInstalments()
        }
    }

    FormPage(if (editing == null) "Loans & BNPL" else "Edit plan", if (editing == null) "Add" else "Save", ::save, close = close) {
        if (editing == null) Segments(listOf(false, true), d.running, { if (it) "Running balance" else "Instalment plan" }) { d = d.withRunning(it) }
        Arriving(fills, 0) {
            Asked(asking, Spot.AMOUNT, d.amount, centered = true) { HeroAmount(if (d.running) "Bill amount" else if (d.quantity > 1) "Amount per order" else "Amount financed", d.amount, { d = d.copy(amount = it) }) {
                val charges = plan.charges.totalSen * d.quantity
                if (!d.running && plan.problem == null) {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                        Fit("${Money.format(plan.monthlySen * d.quantity)} a month · ${plural(plan.schedule.size, "month")}", F.subhead, c.muted, Modifier.weight(1f, false))
                        // A lender's total may have its fee inside.
                        if (charges > 0 || d.total.isBlank()) Tag(if (charges == 0L) "No charges" else "${Money.format(charges)} charges", if (charges == 0L) c.income else c.financialHighlight)
                    }
                    if (plan.method == AmountMethod.ESTIMATE && charges > 0) KindTag(AmountKind.ESTIMATE)
                }
            } }
        }
        if (!d.running && (editing == null || d.provider == PayLaterProvider.TIKTOK)) Section {
            ActionRow(if (editing == null) "Fill in from TikTok screenshots" else "Update from TikTok screenshots", icon = symbolIcon("photo.on.rectangle"), enabled = !reading) { screenshots.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }
            Column(Modifier.semantics { liveRegion = LiveRegionMode.Polite }) {
                if (reading) LoadingRow("Reading screenshots…")
                note?.let { (text, isProblem) -> FormText(text, if (isProblem) c.warning else c.muted) }
            }
        }
        Arriving(fills, 1) {
            Section("Provider") {
                Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(12.dp, 10.dp).semantics { selectableGroup() }, Arrangement.spacedBy(8.dp)) {
                    for (p in PayLaterProvider.entries) {
                        val on = p == d.provider
                        Row(Modifier.inSight(on).choiceBackground(on, CircleShape, c.raised).clickable(role = Role.RadioButton) { if (!on) d = d.withProvider(p, editing).dated() }.semantics { selected = on }.heightIn(min = 44.dp).padding(start = 8.dp, end = 14.dp, top = 6.dp, bottom = 6.dp),
                            Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                            ProviderBadge(p, size = 28.dp, selected = on)
                            Text(p.title, style = F.subhead.semi, color = if (on) c.onSelected else c.text)
                        }
                    }
                }
            }
        }
        if (d.running) Section("Name") { NameRow(chooser, d.logo, { d = d.copy(logo = it) }, d.item, "e.g. Grab PayLater") { d = d.copy(item = it) } }
        if (d.running) Section("Bill", "Add a new bill each month. It counts as spending when you pay it.") { DateRow("Due date", d.firstDue) { d = d.withFirstDue(it, editing) } }
        else {
            Arriving(fills, 2) {
                Section("Purchase") {
                    NameRow(chooser, d.logo, { d = d.copy(logo = it) }, d.item, "e.g. iPhone 15") { d = d.copy(item = it) }
                    QuantityRow(d.quantity) { d = d.copy(quantity = it) }
                    if (!d.provider.isOwnShop || d.merchant.isNotEmpty()) InputRow(d.merchant, "Merchant (optional)") { d = d.copy(merchant = it) }
                    CategoryPicker(d.category) { d = d.copy(category = it); ownCategory = true }
                    DateRow("Purchase date", d.purchased) { d = d.copy(purchased = it).dated() }
                    if (d.isLender || d.discount.isNotEmpty()) Asked(asking, Spot.DISCOUNT, d.discount) { LabelRow("Discount") { MoneyInput(d.discount, label = "Discount") { d = d.copy(discount = it) } } }
                    if (d.isLender || d.down.isNotEmpty()) Asked(asking, Spot.DOWN, d.down) { LabelRow("Down payment") { MoneyInput(d.down, label = "Down payment") { d = d.copy(down = it) } } }
                    if ((optionalSen(d.down) ?: 0) > 0) AccountPicker("Down payment from", book.payable, d.downFrom, "Not recorded") { d = d.copy(downFrom = it) }
                }
            }
            Arriving(fills, 3) {
                Section("Tenure") {
                    // Grab takes the first of several instalments at once, but not a plan of one.
                    Tenures(d) { n -> d = (d.firstDue == d.suggested()).let { follows -> d.withTenure(n, editing).let { if (follows) it.dated() else it } } }
                }
            }
            Arriving(fills, 4) {
                Charges(d, worked, d.taxBasisPoints(editing)) { d = it }
            }
            if (saved != null) Section("Saved cost") {
                ValueRow("Price", Money.format(saved.originalPriceSen))
                if (saved.discountSen > 0) ValueRow("Discount", Money.format(-saved.discountSen))
                if (saved.downPaymentSen > 0) ValueRow("Deposit", Money.format(-saved.downPaymentSen))
                if (saved.financedSen != saved.originalPriceSen) ValueRow("Financed", Money.format(saved.financedSen))
                if (saved.extraCostSen != 0L) ValueRow(if (saved.isEstimate) "Estimated fees" else "Fees", Money.format(saved.extraCostSen))
                ValueRow("Total to repay", Money.format(saved.totalRepaymentSen))
                Note(methodNote(saved), Modifier.padding(horizontal = 16.dp, vertical = 8.dp))
            }
            Arriving(fills, 5) {
                Section("Schedule") {
                    if (d.eachMonth) d.rows.forEachIndexed { i, (day, text) ->
                        fun set(row: Pair<LocalDate, String>) { d = d.copy(rows = d.rows.toMutableList().also { it[i] = row }) }
                        FormRow {
                            DateButton(day) { set(it to text) }
                            MoneyInput(text, Modifier.weight(1f), label = "Instalment ${i + 1}") { set(day to it) }
                        }
                    } else Column(Modifier.padding(16.dp, 12.dp), Arrangement.spacedBy(8.dp)) {
                        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                            Boxed(if (d.quantity > 1) "Monthly payment per order" else "Monthly payment", Modifier.weight(1f)) { MoneyInput(d.monthly, hint = shown?.let { Money.plain(it.monthlySen) } ?: "0.00", label = "Monthly payment") { d = d.withMonthly(it) } }
                            if (d.isLender || d.first.isNotEmpty()) Boxed("First payment", Modifier.weight(1f)) { MoneyInput(d.first, hint = shown?.schedule?.firstOrNull()?.let { Money.plain(it.amountSen) } ?: "0.00", label = "First payment") { d = d.copy(first = it) } }
                        }
                    }
                    Column(Modifier.padding(16.dp, 12.dp), Arrangement.spacedBy(8.dp)) {
                        Boxed("Instalments already paid") {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Input(d.paidBefore, "0", Modifier.weight(1f), KeyboardType.Number, label = "Instalments already paid") { d = d.copy(paidBefore = Money.wholeNumber(it).take(2)) }
                                Text("of ${d.tenure}", Modifier.padding(start = 8.dp), style = F.body, color = c.muted)
                            }
                        }
                        if (d.paidCount > 0) Note("No past transactions are created.")
                    }
                    DateRow("First payment date", d.firstDue) { d = d.withFirstDue(it, editing) }
                    Asked(asking, Spot.SCHEDULE, listOf(d.eachMonth, d.rows, d.monthly, d.first, d.total, d.firstDue, d.paidBefore)) { SwitchRow("Different amount each month", d.eachMonth) { d = d.withEachMonth(it, editing) } }
                    if (!d.eachMonth && (d.isLender || d.total.isNotEmpty())) LabelRow(if (d.quantity > 1) "Lender's total per order" else "Lender's total") { MoneyInput(d.total, hint = "Optional", label = "Lender's total") { d = d.copy(total = it) } }
                    if (plan.problem == null) {
                        ValueRow("Total payable", Money.format(plan.totalSen * d.quantity))
                        val last = plan.schedule.last()
                        if (plan.schedule.size > 1 && last.amountSen != plan.schedule[plan.schedule.size - 2].amountSen) ValueRow("Last one", Money.format(last.amountSen * d.quantity))
                        Expander("All ${plural(plan.schedule.size, "instalment")}", listing) { listing = !listing }
                        if (listing) {
                            for (line in plan.schedule) {
                                val paid = line.number <= d.paidCount || line.number in settled
                                DueRow(null, "Instalment ${line.number}", line.due.short + if (!paid && editing != null && line.due < today) " · billed" else "", false,
                                    Money.format(line.amountSen * d.quantity), Modifier.padding(horizontal = 16.dp), quiet = paid, paid = "Paid".takeIf { paid })
                            }
                        }
                    } else if (d.financedSen != null) FormText(plan.problem, c.warning)
                }
            }
        }
        Section("Paid from") { Asked(asking, Spot.ACCOUNT, d.payer) { AccountChips(book.payable, d.payer) { d = d.copy(payer = it) } } }
        Section("Payment") {
            SwitchRow("Track monthly in Bills", d.tracks) { d = d.copy(tracks = it) }
            if (d.tracks) PaymentChoice(if (d.running) listOf(BillPayment.ON_CHECK, BillPayment.REMINDER) else BillPayment.entries, d.payment, d.payer != null || d.payment != BillPayment.AUTOMATIC) { d = d.copy(payment = it) }
        }
    }
    if (found.isNotEmpty()) Choose("Which plan?", "", found.map { plan -> Triple("${plan.name ?: PayLaterProvider.TIKTOK.title} · ${Money.format(plan.totalSen)}", c.amber) { fill(plan) } }) { found = emptyList() }
    if (discarding) Ask(if (editing == null) "Discard this plan?" else "Discard your changes?", "What you typed isn't saved yet.", "Discard", close = { discarding = false }) {
        ui.close(screen)
    }
}

@Composable
private fun QuantityRow(value: Int, set: (Int) -> Unit) = FormRow {
    Text("Quantity", Modifier.weight(1f), style = F.body, color = c.text)
    @Composable fun Step(label: String, icon: Int, to: Int) = IconButton({ set(to) }, enabled = to in 1..99) {
        Icon(painterResource(icon), label, Modifier.size(20.dp), if (to in 1..99) c.text else c.muted.copy(alpha = 0.4f))
    }
    Step("One less", symbolIcon("minus.circle"), value - 1)
    Text("$value", Modifier.widthIn(min = 24.dp).semantics { contentDescription = "Quantity $value"; liveRegion = LiveRegionMode.Polite }, style = F.body, color = c.muted, textAlign = TextAlign.Center)
    Step("One more", symbolIcon("plus.circle"), value + 1)
}

/** Scrolls a strip of choices to the chosen one. */
@Composable
private fun Modifier.inSight(chosen: Boolean): Modifier {
    val view = remember { BringIntoViewRequester() }
    LaunchedEffect(chosen) { if (chosen) { withFrameNanos {}; view.bringIntoView() } }
    return bringIntoViewRequester(view)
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
        Column(Modifier.inSight(on).size(74.dp).choiceBackground(on, RoundedCornerShape(18.dp), c.raised).clickable(role = Role.RadioButton, onClick = onClick).clearAndSetSemantics { contentDescription = label; selected = on; role = Role.RadioButton; onClick { onClick(); true } },
            Arrangement.Center, Alignment.CenterHorizontally) {
            top()
            Text(below, style = F.caption.semi, color = if (on) c.onSelected else if (isFree) c.income else c.muted, maxLines = 1)
        }
    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(12.dp).semantics { selectableGroup() }, Arrangement.spacedBy(8.dp)) {
        for (n in options) {
            val on = n == d.tenure
            Tile(on, plural(n, "month") + if (n in free) ", no charges" else "", if (n in free) "mo · 0%" else if (n == 1) "month" else "months", n in free, { onSelect(n) }) { Text("$n", style = F.title2.bold, color = if (on) c.onSelected else c.text) }
        }
        val custom = d.tenure !in options
        Box {
            Tile(custom, "Custom length" + if (custom) ", ${plural(d.tenure, "month")}" else "", if (custom) "months" else "Custom", false, { choosing = true }) {
                if (custom) Text("${d.tenure}", style = F.title2.bold, color = c.onSelected) else Icon(painterResource(R.drawable.ic_edit_square), null, Modifier.size(24.dp), c.text)
            }
            DropdownMenu(choosing, { choosing = false }, Modifier.heightIn(max = 420.dp), containerColor = c.card, shape = RoundedCornerShape(16.dp)) {
                for (n in 1..60) DropdownMenuItem({ Text(plural(n, "month"), style = F.subhead, color = if (n == d.tenure) c.apricot else c.text) }, { choosing = false; onSelect(n) })
            }
        }
    }
}

@Composable
private fun Charges(d: LoanDraft, worked: LoanDraft.Plan?, tax: Int, set: (LoanDraft) -> Unit) = Section("Charges") {
    SegmentRow(d.modes, d.mode, { it.title }) { set(d.withMode(it)) }
    if (d.mode != ChargeMode.NONE) {
        LabelRow(if (d.mode == ChargeMode.PER_MONTH) "Rate per month (%)" else "Rate per year (%)") { Input(d.rate, "0.00", keyboard = KeyboardType.Decimal, label = "Rate") { set(d.withRate(Money.limitDecimals(it))) } }
        if (tax > 0) ValueRow("Tax on the fee", Money.plain(tax.toLong()) + "%")
        if (worked != null && worked.charges.totalSen > 0) ValueRow("Charges", Money.format(worked.charges.totalSen * d.quantity))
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
    val draft = rememberDraft("statement", editing?.id ?: accountId, editing)
    var amount by draft.keep("amount") { editing?.let { Money.plain(it.agreedTotalSen) }.orEmpty() }
    var due by draft.keep("due") { editing?.schedule?.firstOrNull()?.due ?: maxOf((previous?.schedule?.firstOrNull()?.due ?: today).plusMonths(1), today) }
    var payer by draft.keep("payer") { if (previous != null) previous.paidFromAccountId else book.payable.firstOrNull()?.id }
    val asking = rememberAsking()
    FormPage(if (editing == null) "Add this month's bill" else "Edit bill", if (editing == null) "Add" else "Save", {
        val sen = Money.parse(amount)
        if (sen == null) asking.ask(Spot.AMOUNT, Money.problem(amount)) else ui.save { addStatement(accountId, sen, due, payer, previous?.tracksInBills ?: true, previous?.paymentMode ?: BillPayment.ON_CHECK, editing) }
    }) {
        Asked(asking, Spot.AMOUNT, amount, centered = true) { HeroAmount("Bill amount", amount, { amount = it }) }
        Section(footer = "It counts as spending when you pay it.") {
            DateRow("Due date", due) { due = it }
            AccountPicker("Paid from", book.payable, payer, "None") { payer = it }
        }
    }
}

// MARK: On-device explanation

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
            if (busy) Box(Modifier.fillMaxWidth().padding(12.dp), Alignment.Center) { LoadingDots() }
            else BigButton("Explain", fill = c.raised, color = c.text) {
                busy = true; failed = false
                scope.launch { text = LocalAi.explain(facts); failed = text == null; busy = false }
            }
            if (failed) Note("Couldn't create an explanation. The figures above are unaffected.")
        }
    }
}
