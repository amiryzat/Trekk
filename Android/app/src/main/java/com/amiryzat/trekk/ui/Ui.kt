package com.amiryzat.trekk.ui

import android.content.SharedPreferences
import androidx.activity.BackEventCompat
import androidx.activity.compose.PredictiveBackHandler
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animate
import androidx.compose.animation.core.spring
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.foundation.shape.GenericShape
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.geometry.lerp
import androidx.compose.ui.geometry.toRect
import androidx.compose.ui.graphics.Paint
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.layer.GraphicsLayer
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.graphics.rememberGraphicsLayer
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.unit.toSize
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.dp
import com.amiryzat.trekk.ANOTHER_PAYMENT
import com.amiryzat.trekk.Book
import com.amiryzat.trekk.Edit
import com.amiryzat.trekk.Store
import com.amiryzat.trekk.domain.Ledger
import com.amiryzat.trekk.domain.LoggedPaymentFound
import com.amiryzat.trekk.domain.Money
import com.amiryzat.trekk.domain.Problem
import com.amiryzat.trekk.domain.Transaction
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlin.coroutines.cancellation.CancellationException

val LocalUi = staticCompositionLocalOf<Ui> { error("No Ui") }
val LocalBook = compositionLocalOf<Book> { error("No Book") }
val LocalScreen = staticCompositionLocalOf<Screen?> { null }

/** Pages never bounce. Unlike a fixed-time animation, a spring keeps its speed when it is turned around halfway. */
private fun settle(stiffness: Float) = spring(dampingRatio = 1f, stiffness = stiffness, visibilityThreshold = 0.0005f)

/** A card that opens into a page: where it is now, and what it looks like. */
class Opener {
    var place by mutableStateOf(Rect.Zero)
    var look: GraphicsLayer? = null
}

/** Goes on a card that [Ui.push] opens [from]. */
@Composable
fun Modifier.opener(opener: Opener): Modifier {
    val look = rememberGraphicsLayer()
    DisposableEffect(look) { opener.look = look; onDispose { opener.look = null } }
    return onGloballyPositioned { opener.place = Rect(it.positionInRoot(), it.size.toSize()) }
        .drawWithContent { look.record { this@drawWithContent.drawContent() }; drawLayer(look) }
}

/** One page on top of the tabs. A form rises from the bottom, a page comes in from the right, or grows out of the card it was opened [from]. */
class Screen(val form: Boolean, val from: Opener? = null, val content: @Composable () -> Unit) {
    val shown = Animatable(0f)
    /** How far the back gesture has gone. */
    var pull by mutableFloatStateOf(0f)
    /** How much of the page is on screen: 1 when it is open, less while it moves in, out or with the back gesture. */
    val open get() = shown.value * (1 - pull)
    var letGo: Job? = null
    /** What was typed into the form on it. */
    var endDraft: (() -> Unit)? = null
    var closing = false
}

