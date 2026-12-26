package com.amiryzat.trekk.ui

import android.content.SharedPreferences
import androidx.compose.animation.*
import androidx.compose.animation.core.MutableTransitionState
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.VisibilityThreshold
import androidx.compose.animation.core.animate
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalAccessibilityManager
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import com.amiryzat.trekk.AppLock
import com.amiryzat.trekk.R
import com.amiryzat.trekk.domain.LoggedNews
import com.amiryzat.trekk.domain.Transaction
import kotlinx.coroutines.delay

/** Which automatic payments the user has been told about in Trekk. Nothing logged before the first time counts as new. */
class LoggedSeen(private val prefs: SharedPreferences) {
    var seen by mutableStateOf(LoggedNews.Seen(prefs.getLong("trekk.logged.since", 0), prefs.getStringSet("trekk.logged.seen", null)?.toSet().orEmpty()))
        private set

    init { if (seen.since == 0L) keep(LoggedNews.Seen(System.currentTimeMillis())) }

    fun mark(ids: Collection<String>, transactions: Collection<Transaction>) = keep(LoggedNews.mark(ids, transactions, seen, System.currentTimeMillis()))
    private fun keep(to: LoggedNews.Seen) { seen = to; prefs.edit().putLong("trekk.logged.since", to.since).putStringSet("trekk.logged.seen", to.ids).apply() }
}

private val move = spring(Spring.DampingRatioNoBouncy, Spring.StiffnessMediumLow, IntOffset.VisibilityThreshold)

/** Says what was logged while the user was away. It leaves by itself, or with a swipe down. */
@Composable
fun LoggedBar(modifier: Modifier = Modifier) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val seen = ui.logged.seen
    val ids = remember(book, seen) { LoggedNews.list(book.transactions, seen).map { it.id } }
    val done = { ui.logged.mark(ids, book.transactions) }
    val dp = LocalDensity.current.density
    var pull by remember { mutableFloatStateOf(0f) }
    var held by remember { mutableStateOf(false) }
    val shown = remember { MutableTransitionState(false) }.apply { targetState = ids.isNotEmpty() && !ui.panelOpen }
    LaunchedEffect(shown.targetState) { if (shown.targetState) pull = 0f }

    // Only the time it can really be seen counts, and people who use a screen reader get longer.
    val wait = LocalAccessibilityManager.current?.calculateRecommendedTimeoutMillis(8000, containsText = true, containsControls = true) ?: 8000
    val visible = ui.stack.isEmpty() && !ui.panelOpen && !AppLock.locked && !held
    val lifecycle = LocalLifecycleOwner.current
    val leave by rememberUpdatedState(done)
    LaunchedEffect(ids, visible) { if (ids.isNotEmpty() && visible) lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) { delay(wait); leave() } }

    val count = lastKnown(ids.size.takeIf { it > 0 }) ?: return
    AnimatedVisibility(shown, modifier, slideInVertically(move) { it } + fadeIn(), slideOutVertically(move) { it } + fadeOut()) {
        val shape = RoundedCornerShape(18.dp)
        Row(Modifier.padding(horizontal = 20.dp, vertical = 12.dp).fillMaxWidth().graphicsLayer { translationY = pull }
            .shadow(12.dp, shape).background(c.notice, shape).border(0.5.dp, c.hairline, shape)
            .draggable(rememberDraggableState { pull = (pull + it).coerceAtLeast(0f) }, Orientation.Vertical, onDragStarted = { held = true }, onDragStopped = { speed ->
                held = false
                if (pull > 24 * dp || speed > 600 * dp) done() else animate(pull, 0f, speed) { at, _ -> pull = at }
            })
            .semantics { liveRegion = LiveRegionMode.Polite; dismiss { done(); true } }
            .heightIn(min = 56.dp).padding(start = 18.dp, end = 6.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(LoggedNews.title(count), Modifier.weight(1f).padding(vertical = 8.dp), Color.White, style = F.subhead)
            TextButton({ val open = ids; if (open.isNotEmpty()) { done(); ui.push { LoggedPage(open) } } }) { Text("Review", style = F.subhead.semi, color = Color(0xFFFF7938)) }
        }
    }
}

@Composable
private fun LoggedPage(ids: List<String>) {
    val book = LocalBook.current
    val rows = book.confirmed.filter { it.id in ids }
    Page("New Transactions") {
        if (rows.isEmpty()) emptyPage("Nothing here any more", R.drawable.ic_check_circle, "These transactions were deleted.")
        else {
            item { Rows(Modifier.card(24.dp).padding(horizontal = 18.dp, vertical = 6.dp), inset = 50.dp) { for (t in rows) key(t.id) { TransactionRow(t, showDate = true) } } }
            item { Note("Logged by itself from your bank alerts. Tap one to change it, or hold it to delete it.", Modifier.padding(start = 4.dp)) }
        }
    }
}
