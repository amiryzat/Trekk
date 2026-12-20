package com.amiryzat.trekk

import android.Manifest
import android.app.DatePickerDialog
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.SystemBarStyle
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.amiryzat.trekk.domain.*
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.YearMonth
import java.time.format.DateTimeFormatter
import java.util.Locale

// Colours from design.md.
private val Accent = Color(0xFFFF7938)
private val CardColor = Color(0xFF191919)
private val Muted = Color(0xFFA1A1A1)
private val Income = Color(0xFF5CCB7F)
private val colors = darkColorScheme(
    primary = Accent, onPrimary = Color.Black, background = Color(0xFF080808), surface = Color(0xFF080808),
    surfaceContainer = Color(0xFF111111), surfaceContainerHigh = Color(0xFF242424), secondaryContainer = Color(0xFF3A2013),
    onSecondaryContainer = Color(0xFFFFAA70), onSurfaceVariant = Muted)

class MainActivity : ComponentActivity() {
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        val dark = SystemBarStyle.dark(android.graphics.Color.TRANSPARENT)
        enableEdgeToEdge(dark, dark)
        if (state == null) finishLogin(intent)
        lifecycleScope.launch {
            // Also picks up what another phone logged while Trekk stays open here.
            repeatOnLifecycle(Lifecycle.State.STARTED) { while (true) { Sync.get(this@MainActivity).now(); delay(60_000) } }
        }
        setContent { MaterialTheme(colors) { App(Store.get(this), Sync.get(this)) } }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        finishLogin(intent)
    }

    private fun finishLogin(intent: Intent?) { intent?.data?.let(Sync.get(this)::finishLogin) }
}

private sealed interface Sheet {
    data class Edit(val transaction: Transaction?) : Sheet
    data class EditAccount(val account: Account?) : Sheet
    data object Setup : Sheet
    data object Review : Sheet
    data object Cloud : Sheet
}

@Composable
private fun App(store: Store, sync: Sync) {
    val cloud by sync.state.collectAsState()
    val version by store.version.collectAsState()
    val data by produceState<Snapshot?>(null, version) { value = withContext(Dispatchers.IO) { store.snapshot() } }
    var tab by rememberSaveable { mutableIntStateOf(0) }
    var stack by remember { mutableStateOf(listOf<Sheet>()) }
    val open = { s: Sheet -> stack = stack + s }
    val close = { stack = stack.dropLast(1) }
    BackHandler(stack.isNotEmpty()) { close() }
    val current = data ?: return Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background))

    when (val sheet = stack.lastOrNull()) {
        is Sheet.Edit -> key(sheet) { TransactionForm(store, current, sheet.transaction, close) }
        is Sheet.EditAccount -> key(sheet) { AccountForm(store, current, sheet.account, close) }
        Sheet.Setup -> SetupScreen(store, current, close) { open(Sheet.EditAccount(null)) }
        Sheet.Review -> ReviewScreen(store, current, close) { open(Sheet.Edit(it)) }
        Sheet.Cloud -> CloudScreen(sync, cloud, close)
        null -> Scaffold(bottomBar = {
            NavigationBar {
                listOf("Home" to R.drawable.ic_home, "Transactions" to R.drawable.ic_list, "Add" to R.drawable.ic_add, "More" to R.drawable.ic_more)
                    .forEachIndexed { index, (name, icon) ->
                        NavigationBarItem(selected = tab == index, icon = { Icon(painterResource(icon), name) }, onClick = {
                            if (index != 2) tab = index
                            else open(if (current.payable.isEmpty()) Sheet.EditAccount(null) else Sheet.Edit(null))
                        })
                    }
            }
        }) { padding ->
            LazyColumn(Modifier.fillMaxSize().padding(padding), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                when (tab) {
                    0 -> home(current, open)
                    1 -> history(current, open)
                    else -> more(current, cloud, open)
                }
            }
        }
    }
}

// MARK: Tabs