/** Where the user is, and every write made from the screens. */
class Ui(private val store: Store, private val scope: CoroutineScope, /** The phone's, for everyone. */ val prefs: SharedPreferences,
    /** Opens the sign-in page. */ val signIn: () -> Unit) {
    /** The open space's. */
    val settings get() = store.settings
    val stack = mutableStateListOf<Screen>()
    val logged = LoggedSeen(store.settings)
    private var hidden by mutableStateOf(prefs.getBoolean("trekk.hideBalances", false))
    /** The account cards and the accounts screen show dots instead of amounts, on this phone only. */
    var balancesHidden get() = hidden; set(value) { hidden = value; prefs.edit().putBoolean("trekk.hideBalances", value).apply() }
    var problem by mutableStateOf<Pair<String, String>?>(null)
    /** A payment that may already be in Transactions, and what to do with the user's answer. */
    var loggedPayment by mutableStateOf<Pair<LoggedPaymentFound, (String) -> Unit>?>(null)
    /** The filters of the Statistics tab are pulled up, over the place of the bar that says what was logged. */
    var panelOpen by mutableStateOf(false)
    var swiped by mutableStateOf<Swiped?>(null)
    var busy by mutableStateOf(false)
        private set

    fun push(form: Boolean = false, from: Opener? = null, content: @Composable () -> Unit) {
        val screen = Screen(form, from?.takeIf { !it.place.isEmpty }, content)
        stack += screen
        scope.launch {
            // Building the page takes a few frames, and a card must not lose its first ones to that: until then it lies on itself.
            if (screen.from != null) repeat(2) { withFrameNanos {} }
            screen.shown.animateTo(1f, settle(320f))
        }
    }

    fun close(screen: Screen?, keepDraft: Boolean = false) {
        if (screen == null || screen.closing) return
        screen.closing = true
        if (!keepDraft) screen.endDraft?.invoke()
        scope.launch { try { screen.shown.animateTo(0f, settle(500f)) } finally { stack -= screen } }
    }
    /** The back swipe was called off: the page glides back instead of jumping. */
    fun letGo(screen: Screen?) { screen?.letGo = scope.launch { animate(screen.pull, 0f, animationSpec = settle(500f)) { pull, _ -> screen.pull = pull } } }
    fun back() = close(top)
    /** The page the user is looking at. Null on the tabs. */
    val top get() = stack.lastOrNull { !it.closing }

    /** Runs off the main thread. A [Problem] says what to tell the user; nothing was saved then. */
    fun <T> write(failed: String = "Couldn't save", then: (T) -> Unit = {}, block: Edit.() -> T): Unit = write(failed, then, null, block)
    private fun <T> write(failed: String, then: (T) -> Unit, answer: String?, block: Edit.() -> T) {
        if (busy) return
        busy = true
        scope.launch {
            try {
                val result = withContext(Dispatchers.IO) { store.write { loggedPayment = answer; block() } }
                busy = false
                then(result)
            } catch (e: CancellationException) { throw e } catch (e: LoggedPaymentFound) {
                loggedPayment = e to { write(failed, then, it, block) }
            } catch (e: Exception) {
                problem = failed to if (e is Problem) e.message!! else "Something went wrong saving your data. Please try again."
            } finally { busy = false }
        }
    }
    /** Saves a form and closes it. */
    fun save(failed: String = "Couldn't save", block: Edit.() -> Unit) {
        val form = top
        write(failed, { close(form) }, block)
    }

    fun open(t: Transaction) = push(form = true) { if (t.type?.isAdjustment == true) AdjustmentPage(t) else TransactionForm(t) }
}

/** The tabs, with the open pages above them. */
@Composable
fun Stack(ui: Ui, root: @Composable BoxScope.() -> Unit) {
    val focus = LocalFocusManager.current
    LaunchedEffect(ui.stack.size) { focus.clearFocus() }
    PredictiveBackHandler(ui.stack.any { !it.closing }) { progress ->
        val screen = ui.top
        try {
            screen?.letGo?.cancel()
            // A page moves with a finger that comes from the left. From the right, or for a form that goes down, the finger moves another way, so it only gives a little.
            progress.collect { screen?.pull = it.progress * if (screen.form || it.swipeEdge == BackEventCompat.EDGE_RIGHT) 0.35f else 1f }
            ui.close(screen)
        } catch (e: CancellationException) { ui.letGo(screen); throw e }
    }
    Box(Modifier.fillMaxSize()) {
        Layer(ui, -1, null, root)
        ui.stack.forEachIndexed { i, screen -> key(screen) { Layer(ui, i, screen) { CompositionLocalProvider(LocalScreen provides screen, content = screen.content) } } }
    }
    ui.problem?.let { (title, text) ->
        AlertDialog({ ui.problem = null }, { TextButton({ ui.problem = null }) { Text("OK", color = c.amber) } }, title = { Text(title, style = F.title3) },
            text = { Text(text, style = F.subhead, color = c.muted) }, containerColor = c.card)
    }
    ui.loggedPayment?.let { (found, record) -> LoggedPaymentQuestion(found, { ui.loggedPayment = null }, record) }
}

/** Asked when a payment may already be in Transactions, such as from a bank alert. */
@Composable
private fun LoggedPaymentQuestion(found: LoggedPaymentFound, close: () -> Unit, record: (String) -> Unit) {
    val book = LocalBook.current
    val payments = found.payments
    /** One payment to the lender covered more than this. */
    val isPart = found.sen != null && payments.any { it.amountSen != found.sen }
    @Composable fun title(t: Transaction) = (if (isPart && payments.size > 1) "${Money.format(t.amountSen ?: 0)} · " else "") + "${t.title(null)} · ${book.account(t.accountId)?.name.orEmpty()} · ${Ledger.day(t.occurredAt).dayText} ${clock(t.occurredAt)}"
    val amount = Money.format(payments[0].amountSen ?: 0)
    val single = payments.size == 1
    AlertDialog(close, {
        Column(horizontalAlignment = Alignment.End) {
            for (t in payments) TextButton({ close(); record(t.id) }) { Text(if (!single) title(t) else if (isPart) "It's part of this payment" else "This is that payment", style = F.subhead.semi, color = c.amber) }
            TextButton({ close(); record(ANOTHER_PAYMENT) }) { Text("Record another", style = F.subhead.semi, color = c.amber) }
            TextButton(close) { Text("Cancel", style = F.subhead.semi, color = c.muted) }
        }
    }, title = { Text("Already in Transactions?", style = F.title3) }, containerColor = c.card,
        text = { Text(if (single) "$amount · ${title(payments[0])}" else if (isPart) "Choose the one that includes this payment." else "Choose the one that is this payment. Each is $amount.", style = F.subhead, color = c.muted) })
}

