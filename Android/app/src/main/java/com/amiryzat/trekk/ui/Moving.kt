package com.amiryzat.trekk.ui

import androidx.compose.animation.*
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.MutableTransitionState
import androidx.compose.animation.core.VisibilityThreshold
import androidx.compose.animation.core.spring
import androidx.compose.foundation.lazy.LazyItemScope
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.*
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.changedToUp
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.layout
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.layout.positionInParent
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import kotlin.math.PI

// How lists and cards change, as SwiftUI does it with `withAnimation(.snappy)`: everything is laid out in its new place at once,
// and only what is drawn glides there. So nothing is composed or measured while it moves, and scrolling never waits for it.

/** SwiftUI's spring(duration:bounce:). */
fun <T> springy(seconds: Float, bounce: Float = 0f, threshold: T? = null) = spring(1 - bounce, (2 * PI.toFloat() / seconds).let { it * it }, threshold)
/** SwiftUI's .snappy, which the iPhone app uses for filters, lists and whatever unfolds. */
fun <T> snappy(threshold: T? = null) = springy(0.5f, 0.15f, threshold)

/** Whether the list around glides. Cards and rows in it do then too, or their edges would come apart. */
val LocalMoves = staticCompositionLocalOf { false }

/** Items of this list fade in and out, and the others glide to their new places. Nothing in an item may change its height little by little: the items below would lag behind. */
fun LazyListScope.moving(content: LazyListScope.() -> Unit) = Moving(this).content()

private class Moving(private val list: LazyListScope) : LazyListScope by list {
    /** Items without a key of their own are told apart by their order among themselves. */
    private var loose = 0

    override fun item(key: Any?, contentType: Any?, content: @Composable LazyItemScope.() -> Unit) = list.item(key ?: "loose ${loose++}", contentType) { Glides(this) { content() } }

    override fun items(count: Int, key: ((Int) -> Any)?, contentType: (Int) -> Any?, itemContent: @Composable LazyItemScope.(Int) -> Unit) {
        val group = if (key == null) loose++ else 0
        list.items(count, key ?: { "loose $group $it" }, contentType) { Glides(this) { itemContent(it) } }
    }
}

@Composable
private fun Glides(place: LazyItemScope, content: @Composable () -> Unit) =
    Box(with(place) { Modifier.animateItem(snappy(), if (folding.intValue > 0) null else snappy(IntOffset.VisibilityThreshold), snappy()) }) { CompositionLocalProvider(LocalMoves provides true, content) }

/** A number on its way to where it belongs. The first one is there at once. */
private class Glide(private val scope: CoroutineScope) {
    private var at: Animatable<Float, *>? = null
    val value get() = at?.value
    fun to(end: Float) {
        val now = at ?: Animatable(end, 0.5f).also { at = it }
        if (now.targetValue != end) scope.launch { now.animateTo(end, snappy(0.5f)) }
    }
    fun set(end: Float) { at = Animatable(end, 0.5f) }
}

/** A [card] whose lower edge glides when its content gets taller or shorter. */
@Composable
fun Modifier.movingCard(radius: Dp): Modifier {
    if (!LocalMoves.current) return card(radius)
    val scope = rememberCoroutineScope()
    val edge = remember { Glide(scope) }
    val fill = c.card
    val line = c.hairline
    // Two layers: while the edge glides, neither what is in the card nor what is around it is drawn again.
    return graphicsLayer().onSizeChanged { if (folding.intValue > 0) edge.set(it.height.toFloat()) else edge.to(it.height.toFloat()) }.drawWithContent {
        val tall = edge.value ?: size.height
        val round = CornerRadius(radius.toPx())
        drawRoundRect(fill, size = Size(size.width, tall), cornerRadius = round)
        // What is new below the edge shows as the card reaches it.
        if (tall == size.height) drawContent() else clipRect(bottom = tall) { this@drawWithContent.drawContent() }
        val thin = 0.5.dp.toPx()
        drawRoundRect(line, Offset(thin / 2, thin / 2), Size(size.width - thin, tall - thin), CornerRadius(round.x - thin / 2), Stroke(thin))
    }.graphicsLayer()
}