private fun LazyListScope.home(data: Snapshot, open: (Sheet) -> Unit) {
    val month = YearMonth.now(Ledger.zone)
    val (spending, income) = Ledger.totals(data.transactions, month)
    item {
        Panel {
            Text("Spent in ${month.format(DateTimeFormatter.ofPattern("MMMM", Locale.ENGLISH))}", color = Muted)
            Text(Money.format(spending), fontSize = 36.sp, fontWeight = FontWeight.Bold)
            Text("Income ${Money.format(income)}", color = Income)
        }
    }
    if (data.apps.isEmpty()) item { Row("Set up payment detection", "Log bank and e-wallet payments automatically") { open(Sheet.Setup) } }
    if (data.review.isNotEmpty()) item { Row("${data.review.size} to review", "Payment alerts Trekk couldn't read") { open(Sheet.Review) } }
    item { Heading("Accounts") }
    items(data.accounts.size) { i ->
        val account = data.accounts[i]
        // Its balance comes from plans and bills, which only the iPhone app works out.
        if (account.provider == Provider.PAYLATER) Row(account.name, "PayLater, managed on iPhone") {}
        else Row(account.name, account.provider.label, Money.format(Ledger.balanceSen(account, data.transactions))) { open(Sheet.EditAccount(account)) }
    }
    item { TextButton({ open(Sheet.EditAccount(null)) }) { Text("Add account") } }
    if (data.confirmed.isNotEmpty()) {
        item { Heading("Recent activity") }
        item { TransactionCard(data.confirmed.take(5), data, open, showDate = true) }
    }
}

private fun LazyListScope.history(data: Snapshot, open: (Sheet) -> Unit) {
    item { Text("Transactions", fontSize = 28.sp, fontWeight = FontWeight.Bold) }
    if (data.confirmed.isEmpty()) item { Text("Nothing yet. Payments appear here as they're logged.", color = Muted) }
    data.confirmed.groupBy { Ledger.day(it.occurredAt) }.forEach { (day, rows) ->
        item(day.toString()) { Heading(dayText(day)); Spacer(Modifier.height(8.dp)); TransactionCard(rows, data, open) }
    }
}

private fun LazyListScope.more(data: Snapshot, cloud: Sync.State, open: (Sheet) -> Unit) {
    item { Text("More", fontSize = 28.sp, fontWeight = FontWeight.Bold) }
    item { Row("Payment detection", if (data.apps.isEmpty()) "Not set up" else data.apps.joinToString { it.label }) { open(Sheet.Setup) } }
    item { Row("Review inbox", if (data.review.isEmpty()) "Nothing to review" else "${data.review.size} waiting") { open(Sheet.Review) } }
    item { Row("Backup & sync", cloud.email ?: "Optional Google login") { open(Sheet.Cloud) } }
}

