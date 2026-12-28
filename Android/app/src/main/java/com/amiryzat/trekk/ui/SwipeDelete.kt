package com.amiryzat.trekk.ui

import androidx.compose.animation.core.Animatable
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Paint
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.withSaveLayer
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.PointerEventType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.amiryzat.trekk.R
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** The row that shows its Delete. There is only ever one. */
class Swiped(val close: () -> Unit) {
    /** Asked only when a finger comes down: worked out for each row at every step, it slowed the lists down. */
    var row: LayoutCoordinates? = null
    val place get() = row?.takeIf { it.isAttached }?.boundsInRoot() ?: Rect.Zero
}

/** A touch anywhere but on the swiped row closes it, as on the iPhone. The touch still does what it was meant for. */
fun Modifier.closesSwiped(ui: Ui) = pointerInput(ui) {
    awaitPointerEventScope {
        while (true) {
            val event = awaitPointerEvent(PointerEventPass.Initial)
            val open = ui.swiped ?: continue
            if (event.type == PointerEventType.Press && event.changes.none { it.position in open.place }) open.close()
        }
    }
}

/** Between the amount and the button. */
private val gap = 12.dp

/** A swipe to the left shows Delete and stops there: it never deletes by itself, and the tap on Delete is the answer, so nothing asks again. Screen readers get it as an action.
 *  [inside]: the row is in a card that reaches this much further. It stays in it then, and fades out towards its edge. Without it the row is a card itself.
 *  The iPhone's is `swipeToDelete`; both look and move alike. */
@Composable
fun SwipeDelete(name: String, onDelete: () -> Unit, inside: Dp? = null, word: String = "Delete", icon: Int = R.drawable.ic_delete, content: @Composable () -> Unit) {
    val ui = LocalUi.current
    val scope = rememberCoroutineScope()
    // The word grows with the text size.
    val button = with(LocalDensity.current) { 40.dp + 44.sp.toDp() }
    // A row as wide as its card keeps the button off the edge.
    val end = if (inside == 0.dp) 12.dp else 0.dp
    val room = with(LocalDensity.current) { (button + gap + end).toPx() }
    val x = remember { Animatable(0f) }
    var open by remember { mutableStateOf(false) }
    val shows by remember { derivedStateOf { x.value < 0f } }
    val me = remember { arrayOfNulls<Swiped>(1) }
    fun settle(opens: Boolean, speed: Float = 0f) {
        open = opens
        if (!opens && ui.swiped === me[0]) ui.swiped = null
        scope.launch { x.animateTo(if (opens) -room else 0f, snappy(0.5f), speed) }
    }
    val self = remember { Swiped { settle(false) }.also { me[0] = it } }
    DisposableEffect(Unit) { onDispose { if (ui.swiped === self) ui.swiped = null } }
    var pulled by remember { mutableFloatStateOf(0f) }

    Box(Modifier.onGloballyPositioned { self.row = it }
        .semantics { customActions = listOf(CustomAccessibilityAction("$word $name") { onDelete(); true }) }
        .then(if (inside == null) Modifier else Modifier.drawWithContent {
            if (x.value == 0f) return@drawWithContent drawContent()
            // Not to the very edge: the card's corner is round.
            val left = 3.dp.toPx() - inside.toPx()
            val all = Rect(left, 0f, size.width + inside.toPx(), size.height)
            drawContext.canvas.withSaveLayer(all, Paint()) {
                drawContent()
                drawRect(Brush.horizontalGradient(listOf(Color.Transparent, Color.Black), left, left + 18.dp.toPx()), all.topLeft, all.size, blendMode = BlendMode.DstIn)
            }
        })
        .draggable(rememberDraggableState { by ->
            pulled = (pulled + by).coerceAtMost(0f)
            // Past the button it only gives a little: there is nothing further.
            val to = if (pulled < -room) -room + (pulled + room) * 0.2f else pulled
            scope.launch { x.snapTo(to) }
        }, Orientation.Horizontal, onDragStarted = {
            // Caught where it is, also while it moves.
            pulled = x.value
            ui.swiped?.takeIf { it !== self }?.close?.invoke()
            ui.swiped = self
        }, onDragStopped = { speed -> settle(x.value + speed * 0.1f < -room / 2, speed) })) {
        if (shows) Box(Modifier.matchParentSize().padding(end = end).padding(vertical = if (inside == null) 0.dp else 4.dp), Alignment.CenterEnd) {
            Row(Modifier.graphicsLayer {
                // Only as large as the room the row has left, or it would lie under the amount.
                val part = ((-x.value - (gap + end).toPx()) / button.toPx()).coerceIn(0f, 1f)
                alpha = part; scaleX = part; scaleY = part; transformOrigin = TransformOrigin(1f, 0.5f)
            }
                // As round as the corner of the card it is in or stands beside.
                .width(button).fillMaxHeight().clip(RoundedCornerShape(if (inside == null) 18.dp else 14.dp)).background(c.delete)
                .clickable(open, role = Role.Button) {
                    open = false // once only
                    onDelete()
                    // It fades out as it stands. If it is still there after that, it wasn't deleted.
                    scope.launch { delay(600); settle(false) }
                }, Arrangement.spacedBy(5.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
                Icon(painterResource(icon), null, Modifier.size(17.dp), c.onDelete)
                Text(word, style = F.caption.semi, color = c.onDelete, maxLines = 1)
            }
        }
        Box(Modifier.graphicsLayer { translationX = x.value }) {
            content()
            // A tap on the open row closes it instead of opening the page.
            if (open) Box(Modifier.matchParentSize().pointerInput(Unit) { detectTapGestures { settle(false) } })
        }
    }
}
