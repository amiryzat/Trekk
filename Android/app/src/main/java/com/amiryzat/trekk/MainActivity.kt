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
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class MainActivity : ComponentActivity() {
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        val store = Store.get(this)
        val prefs = getSharedPreferences("trekk", Context.MODE_PRIVATE)
        var dark by mutableStateOf(prefs.getString("trekk.appearance", "dark") != "light")
        // Decided before a login coming back from the browser links this phone. Runs once per install; afterwards the flag answers.
        var welcome by mutableStateOf(!prefs.getBoolean("trekk.welcomed", false) && SyncStore(store).isNew)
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
            val ui = remember { Ui(store, scope) }
            val book by store.books.collectAsState()
            LaunchedEffect(Unit) {
                repeatOnLifecycle(Lifecycle.State.STARTED) {
                    while (true) { // when Trekk opens, and again at midnight
                        withContext(Dispatchers.IO) { dailyWork(store) }?.let { ui.problem = "Couldn't set up" to it }
                        delay((Ledger.today().plusDays(1).startMs - System.currentTimeMillis()).coerceAtLeast(1000))
                    }
                }
            }
            LaunchedEffect(page) { if (page == Notices.openAutomation) ui.push { AutomationPage() }; page = null }
            LaunchedEffect(dark) {
                val bars = if (dark) SystemBarStyle.dark(Color.TRANSPARENT) else SystemBarStyle.light(Color.TRANSPARENT, Color.TRANSPARENT)
                enableEdgeToEdge(bars, bars)
            }
            TrekkTheme(dark) {
                CompositionLocalProvider(LocalUi provides ui) {
                    book?.let { current ->
                        LaunchedEffect(current) { withContext(Dispatchers.Default) { Reminders.schedule(this@MainActivity, current) } }
                        CompositionLocalProvider(LocalBook provides current) {
                            if (welcome) Welcome(::welcomed) else Root(dark) { dark = it; prefs.edit().putString("trekk.appearance", if (it) "dark" else "light").apply() }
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

    /** The page a tapped notification asked for. */
    private var page by mutableStateOf<String?>(null)
    private fun arrived(intent: Intent?) { finishLogin(intent); page = intent?.getStringExtra("open") }

    private fun finishLogin(intent: Intent?) { intent?.data?.let(Sync.get(this)::finishLogin) }
}

/** What falls due while Trekk is closed. Each step saves on its own, so one bad record can't hold up the rest. Returns what went wrong. */
private fun dailyWork(store: Store): String? {
    store.book()
    return listOf<Edit.() -> Unit>({ mergeDuplicateCategories() }, { generateDueRecurring() }, { payDueSubscriptions() }, { payDueInstalments() }, { categorizeLogged() }, { pairOwnTransfers() }, { settleFuelHolds() })
        .mapNotNull { step ->
            try { store.write { step() }; null }
            catch (e: Exception) { if (e is Problem) e.message else "Something went wrong saving your data. Please try again." }
        }.firstOrNull()
}