@Composable
private fun TransactionCard(rows: List<Transaction>, data: Snapshot, open: (Sheet) -> Unit, showDate: Boolean = false) {
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(20.dp)).background(CardColor).padding(vertical = 6.dp)) {
        for (t in rows) {
            val category = data.categories.find { it.id == t.categoryId }?.name
            val from = data.accounts.find { it.id == t.accountId }?.name.orEmpty()
            val to = data.accounts.find { it.id == t.destinationId }?.name
            val title = t.merchant ?: category ?: t.type?.label.orEmpty()
            val sen = t.amountSen ?: 0
            Row(Modifier.fillMaxWidth().clickable { open(Sheet.Edit(t)) }.padding(horizontal = 16.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(36.dp).clip(CircleShape).background(colors.secondaryContainer), Alignment.Center) {
                    Text(if (t.type == TransactionType.TRANSFER) "⇄" else (category ?: title).take(1).uppercase(), color = colors.onSecondaryContainer)
                }
                Column(Modifier.weight(1f).padding(horizontal = 12.dp)) {
                    Text(listOfNotNull(t.note, title).joinToString(" - "), maxLines = 1, overflow = TextOverflow.Ellipsis)
                    val details = listOfNotNull(if (to != null) "$from → $to" else from, category?.let { if (t.autoCategory) "$it (Auto)" else it },
                        dayText(Ledger.day(t.occurredAt)).takeIf { showDate })
                    Text(details.joinToString(" · "), color = Muted, fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                when (t.type) {
                    TransactionType.INCOME, TransactionType.REFUND, TransactionType.BALANCE_INCREASE -> Text("+${Money.format(sen)}", color = Income)
                    TransactionType.TRANSFER -> Text(Money.format(sen), color = Muted)
                    else -> Text("-${Money.format(sen)}")
                }
            }
        }
    }
}

// MARK: Review

@Composable
private fun ReviewScreen(store: Store, data: Snapshot, close: () -> Unit, edit: (Transaction) -> Unit) = Screen("Review inbox", close) {
    val scope = rememberCoroutineScope()
    if (data.review.isEmpty()) Text("Nothing to review.", color = Muted)
    for (t in data.review) Panel {
        Text(t.reviewReason.orEmpty(), fontWeight = FontWeight.SemiBold)
        Text("${data.accounts.find { it.id == t.accountId }?.name} · ${dayText(Ledger.day(t.occurredAt))}", color = Muted, fontSize = 12.sp)
        Text(t.rawText ?: listOfNotNull(t.amountSen?.let(Money::format), t.merchant).joinToString(" · "), Modifier.padding(vertical = 8.dp))
        Row {
            TextButton({ edit(t) }) { Text("Add as transaction") }
            TextButton({ scope.launch(Dispatchers.IO) { store.delete(t) } }) { Text("Dismiss", color = Muted) }
        }
    }
}

// MARK: Backup & sync

@Composable
private fun CloudScreen(sync: Sync, state: Sync.State, close: () -> Unit) = Screen("Backup & sync", close) {
    val context = LocalContext.current
    var deleting by remember { mutableStateOf(false) }
    Panel {
        if (state.email == null) {
            Text("Back up Trekk and see the same data on all your phones. It's optional: Trekk works the same without an account.")
            Button({
                sync.startLogin { page ->
                    try { context.startActivity(Intent(Intent.ACTION_VIEW, page).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
                    catch (_: ActivityNotFoundException) { throw CloudError.NoBrowser() }
                }
            }, Modifier.padding(vertical = 8.dp), enabled = !state.busy) { Text("Continue with Google") }
            Text("Everything in Trekk is uploaded to your account: transactions, balances and the text of bank alerts in Review. Verification codes are never saved. If an account has the same name on two phones, it becomes one, so check your balances after the first sync.", color = Muted, fontSize = 12.sp)
        } else {
            Text(state.email, fontWeight = FontWeight.SemiBold)
            Text(state.lastSynced?.let { "Last synced ${timeText(it)}" } ?: "Not synced yet", color = Muted)
            Button(sync::now, Modifier.padding(top = 8.dp), enabled = !state.busy) { Text(if (state.busy) "Syncing…" else "Sync now") }
        }
        state.error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
        if (state.refused > 0) Text("${state.refused} item${if (state.refused == 1) "" else "s"} couldn't be uploaded. They're safe on this phone.", color = MaterialTheme.colorScheme.error)
    }
    if (state.email != null) {
        TextButton(sync::logOut) { Text("Log out") }
        Text("Your data stays on this phone. Syncing stops until you log in again.", color = Muted, fontSize = 12.sp)
        TextButton({ deleting = true }) { Text("Delete account and cloud data", color = MaterialTheme.colorScheme.error) }
        Text("Removes everything Trekk stored online. The data on this phone stays.", color = Muted, fontSize = 12.sp)
    }
    if (deleting) AlertDialog({ deleting = false }, title = { Text("Delete your account and cloud data?") },
        text = { Text("This can't be undone. Your other phones stop syncing but keep the data they have.") },
        confirmButton = { TextButton({ deleting = false; sync.deleteAccount() }) { Text("Delete") } },
        dismissButton = { TextButton({ deleting = false }) { Text("Cancel") } })
    state.switching?.let { other ->
        AlertDialog(sync::cancelSwitch, title = { Text("Replace the data on this phone?") },
            text = { Text("This phone holds another account's data. Continuing as ${other.email} removes it from this phone. Its cloud copy stays." +
                if (state.unsaved == 0) "" else " ${state.unsaved} change${if (state.unsaved == 1) " hasn't" else "s haven't"} been uploaded and would be lost.") },
            confirmButton = { TextButton(sync::confirmSwitch) { Text("Replace") } },
            dismissButton = { TextButton(sync::cancelSwitch) { Text("Cancel") } })
    }
}

// MARK: Setup

private data class Installed(val packageName: String, val label: String, val known: Boolean)

private fun launcherApps(context: Context): List<Installed> {
    val pm = context.packageManager
    return pm.queryIntentActivities(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER), 0)
        .map { it.activityInfo.applicationInfo }.filter { it.packageName != context.packageName }.distinctBy { it.packageName }
        .map { app -> app.loadLabel(pm).toString().let { Installed(app.packageName, it, Provider.fromAppName(it) != null) } }
        .sortedWith(compareBy({ !it.known }, { it.label.lowercase() }))
}

@Composable
private fun SetupScreen(store: Store, data: Snapshot, close: () -> Unit, addAccount: () -> Unit) = Screen("Payment detection", close) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var allowed by remember { mutableStateOf(BankListener.isAllowed(context)) }
    LaunchedEffect(Unit) { while (true) { allowed = BankListener.isAllowed(context); delay(1000) } } // the switch lives in Settings
    val askNotify = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) {}
    val installed by produceState(emptyList<Installed>()) { value = withContext(Dispatchers.IO) { launcherApps(context) } }
    var showAll by remember { mutableStateOf(false) }
    var picking by remember { mutableStateOf<Installed?>(null) }

    Panel {
        Text(if (allowed) "1. Notification access is on" else "1. Allow notification access", fontWeight = FontWeight.SemiBold)
        Text("Trekk only reads alerts from the apps you link below. Verification codes are thrown away. Nothing leaves this phone unless you log in under Backup & sync.", color = Muted)
        Button({
            if (Build.VERSION.SDK_INT >= 33) askNotify.launch(Manifest.permission.POST_NOTIFICATIONS)
            context.startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
        }, Modifier.padding(top = 8.dp)) { Text(if (allowed) "Open settings" else "Allow") }
        if (!allowed) Text("Switch greyed out? Open the phone's Settings → Apps → Trekk → ⋮ → Allow restricted settings, then try again.", color = Muted, fontSize = 12.sp)
    }
    Panel {
        Text("2. Link your bank apps", fontWeight = FontWeight.SemiBold)
        Text("Payments are logged from the moment you link an app. Link every app you move money between, so transfers pair up.", color = Muted)
        if (data.payable.isEmpty()) Button(addAccount, Modifier.padding(top = 8.dp)) { Text("Add an account first") }
        else {
            val linked = data.apps.map { it.packageName }.toSet()
            for (app in data.apps) Row(Modifier.padding(top = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f).clickable { picking = Installed(app.packageName, app.label, true) }) {
                    Text("${app.label} → ${data.accounts.find { it.id == app.accountId }?.name}")
                    Text(app.lastAlertAt?.let { "Last alert ${timeText(it)}" } ?: "No alerts yet", color = Muted, fontSize = 12.sp)
                }
                TextButton({ scope.launch(Dispatchers.IO) { store.unlink(app.packageName) } }) { Text("Unlink", color = Muted) }
            }
            for (app in installed) if (app.packageName !in linked && (app.known || showAll)) TextButton({ picking = app }) { Text("Link ${app.label}") }
            if (!showAll) TextButton({ showAll = true }) { Text("Show all apps", color = Muted) }
        }
    }
    Panel {
        Text("3. Keep it running", fontWeight = FontWeight.SemiBold)
        Text("If payments stop being logged, set Trekk's battery use to Unrestricted. Xiaomi, Oppo, Vivo and Samsung phones may also need Autostart or Never sleeping turned on.", color = Muted)
        TextButton({ context.startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)) }) { Text("Battery settings") }
    }
    picking?.let { app ->
        AlertDialog({ picking = null }, title = { Text("Log ${app.label} to") }, confirmButton = {}, text = {
            Column(Modifier.verticalScroll(rememberScrollState())) {
                for (account in data.payable) TextButton({
                    scope.launch(Dispatchers.IO) { store.link(app.packageName, app.label, account.id) }
                    picking = null
                }, Modifier.fillMaxWidth()) { Text(account.name) }
            }
        })
    }
}

