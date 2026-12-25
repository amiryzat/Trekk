package com.amiryzat.trekk

import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.runtime.*
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import com.amiryzat.trekk.domain.Ledger
import com.amiryzat.trekk.domain.Problem
import com.amiryzat.trekk.domain.startMs
import com.amiryzat.trekk.ui.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class MainActivity : ComponentActivity() {
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        LockScreen(this)
        val store = Store.get(this)
        val prefs = getSharedPreferences("trekk", Context.MODE_PRIVATE)
        var dark by mutableStateOf(prefs.getString("trekk.appearance", "dark") != "light")
        // Decided before a login coming back from the browser links this phone. Runs once per install; afterwards the flag answers.
        var welcome by mutableStateOf(!prefs.getBoolean("trekk.welcomed", false) && SyncStore(store).isNew || Sync.isSignedOut(this))
        fun welcomed() { welcome = false; prefs.edit().putBoolean("trekk.welcomed", true).apply() }
        if (!welcome) welcomed()
        if (state == null) arrived(intent)
        lifecycleScope.launch {
            // Also picks up what another phone logged while Trekk stays open here.
            repeatOnLifecycle(Lifecycle.State.STARTED) { while (true) { Sync.get(this@MainActivity).now(); delay(60_000) } }
        }
        lifecycleScope.launch {
            // On screen only: Android doesn't let the model run in the background. Again after each change, so a new alert is read.
            repeatOnLifecycle(Lifecycle.State.RESUMED) { store.books.filterNotNull().conflate().collect { LocalAi.run(applicationContext, store) } }
        }
        setContent {
            val scope = rememberCoroutineScope()
            val ui = remember { Ui(store, scope, prefs) }
            val book by store.books.collectAsState()
            LaunchedEffect(Unit) {
                repeatOnLifecycle(Lifecycle.State.STARTED) {
                    while (true) { // when Trekk opens, and again at midnight
                        withContext(Dispatchers.IO) { dailyWork(store) }?.let { ui.problem = "Couldn't set up" to it }
                        delay((Ledger.today().plusDays(1).startMs - System.currentTimeMillis()).coerceAtLeast(1000))
                    }
                }
            }
            val sync by Sync.get(this).state.collectAsState()
            LaunchedEffect(sync.signedOut) { if (sync.signedOut) { ui.stack.clear(); welcome = true } }
            LaunchedEffect(page) { 
                if (page == Notices.openAutomation && !welcome) ui.push { AutomationPage() }
                if (page == SpendingWidget.openAdd && !welcome && store.books.filterNotNull().first().accounts.isNotEmpty()) ui.push(form = true) { TransactionForm() }
                page = null
            }
            LaunchedEffect(dark) {
                val bars = if (dark) SystemBarStyle.dark(Color.TRANSPARENT) else SystemBarStyle.light(Color.TRANSPARENT, Color.TRANSPARENT)
                enableEdgeToEdge(bars, bars)
            }
            TrekkTheme(dark) {
                CompositionLocalProvider(LocalUi provides ui) {
                    book?.let { current ->
                        LaunchedEffect(current) { withContext(Dispatchers.Default) { Reminders.schedule(this@MainActivity, current); BudgetAlerts.check(this@MainActivity) } }
                        CompositionLocalProvider(LocalBook provides current) {
                            if (welcome) Welcome(done = ::welcomed) else Root(dark) { dark = it; prefs.edit().putString("trekk.appearance", if (it) "dark" else "light").apply(); SpendingWidget.update(this) }
                        }
                    }
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        arrived(intent)
    }

    // The camera, a picker or the unlock page: coming back from it soon doesn't lock Trekk.
    @Suppress("DEPRECATION", "OVERRIDE_DEPRECATION")
    override fun startActivityForResult(intent: Intent, requestCode: Int, options: Bundle?) { AppLock.trip = true; super.startActivityForResult(intent, requestCode, options) }

    /** The page a tapped notification or the widget asked for. */
    private var page by mutableStateOf<String?>(null)
    private fun arrived(intent: Intent?) { finishLogin(intent); page = intent?.getStringExtra("open") }

    private fun finishLogin(intent: Intent?) { intent?.data?.let(Sync.get(this)::finishLogin) }
}

/** What falls due while Trekk is closed. Each step saves on its own, so one bad record can't hold up the rest. Returns what went wrong. */
private fun dailyWork(store: Store): String? {
    store.book()
    return listOf<Edit.() -> Unit>({ mergeDuplicateCategories() }, { generateDueRecurring() }, { payDueSubscriptions() }, { payDueInstalments() }, { categorizeLogged() }, { pairOwnTransfers() }, { settleFuelHolds() }, { filterReview() })
        .mapNotNull { step ->
            try { store.write { step() }; null }
            catch (e: Exception) { if (e is Problem) e.message else "Something went wrong saving your data. Please try again." }
        }.firstOrNull()
}