/** Glides when something beside or above it in the same card changes its height. */
@Composable
fun Modifier.glides(): Modifier {
    if (!LocalMoves.current) return this
    val scope = rememberCoroutineScope()
    val top = remember { Glide(scope) }
    return layout { child, limits ->
        val placed = child.measure(limits)
        layout(placed.width, placed.height) {
            val y = coordinates?.positionInParent()?.y
            if (y == null) placed.place(0, 0) else {
                top.to(y)
                placed.placeWithLayer(0, 0) { translationY = (top.value ?: y) - y }
            }
        }
    }
}

/** What unfolds under a row of a form. */
@Composable
fun Unfold(open: Boolean, content: @Composable () -> Unit) = AnimatedVisibility(open,
    enter = fadeIn(snappy()) + expandVertically(snappy(IntSize.VisibilityThreshold), Alignment.Top), exit = fadeOut(snappy()) + shrinkVertically(snappy(IntSize.VisibilityThreshold), Alignment.Top)) { content() }

/** How many [Folds] are on their way. */
private val folding = mutableIntStateOf(0)

/** What a card in a list shows once it is tapped. Its height really changes, frame by frame, and meanwhile the list and the cards in it don't glide but follow its edge.
 *  With the height there at once, the cards from below the screen were in their places while the closing one still lay over them. */
@Composable
fun Folds(open: Boolean, fades: Boolean = true, content: @Composable () -> Unit) {
    val state = remember { MutableTransitionState(open) }
    state.targetState = open
    if (!state.isIdle) DisposableEffect(Unit) { folding.intValue++; onDispose { folding.intValue-- } }
    // Without a bounce: the edge would go past its place and come back.
    val enter = expandVertically(springy(0.4f, threshold = IntSize.VisibilityThreshold), Alignment.Top)
    val exit = shrinkVertically(springy(0.4f, threshold = IntSize.VisibilityThreshold), Alignment.Top)
    AnimatedVisibility(state, enter = if (fades) enter + fadeIn(springy(0.4f)) else enter,
        exit = if (fades) exit + fadeOut(springy(0.3f)) else exit) { content() }
}

private class MovingRow<T>(val key: Any, var item: T) {
    /** Where it belongs, and where it was seen when the rows last changed. */
    var y = 0f
    var from: Float? = null
    var alphaFrom = 0f
    var leaves = false
    fun y(at: Float) = from?.let { y + (it - y) * (1 - at) } ?: y
    fun alpha(at: Float) = (if (leaves) alphaFrom * (1 - at) else alphaFrom + (1 - alphaFrom) * at).coerceIn(0f, 1f)
}

private class MovingState<T> {
    /** The leaving ones first, so they lie under the others. */
    var rows = emptyList<MovingRow<T>>()
    /** From 0 to 1 after each change. Null at rest. */
    var clock: Animatable<Float, *>? = null
    val rested = mutableIntStateOf(0)
    private var started = false
    /** One row was taken out, such as a deleted one: it is gone before the row below has come up to its place. */
    private var quick = false
    fun alpha(row: MovingRow<T>, at: Float) = row.alpha(if (quick && row.leaves) (at * 2.5f).coerceAtMost(1f) else at)

    fun change(items: List<T>, key: (T) -> Any) {
        val first = !started
        started = true
        val old = rows.associateBy { it.key }
        val stay = items.map { item -> old[key(item)]?.also { it.item = item } ?: MovingRow(key(item), item) }
        if (first) stay.forEach { it.alphaFrom = 1f }
        if (first || rows.filter { !it.leaves } == stay) { rows = rows.filter { it.leaves } + stay; return }
        // From where everything is seen now, also in the middle of the last change.
        val at = Snapshot.withoutReadObservation { clock?.value } ?: 1f
        for (row in rows) { val alpha = alpha(row, at); row.from = row.y(at); row.alphaFrom = alpha }
        val kept = stay.toSet()
        for (row in rows) row.leaves = row !in kept
        quick = rows.count { it.leaves } == 1 && rows.containsAll(stay)
        rows = rows.filter { it.leaves } + stay
        clock = Animatable(0f)
    }

    suspend fun run(clock: Animatable<Float, *>) {
        clock.animateTo(1f, snappy(0.001f))
        rows = rows.filter { !it.leaves }
        for (row in rows) { row.from = null; row.alphaFrom = 1f }
        this.clock = null
        rested.intValue++
    }
}