// MARK: Forms

@Composable
private fun TransactionForm(store: Store, data: Snapshot, editing: Transaction?, close: () -> Unit) {
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    var type by rememberSaveable { mutableStateOf(editing?.type ?: TransactionType.EXPENSE) }
    var amount by rememberSaveable { mutableStateOf(editing?.amountSen?.let(Money::plain).orEmpty()) }
    var merchant by rememberSaveable { mutableStateOf(editing?.merchant.orEmpty()) }
    var note by rememberSaveable { mutableStateOf(editing?.note.orEmpty()) }
    var account by rememberSaveable { mutableStateOf(editing?.accountId ?: data.payable.first().id) }
    var destination by rememberSaveable { mutableStateOf(editing?.destinationId) }
    var category by rememberSaveable { mutableStateOf(editing?.categoryId) }
    var at by rememberSaveable { mutableLongStateOf(editing?.occurredAt ?: System.currentTimeMillis()) }
    var error by remember { mutableStateOf<String?>(null) }
    val suggested = category ?: if (editing?.status != Status.CONFIRMED) AlertPipeline.suggestCategory(merchant, data.transactions, data.categories) else null

    Screen(if (editing == null) "Add transaction" else if (editing.status == Status.NEEDS_REVIEW) "From review" else "Edit transaction", close) {
        editing?.rawText?.let { Panel { Text(it, color = Muted) } }
        if (editing?.locked == true) {
            Text(listOfNotNull(editing.type?.label, editing.amountSen?.let(Money::format), editing.merchant, editing.note).joinToString(" · "))
            Text("This belongs to a subscription, plan or balance change. Edit it in Trekk on your iPhone.", color = Muted)
            return@Screen
        }
        Chips(TransactionType.entries.filter { !it.isAdjustment }, type, { it.label }) { type = it }
        MoneyInput("Amount", amount) { amount = it }
        OutlinedTextField(merchant, { merchant = it }, Modifier.fillMaxWidth(), label = { Text("Shop or person") }, singleLine = true)
        Text(if (type == TransactionType.TRANSFER) "From" else "Account", color = Muted)
        Chips(data.payable, data.accounts.find { it.id == account }, { it.name }) { account = it.id }
        if (type == TransactionType.TRANSFER) {
            Text("To", color = Muted)
            Chips(data.payable.filter { it.id != account }, data.accounts.find { it.id == destination }, { it.name }) { destination = it.id }
        } else {
            Text("Category", color = Muted)
            Chips(data.categories, data.categories.find { it.id == suggested }, { it.name }) { category = it.id }
        }
        OutlinedTextField(note, { note = it }, Modifier.fillMaxWidth(), label = { Text("Note") }, singleLine = true)
        val day = Ledger.day(at)
        TextButton({
            DatePickerDialog(context, { _, y, m, d ->
                val time: LocalTime = Instant.ofEpochMilli(at).atZone(Ledger.zone).toLocalTime()
                at = LocalDate.of(y, m + 1, d).atTime(time).atZone(Ledger.zone).toInstant().toEpochMilli()
            }, day.year, day.monthValue - 1, day.dayOfMonth).show()
        }) { Text("Date: ${dayText(day)}") }
        error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
        Button({
            val sen = Money.parse(amount)
            if (sen == null) { error = "Enter an amount like 12.50."; return@Button }
            val now = System.currentTimeMillis()
            val transfer = type == TransactionType.TRANSFER
            val result = (editing ?: Transaction(newId(), type, sen, at, account, createdAt = now, updatedAt = now)).copy(
                type = type, amountSen = sen, occurredAt = at, accountId = account, merchant = merchant, note = note,
                destinationId = if (transfer) destination else null, categoryId = if (transfer) null else suggested)
            scope.launch { error = withContext(Dispatchers.IO) { store.save(result) }; if (error == null) close() }
        }, Modifier.fillMaxWidth()) { Text("Save") }
        if (editing != null) ConfirmDelete(if (editing.status == Status.NEEDS_REVIEW) "Dismiss" else "Delete transaction") {
            scope.launch { error = withContext(Dispatchers.IO) { store.delete(editing) }; if (error == null) close() }
        }
    }
}