@Composable
private fun Layer(ui: Ui, index: Int, screen: Screen?, content: @Composable BoxScope.() -> Unit) {
    val above = ui.stack.getOrNull(index + 1)
    val covered = above != null && !above.closing
    // What a page shows changes once it can be seen. A saved payment used to arrive while its form still covered the list and the chart, so nobody saw them move.
    val hides by remember(index) { derivedStateOf { ui.stack.getOrNull(index + 1)?.let { !it.closing || it.shown.value > 0.08f } ?: false } }
    val book = LocalBook.current
    val seen = remember { arrayOf(book) }
    if (!hides || screen?.form == true) seen[0] = book // a form takes what is chosen or added on the page above it
    val dim = if (c.dark) 0.5f else 0.16f
    val edge = c.hairline
    // Pages below stay alive, so what was typed or scrolled there is kept, but they can't be drawn, touched or read out.
    // The page on top slides off in one piece, with the back gesture too. The one below is dimmed until it is back in place.
    Box(Modifier.fillMaxSize().then(if (covered) Modifier.clearAndSetSemantics {} else Modifier)
        .drawWithContent {
            if (above != null && above.open >= 1f) return@drawWithContent
            drawContent()
            if (above != null) drawRect(Color.Black, alpha = dim * above.open.coerceIn(0f, 1f))
        }
        .graphicsLayer {
            if (above != null && !above.form && above.from == null) translationX = -size.width * 0.2f * above.open
            if (screen == null || screen.from != null) return@graphicsLayer
            if (screen.form) translationY = size.height * (1 - screen.open) else translationX = size.width * (1 - screen.open)
        }
        .drawWithContent {
            drawContent()
            if (screen != null && screen.from == null && screen.open < 1f) drawLine(edge, Offset.Zero, if (screen.form) Offset(size.width, 0f) else Offset(0f, size.height), 1.dp.toPx())
        }
        .then(if (screen?.from != null) Modifier.growsFrom(screen.from, screen, edge) else Modifier)
        .pointerInput(Unit) {}) { CompositionLocalProvider(LocalBook provides seen[0]) { content() } }
}

/** The page is as wide as its card and cut to it, then both become the screen while the card's own picture fades. Going back is the same the other way round, also under a finger. */
private fun Modifier.growsFrom(card: Opener, screen: Screen, edge: Color) = graphicsLayer {
    val open = screen.open
    if (open >= 1f) return@graphicsLayer
    val now = lerp(card.place, size.toRect(), open)
    val scale = now.width / size.width
    transformOrigin = TransformOrigin(0f, 0f)
    scaleX = scale; scaleY = scale
    translationX = now.left; translationY = now.top
    clip = true
    shape = GenericShape { page, _ -> addRoundRect(RoundRect(0f, 0f, page.width, now.height / scale, CornerRadius(growCorner.toPx() / scale))) }
}.drawWithContent {
    drawContent()
    val open = screen.open
    if (open >= 1f) return@drawWithContent
    val now = lerp(card.place, size.toRect(), open)
    val scale = now.width / size.width
    val look = card.look
    val left = 1 - open / 0.4f
    if (look != null && !look.isReleased && left > 0f && look.size.width > 0) {
        // Faded here and not in the layer, which the card itself is drawn with.
        drawContext.canvas.saveLayer(size.toRect(), Paint().apply { alpha = left })
        scale(size.width / look.size.width, Offset.Zero) { drawLayer(look) }
        drawContext.canvas.restore()
    }
    drawRoundRect(edge, size = Size(size.width, now.height / scale), cornerRadius = CornerRadius(growCorner.toPx() / scale), style = Stroke(1.dp.toPx() / scale), alpha = 1 - open)
}.graphicsLayer {}  // the page is drawn once and only moved

private val growCorner = 20.dp
