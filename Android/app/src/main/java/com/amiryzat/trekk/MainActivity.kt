package com.amiryzat.trekk

import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import com.amiryzat.trekk.domain.Ledger
import com.amiryzat.trekk.domain.Problem
import com.amiryzat.trekk.domain.startMs
import com.amiryzat.trekk.ui.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class MainActivity : ComponentActivity() {
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        LockScreen(this)
        val stores = Store.current(this)
        val prefs = getSharedPreferences("trekk", Context.MODE_PRIVATE)
        ReleaseNotes.seedAcknowledgement(this, prefs)
        var dark by mutableStateOf(prefs.getString("trekk.appearance", "dark") != "light")
        /** The sign-in page. It closes itself, once someone is signed in. A code on its way opens it again. */
        var signingIn by mutableStateOf(Sync.get(this).run { this.state.value.needsSignIn || registering })
        if (state == null) arrived(intent)
        lifecycleScope.launch {
            // Also picks up what another phone logged while Trekk stays open here.
            repeatOnLifecycle(Lifecycle.State.STARTED) { while (true) { Sync.get(this@MainActivity).now(); delay(60_000) } }
        }
        lifecycleScope.launch {
            // On screen only: Android doesn't let the model run in the background. Again after each change, so a new alert is read.
            repeatOnLifecycle(Lifecycle.State.RESUMED) { stores.filterNotNull().collectLatest { store -> store.books.filterNotNull().conflate().collect { LocalAi.run(applicationContext, store) } } }
        }
        setContent {
            val scope = rememberCoroutineScope()
            // Another person's login brings another store, with pages and settings of its own.
            val store = stores.collectAsState().value!!
            val ui = remember(store) { Ui(store, scope, prefs) { signingIn = true } }
            val book by store.books.collectAsState()
            var initialized by remember(store) { mutableStateOf(false) }
            val lifecycleState by lifecycle.currentStateFlow.collectAsState()
            LaunchedEffect(store) {
                repeatOnLifecycle(Lifecycle.State.STARTED) {
                    while (true) { // when Trekk opens, and again at midnight
                        withContext(Dispatchers.IO) { dailyWork(store).also { bringOverQrLook(applicationContext, prefs, store) } }?.let { ui.problem = "Couldn't set up" to it }
                        initialized = true
                        delay((Ledger.today().plusDays(1).startMs - System.currentTimeMillis()).coerceAtLeast(1000))
                    }
                }
            }
            val sync by Sync.get(this).state.collectAsState()
            val closed = sync.needsSignIn || signingIn
            LaunchedEffect(sync.signedOut) { if (sync.signedOut) ui.stack.clear() }
            // Signing in leads Home, not to the page it was opened from.
            LaunchedEffect(sync.email) { if (closed && sync.email != null) ui.stack.clear() }
            LaunchedEffect(sync.needsSignIn, sync.reset) { if (sync.needsSignIn || sync.reset != null) signingIn = true }
            LaunchedEffect(page, closed, book != null) {
                if (closed || book == null) return@LaunchedEffect
                val target = page
                if (target?.startsWith("budget:") == true) {
                    book?.budgets?.firstOrNull { it.id == target.removePrefix("budget:") }?.let { budget ->
                        ui.push { BudgetPage(budget) }
                    }
                }
                if (target == "debt") ui.push { BillsPage(showsDebt = true) }

                if (page == Notices.openAutomation && !closed) ui.push { AutomationPage() }
                if (page == SpendingWidget.openAdd && !closed && store.books.filterNotNull().first().accounts.isNotEmpty()) ui.push(form = true) { TransactionForm() }
                page = null
            }
            LaunchedEffect(dark) {
                val bars = if (dark) SystemBarStyle.dark(Color.TRANSPARENT) else SystemBarStyle.light(Color.TRANSPARENT, Color.TRANSPARENT)
                enableEdgeToEdge(bars, bars)
            }
            TrekkTheme(dark) {
                CompositionLocalProvider(LocalUi provides ui) {
                    book?.let { current ->
                        LaunchedEffect(current) { withContext(Dispatchers.Default) { Reminders.schedule(this@MainActivity, current); BudgetAlerts.check(this@MainActivity, store) } }
                        CompositionLocalProvider(LocalBook provides current) {
                            val reveal = remember { Reveal() }
                            AnimatedVisibility(!closed || reveal.built, enter = fadeIn(tween(300)), exit = fadeOut(tween(300))) {
                                val nearer = if (reveal.built) Modifier.graphicsLayer { scaleX = 1 + 0.06f * reveal.cover.value; scaleY = scaleX } else Modifier
                                val canShowUpdate = initialized && !closed && !reveal.built && !sync.offering && page == null &&
                                    lifecycleState.isAtLeast(Lifecycle.State.RESUMED) && !AppLock.locked
                                key(store) {
                                    Box(nearer.closesSwiped(ui)) {
                                        Root(dark, canShowUpdate) { useDark ->
                                            dark = useDark
                                            prefs.edit().putString("trekk.appearance", if (useDark) "dark" else "light").apply()
                                            SpendingWidget.update(this@MainActivity)
                                        }
                                    }
                                }
                            }
                            AnimatedVisibility(closed, enter = fadeIn(tween(300)), exit = fadeOut(tween(300))) { Welcome(reveal) { reveal.built = false; signingIn = false } }
                            if (!closed && initialized && !AppLock.locked) key(store) { PlanTickNotice(store, current); PaybackNotice(store, current) }
                            // The first sync only worked after the page was left.
                            if (!closed && sync.email != null && sync.offering) GuestQuestion {}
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
    return listOf<Edit.() -> Unit>({ mergeDuplicateCategories() }, { tidyNames() }, { addLaterStarters() }, { groupLife() }, { generateDueRecurring() }, { payDueSubscriptions() }, { payDueInstalments() }, { categorizeLogged() }, { pairOwnTransfers() }, { settleFuelHolds() }, { readReview() }, { combinePlanPayments() }, { matchPaybacks() }, { filterReview() })
        .mapNotNull { step ->
            try { store.write { step() }; null }
            catch (e: Exception) { if (e is Problem) e.message else "Something went wrong saving your data. Please try again." }
        }.firstOrNull()
}