@Composable
private fun AccountForm(store: Store, data: Snapshot, editing: Account?, close: () -> Unit) {
    val scope = rememberCoroutineScope()
    var name by rememberSaveable { mutableStateOf(editing?.name.orEmpty()) }
    var provider by rememberSaveable { mutableStateOf(editing?.provider ?: Provider.RYT) }
    var starting by rememberSaveable { mutableStateOf(editing?.startingSen?.let(Money::plain).orEmpty()) }
    var error by remember { mutableStateOf<String?>(null) }
    Screen(if (editing == null) "Add account" else "Edit account", close) {
        OutlinedTextField(name, { name = it }, Modifier.fillMaxWidth(), label = { Text("Name") }, singleLine = true)
        Chips(Provider.entries - Provider.PAYLATER, provider, { it.label }) { provider = it }
        MoneyInput("Opening balance", starting) { starting = it }
        if (editing != null) Text("Balance now: ${Money.format(Ledger.balanceSen(editing, data.transactions))}", color = Muted)
        error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
        Button({
            val sen = if (starting.isBlank()) 0L else Money.parseBalance(starting)
            if (sen == null) { error = "Enter a balance like 250.00."; return@Button }
            scope.launch { error = withContext(Dispatchers.IO) { store.saveAccount(editing?.id, name, provider, sen) }; if (error == null) close() }
        }, Modifier.fillMaxWidth()) { Text("Save") }
        if (editing != null) ConfirmDelete("Delete account") {
            scope.launch { error = withContext(Dispatchers.IO) { store.deleteAccount(editing.id) }; if (error == null) close() }
        }
    }
}