/** [Rows] made from a list. In a list that glides, new ones fade in, the ones that go fade where they were, and the others move to their places. [inset] is where the lines start; null is no lines. */
@Composable
fun <T> MovingRows(items: List<T>, key: (T) -> Any, modifier: Modifier = Modifier, inset: Dp? = 50.dp, row: @Composable (T) -> Unit) {
    val moves = LocalMoves.current
    val kept = remember { MovingState<T>() }
    kept.rested.intValue
    val state = remember(items) { kept.also { it.change(items, key) } }
    val clock = state.clock.takeIf { moves }
    LaunchedEffect(clock) { if (clock != null) state.run(clock) }
    val rows = if (moves) state.rows else state.rows.filter { !it.leaves }
    val line = c.divider
    Layout({
        for (one in rows) key(one.key) {
            val item = one.item // taken out here, or a changed one would be missed: the row itself stays the same object
            Box(if (one.leaves) Modifier.gone() else Modifier, propagateMinConstraints = true) { row(item) }
        }
    }, modifier.drawWithContent {
        drawContent()
        val at = clock?.value ?: 1f
        if (inset != null) for (one in rows) {
            val y = one.y(at)
            if (if (one.leaves) y > 0.5f else one.y > 0f) drawLine(line, Offset(inset.toPx(), y), Offset(size.width, y), 1f, alpha = state.alpha(one, at))
        }
    }) { children, limits ->
        val placed = children.map { it.measure(limits.copy(minWidth = limits.maxWidth, minHeight = 0)) }
        var y = 0
        rows.forEachIndexed { i, one -> if (!one.leaves) { one.y = y.toFloat(); y += placed[i].height } else one.y = one.from ?: 0f }
        layout(limits.maxWidth, y) {
            rows.forEachIndexed { i, one ->
                // Each on a layer of its own while anything moves, or the ones that stand still are drawn again for every frame.
                if (clock == null) placed[i].place(0, one.y.toInt())
                else placed[i].placeWithLayer(0, 0) { val at = clock.value; translationY = one.y(at); alpha = state.alpha(one, at); compositingStrategy = CompositingStrategy.ModulateAlpha }
            }
        }
    }
}

/** On its way out: it can't be tapped or read out any more, but a swipe on it still scrolls. */
private fun Modifier.gone() = clearAndSetSemantics {}.pointerInput(Unit) {
    awaitPointerEventScope { while (true) awaitPointerEvent(PointerEventPass.Initial).changes.forEach { if (it.changedToUp()) it.consume() } }
}

/** The figures of a chart on their way from what is drawn to what is true now, together with the amounts and rows around it. Only when payments changed: for another filter or period they are there at once.
 *  [away] is where a figure comes from when it is new and goes to when it is gone: nothing, unless it says otherwise. Read it while drawing, so nothing is composed again. */
@Composable
fun gliding(figures: Map<Any, Float>, away: (Any, Float) -> Float = { _, _ -> 0f }): Gliding {
    val book = LocalBook.current
    val state = remember { Gliding() }
    remember(book, figures) { state.to(figures, book, away) } // while composing, so the new figures are never seen before they glide
    val clock = state.clock
    LaunchedEffect(clock) { clock?.animateTo(1f, springy(0.5f, threshold = 0.001f)) }
    return state
}

class Gliding {
    private var from = emptyMap<Any, Float>()
    private var goal: Map<Any, Float>? = null
    private var source: Any? = null
    /** From 0 to 1 after each change. */
    internal var clock by mutableStateOf<Animatable<Float, *>?>(null)
        private set

    operator fun get(key: Any): Float {
        val end = goal?.get(key) ?: 0f
        val at = clock?.value ?: 1f
        return if (at >= 1f) end else (from[key] ?: end).let { it + (end - it) * at }
    }

    internal fun to(figures: Map<Any, Float>, source: Any, away: (Any, Float) -> Float) = Snapshot.withoutReadObservation {
        val before = goal
        val glides = before != null && source !== this.source
        this.source = source
        if (figures == before) return@withoutReadObservation
        if (glides) {
            // From where everything is drawn now, also in the middle of the last change.
            val now = before!!.keys.associateWith(::get)
            goal = figures + before.filterKeys { it !in figures }.mapValues { (key, value) -> away(key, value) }
            from = now + figures.filterKeys { it !in now }.mapValues { (key, value) -> away(key, value) }
            clock = Animatable(0f)
        } else { goal = figures; clock = null }
    }
}

/** For a list that glides inside one that doesn't. */
@Composable
fun Moves(content: @Composable () -> Unit) = CompositionLocalProvider(LocalMoves provides true, content = content)
