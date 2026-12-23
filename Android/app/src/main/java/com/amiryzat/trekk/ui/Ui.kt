package com.amiryzat.trekk.ui

import androidx.activity.compose.PredictiveBackHandler
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.dp
import com.amiryzat.trekk.Book
import com.amiryzat.trekk.Edit
import com.amiryzat.trekk.Store
import com.amiryzat.trekk.domain.Problem
import com.amiryzat.trekk.domain.Transaction
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlin.coroutines.cancellation.CancellationException

val LocalUi = staticCompositionLocalOf<Ui> { error("No Ui") }
val LocalBook = compositionLocalOf<Book> { error("No Book") }
val LocalScreen = staticCompositionLocalOf<Screen?> { null }

private val ease = CubicBezierEasing(0.2f, 0f, 0f, 1f)

/** One page on top of the tabs. A form rises from the bottom, a page comes in from the right. */
class Screen(val form: Boolean, val content: @Composable () -> Unit) {
    val shown = Animatable(0f)
    /** How far the back gesture has gone. */
    var pull by mutableFloatStateOf(0f)
    var closing = false
}

/** Where the user is, and every write made from the screens. */
class Ui(private val store: Store, private val scope: CoroutineScope) {
    val stack = mutableStateListOf<Screen>()
    var problem by mutableStateOf<Pair<String, String>?>(null)
    var busy by mutableStateOf(false)
        private set

    fun push(form: Boolean = false, content: @Composable () -> Unit) {
        val screen = Screen(form, content)
        stack += screen
        scope.launch { screen.shown.animateTo(1f, tween(340, easing = ease)) }
    }

    fun close(screen: Screen?) {
        if (screen == null || screen.closing) return
        screen.closing = true
        scope.launch { try { screen.shown.animateTo(0f, tween(240, easing = ease)) } finally { stack -= screen } }
    }
    fun back() = close(stack.lastOrNull { !it.closing })

    /** Runs off the main thread. A [Problem] says what to tell the user; nothing was saved then. */
    fun <T> write(failed: String = "Couldn't save", then: (T) -> Unit = {}, block: Edit.() -> T) {
        if (busy) return
        busy = true
        scope.launch {
            try {
                val result = withContext(Dispatchers.IO) { store.write { block() } }
                busy = false
                then(result)
            } catch (e: CancellationException) { throw e } catch (e: Exception) {
                problem = failed to if (e is Problem) e.message!! else "Something went wrong saving your data. Please try again."
            } finally { busy = false }
        }
    }
    /** Saves a form and closes it. */
    fun save(failed: String = "Couldn't save", block: Edit.() -> Unit) {
        val form = stack.lastOrNull { !it.closing }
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
        val screen = ui.stack.lastOrNull { !it.closing }
        try {
            progress.collect { screen?.pull = it.progress }
            ui.close(screen)
        } catch (e: CancellationException) { screen?.pull = 0f; throw e }
    }
    Box(Modifier.fillMaxSize()) {
        Layer(ui, -1, null, root)
        ui.stack.forEachIndexed { i, screen -> key(screen) { Layer(ui, i, screen) { CompositionLocalProvider(LocalScreen provides screen, content = screen.content) } } }
    }
    ui.problem?.let { (title, text) ->
        AlertDialog({ ui.problem = null }, { TextButton({ ui.problem = null }) { Text("OK", color = c.amber) } }, title = { Text(title, style = F.title3) },
            text = { Text(text, style = F.subhead, color = c.muted) }, containerColor = c.card)
    }
}

@Composable
private fun Layer(ui: Ui, index: Int, screen: Screen?, content: @Composable BoxScope.() -> Unit) {
    val above = ui.stack.getOrNull(index + 1)
    val covered = above != null && !above.closing
    // Pages below stay alive, so what was typed or scrolled there is kept, but they can't be drawn, touched or read out.
    Box(Modifier.fillMaxSize().then(if (covered) Modifier.clearAndSetSemantics {} else Modifier)
        .drawWithContent { if (above == null || above.shown.value < 1f || above.pull > 0f) drawContent() }
        .graphicsLayer {
            if (above != null && !above.form) translationX = -size.width * 0.2f * above.shown.value * (1 - above.pull)
            if (screen == null) return@graphicsLayer
            val hidden = 1 - screen.shown.value
            if (screen.form) translationY = size.height * hidden else translationX = size.width * hidden
            if (screen.pull > 0) {
                scaleX = 1 - 0.08f * screen.pull; scaleY = scaleX
                shape = RoundedCornerShape((28 * screen.pull).dp); clip = true
            }
        }.pointerInput(Unit) {}, content = content)
}