// MARK: Pieces

@Composable
private fun Screen(title: String, close: () -> Unit, content: @Composable ColumnScope.() -> Unit) = Surface(Modifier.fillMaxSize()) {
    Column(Modifier.fillMaxSize().safeDrawingPadding().verticalScroll(rememberScrollState()).padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(title, Modifier.weight(1f), fontSize = 24.sp, fontWeight = FontWeight.Bold)
            TextButton(close) { Text("Close") }
        }
        content()
    }
}

@Composable
private fun Panel(content: @Composable ColumnScope.() -> Unit) =
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(20.dp)).background(CardColor).padding(16.dp), content = content)

@Composable
private fun Row(title: String, subtitle: String, value: String? = null, onClick: () -> Unit) =
    Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(20.dp)).background(CardColor).clickable(onClick = onClick).padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) { Text(title); Text(subtitle, color = Muted, fontSize = 12.sp) }
        if (value != null) Text(value, fontWeight = FontWeight.SemiBold)
    }

@Composable
private fun Heading(text: String) = Text(text, fontWeight = FontWeight.SemiBold, fontSize = 18.sp)

@Composable
private fun <T> Chips(items: List<T>, selected: T?, label: (T) -> String, onSelect: (T) -> Unit) =
    Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        for (item in items) FilterChip(item == selected, { onSelect(item) }, { Text(label(item)) })
    }

@Composable
private fun MoneyInput(label: String, value: String, onChange: (String) -> Unit) = OutlinedTextField(value, { text ->
    val dot = text.indexOf('.')
    onChange(if (dot >= 0) text.take(dot + 3) else text)
}, Modifier.fillMaxWidth(), label = { Text(label) }, prefix = { Text("RM ") }, singleLine = true, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal))

@Composable
private fun ConfirmDelete(label: String, action: () -> Unit) {
    var asking by remember { mutableStateOf(false) }
    TextButton({ asking = true }, Modifier.fillMaxWidth()) { Text(label, color = MaterialTheme.colorScheme.error) }
    if (asking) AlertDialog({ asking = false }, title = { Text("$label?") },
        confirmButton = { TextButton({ asking = false; action() }) { Text(label) } },
        dismissButton = { TextButton({ asking = false }) { Text("Cancel") } })
}

private fun dayText(day: LocalDate): String = when (day) {
    LocalDate.now(Ledger.zone) -> "Today"
    LocalDate.now(Ledger.zone).minusDays(1) -> "Yesterday"
    else -> day.format(DateTimeFormatter.ofPattern("d MMM yyyy", Locale.ENGLISH))
}

private fun timeText(ms: Long): String =
    Instant.ofEpochMilli(ms).atZone(Ledger.zone).format(DateTimeFormatter.ofPattern("d MMM, HH:mm", Locale.ENGLISH))
