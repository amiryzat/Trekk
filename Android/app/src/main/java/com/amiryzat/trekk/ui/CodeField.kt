package com.amiryzat.trekk.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibilityScope
import androidx.compose.animation.EnterExitState
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.*
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.selection.LocalTextSelectionColors
import androidx.compose.foundation.text.selection.TextSelectionColors
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import com.amiryzat.trekk.R
import kotlin.math.PI
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.cancelChildren
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

// Port of CodeField.swift; change both.

/** The page that asks for the code from an email, without its button. [words] are said instead when only a link was sent: there is no code to type then. */
@Composable
fun CodePage(address: String, boxes: CodeBoxes, wrong: String?, words: String? = null, changed: () -> Unit) = Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
    Box(Modifier.padding(top = 12.dp).size(72.dp).card(20.dp), Alignment.Center) { Icon(painterResource(R.drawable.ic_mail), null, Modifier.size(28.dp), c.text) }
    Text("Check your inbox", Modifier.padding(top = 16.dp, bottom = 6.dp).semantics { heading() }, style = F.title2.bold, color = c.text, textAlign = TextAlign.Center)
    Text(buildAnnotatedString {
        if (words != null) append(words)
        else { append("Enter the 6-digit code sent to\n"); withStyle(SpanStyle(c.text, fontWeight = FontWeight.Medium)) { append(address) } }
    }, style = F.body, color = c.muted, textAlign = TextAlign.Center)
    if (words == null) CodeField(boxes, changed)
    Mistake(wrong.takeIf { boxes.stage != CodeBoxes.Stage.WRONG || boxes.isSaid }, F.subhead, TextAlign.Center)
}

@Composable
fun ResendLine(sentAt: Long, enabled: Boolean, again: () -> Unit) = Row(verticalAlignment = Alignment.CenterVertically) {
    val left = secondsLeft(sentAt)
    Text("Didn't get it?", style = F.subhead, color = c.text)
    Link(buildAnnotatedString {
        if (left > 0) withStyle(SpanStyle(c.muted, fontWeight = FontWeight.Normal, fontFeatureSettings = "tnum")) { append("Resend in ${countdown(left)}") }
        else withStyle(SpanStyle(c.apricot)) { append("Resend") }
    }, enabled && left == 0L, 44.dp, onClick = again)
}

/** SwiftUI's spring(duration:bounce:). */
private fun springy(seconds: Float, bounce: Float = 0f) = spring<Float>(1 - bounce, (2 * PI.toFloat() / seconds).let { it * it })

/** What was typed, and what the boxes make of it. */
class CodeBoxes(private val scope: CoroutineScope) {
    enum class Stage { TYPING, CHECKING, RIGHT, WRONG }
    enum class Form { BOXES, WIDE, DROP, PILL }

    var code by mutableStateOf(""); private set
    var stage by mutableStateOf(Stage.TYPING); private set
    /** What the boxes show. The code itself is emptied at once after a mistake, these fall out one by one. */
    var digits by mutableStateOf(""); private set
    var form by mutableStateOf(Form.BOXES); private set
    var isRed by mutableStateOf(false); private set
    var isGreen by mutableStateOf(false); private set
    /** The boxes have shown the mistake, so it can be explained. */
    var isSaid by mutableStateOf(false); private set
    var move: AnimationSpec<Float> = springy(0.25f); private set
    var rise: AnimationSpec<Float> = springy(0.3f, 0.15f); private set
    private var last: Job? = null

    /** False when nothing changed. */
    fun type(typed: String): Boolean {
        val all = typed.filter { it in '0'..'9' }
        val next = if (all.length - code.length >= codeLength) all.takeLast(codeLength) else all.take(codeLength) // pasted over the start of another try
        if (next == code || stage == Stage.CHECKING || stage == Stage.RIGHT) return false
        show(next) // the next try doesn't wait for the last one to be cleared
        return true
    }
    fun clear() = show("")
    private fun show(typed: String) {
        scope.coroutineContext.cancelChildren()
        last = null
        if (form != Form.BOXES) { move = springy(0.25f); form = Form.BOXES }
        isRed = false; isGreen = false; isSaid = false
        rise = springy(0.3f, 0.15f)
        code = typed; digits = typed; stage = Stage.TYPING
    }
    /** A quick answer waits until the boxes have closed. */
    private fun play(next: Stage, steps: suspend () -> Unit) {
        stage = next
        val before = last
        last = scope.launch { before?.join(); steps() }
    }
    fun checking() = play(Stage.CHECKING) {
        isSaid = false
        delay(160) // the last digit is seen first
        move = springy(0.2f); form = Form.DROP
        delay(170)
        move = springy(0.35f, 0.25f); form = Form.PILL
        delay(450)
    }
    /** Returns when it was there long enough to be seen. */
    suspend fun right() {
        play(Stage.RIGHT) { isGreen = true }
        delay(1500)
    }
    fun wrong() {
        code = ""
        play(Stage.WRONG) {
            isRed = true; isSaid = true
            move = springy(0.14f); form = Form.DROP
            delay(120)
            move = springy(0.3f, 0.2f); form = Form.WIDE
            delay(420)
            move = springy(0.35f, 0.2f); form = Form.BOXES
            rise = tween(180, easing = EaseIn)
            while (digits.isNotEmpty()) { digits = digits.dropLast(1); delay(45) }
            delay(150)
            isRed = false
        }
    }
}

@Composable
fun rememberCodeBoxes(): CodeBoxes { val scope = rememberCoroutineScope(); return remember { CodeBoxes(scope) } }

private val high = 60.dp
private val inset = 5.dp
private val gap = 7.dp
private val green = Color(0xFF168A42)

/**
 * Six boxes for a code. A ring moves along as digits rise into them. When the last one is in, the boxes flow together into
 * "Verifying", which turns green, or opens again in red and lets the digits fall out.
 * The real text field lies invisible on top, so pasting, the code offered by the keyboard and TalkBack work as in any other.
 */
@Composable
private fun CodeField(boxes: CodeBoxes, changed: () -> Unit) {
    val haptic = LocalHapticFeedback.current
    LaunchedEffect(boxes.isGreen) { if (boxes.isGreen) haptic.performHapticFeedback(HapticFeedbackType.Confirm) }
    LaunchedEffect(boxes.isRed) { if (boxes.isRed) haptic.performHapticFeedback(HapticFeedbackType.Reject) }
    var typing by remember { mutableStateOf(false) }
    val real = LocalDensity.current
    val words = real.fontScale.coerceAtMost(1.35f) // larger digits don't fit the boxes
    CompositionLocalProvider(LocalDensity provides Density(real.density, words)) {
        BoxWithConstraints(Modifier.padding(top = 24.dp, bottom = 16.dp).fillMaxWidth().height(high), Alignment.Center) {
            val box = ((maxWidth - inset * 2 - gap * 5) / 6).coerceAtMost(46.dp)
            val step = (box + gap).value
            val form = boxes.form
            val isOpen = form == CodeBoxes.Form.BOXES || form == CodeBoxes.Form.WIDE
            val spreads = when (form) { CodeBoxes.Form.BOXES -> 1f; CodeBoxes.Form.WIDE -> 1.08f; else -> 0.2f }
            val spread = animateFloatAsState(spreads, boxes.move, label = "spread")
            val width = animateFloatAsState(when (form) {
                CodeBoxes.Form.DROP -> 88f
                CodeBoxes.Form.PILL -> 156 * words
                else -> inset.value * 2 + box.value + 5 * step * spreads
            }, boxes.move, label = "width")
            val gone = animateFloatAsState(if (isOpen) 0f else 1f, boxes.move, label = "gone")
            val away = animateFloatAsState(if (form == CodeBoxes.Form.PILL) 0f else 1f, boxes.move, label = "away")
            val card = c.card
            val hairline = c.hairline
            Box(Modifier.fillMaxSize().drawBehind { capsule(width.value.dp.toPx(), size.height, card); capsule(width.value.dp.toPx(), size.height, hairline, Stroke(0.5.dp.toPx())) })

            // MARK: The boxes
            Box(Modifier.fillMaxSize().clearAndSetSemantics {}.graphicsLayer { faded(gone.value) }, Alignment.Center) {
                val fill by animateColorAsState(if (boxes.isRed) c.error.copy(alpha = 0.16f) else c.text.copy(alpha = 0.1f), if (boxes.isRed) snap() else tween(250), label = "fill")
                val ink by animateColorAsState(if (boxes.isRed) c.error else c.text, if (boxes.isRed) snap() else tween(250), label = "ink")
                for (number in 0 until codeLength) {
                    val digit = boxes.digits.getOrNull(number)
                    val last = remember { charArrayOf(' ') } // while it leaves
                    if (digit != null) last[0] = digit
                    val up = animateFloatAsState(if (digit != null) 1f else 0f, boxes.rise, label = "digit")
                    Box(Modifier.size(box, high - inset * 2).graphicsLayer { translationX = (number - 2.5f) * step * spread.value * density }.drawBehind { drawPath(boxPath(number.toFloat(), 0f), fill) }, Alignment.Center) {
                        Text(last[0].toString(), Modifier.graphicsLayer {
                            val down = (1 - up.value).coerceAtLeast(0f)
                            translationY = 14.dp.toPx() * (1 - up.value)
                            alpha = up.value.coerceIn(0f, 1f)
                            blurred(down * 4)
                        }, style = F.title3, color = ink)
                    }
                }
            }

            // MARK: The ring
            val shows = typing && form == CodeBoxes.Form.BOXES && !boxes.isRed && boxes.digits.length < codeLength
            val seen = animateFloatAsState(if (shows) 1f else 0f, tween(200), label = "ring")
            val at = animateFloatAsState(boxes.digits.length.coerceAtMost(codeLength - 1).toFloat(), boxes.rise, label = "at")
            var cursor by remember { mutableStateOf(true) }
            if (shows) LaunchedEffect(boxes.digits) { cursor = true; while (true) { delay(550); cursor = !cursor } }
            val accent = c.controlAccent
            Box(Modifier.size(box, high - inset * 2).graphicsLayer { translationX = (at.value - 2.5f) * step * density; alpha = seen.value }.drawBehind {
                drawPath(boxPath(at.value, 1.dp.toPx()), accent, style = Stroke(2.dp.toPx()))
                if (cursor) drawLine(accent, center - Offset(0f, 9.dp.toPx()), center + Offset(0f, 9.dp.toPx()), 2.dp.toPx(), StrokeCap.Round)
            })

            // MARK: The pill
            val isGreen = boxes.isGreen
            val back by animateColorAsState(if (isGreen) green else c.text.copy(alpha = 0.1f), tween(350), label = "pill")
            val front by animateColorAsState(if (isGreen) Color.White else c.text, tween(350), label = "word")
            Row(Modifier.fillMaxSize().clearAndSetSemantics { liveRegion = LiveRegionMode.Polite; if (isGreen) contentDescription = "Verified" }
                .graphicsLayer { faded(away.value) }.drawBehind { capsule((width.value.coerceAtMost(156 * words * 1.2f).dp - inset * 2).toPx(), size.height - inset.toPx() * 2, back) },
                Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
                Turned(isGreen) { done, hidden ->
                    Box(Modifier.size(16.dp).graphicsLayer { alpha = 1 - hidden.value; if (done) { scaleX = 1 - 0.6f * hidden.value; scaleY = scaleX } }, Alignment.Center) {
                        if (done) Icon(painterResource(R.drawable.ic_check), null, Modifier.requiredSize(20.dp), front) else if (away.value < 1f) Turning(front)
                    }
                }
                Row {
                    Text("Verif", style = F.headline, color = front)
                    Turned(isGreen) { done, hidden -> Text(if (done) "ied" else "ying", Modifier.graphicsLayer { faded(hidden.value) }, style = F.headline, color = front, maxLines = 1, softWrap = false) }
                }
            }

            // MARK: What is really typed into. The cursor stays at the end, where the ring is.
            val none = remember { TextSelectionColors(Color.Transparent, Color.Transparent) }
            val focus = remember { FocusRequester() }
            LaunchedEffect(Unit) { focus.requestFocus() }
            CompositionLocalProvider(LocalTextSelectionColors provides none) {
                BasicTextField(TextFieldValue(boxes.code, TextRange(boxes.code.length)), { if (boxes.type(it.text)) changed() },
                    Modifier.fillMaxSize().focusRequester(focus).onFocusChanged { typing = it.isFocused }.semantics { contentDescription = "Code"; contentType = ContentType.SmsOtpCode },
                    textStyle = TextStyle(Color.Transparent, textAlign = TextAlign.Center), cursorBrush = SolidColor(Color.Transparent), singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number, imeAction = ImeAction.Done), keyboardActions = KeyboardActions(onDone = {}),
                    decorationBox = { Box(Modifier.fillMaxSize(), Alignment.Center) { it() } })
            }
        }
    }
}

/** Swaps what is written before for after. The width follows. */
@Composable
private fun Turned(done: Boolean, content: @Composable AnimatedVisibilityScope.(Boolean, State<Float>) -> Unit) =
    AnimatedContent(done, transitionSpec = { (EnterTransition.None togetherWith ExitTransition.None).using(SizeTransform(clip = false) { _, _ -> tween(350) }) }, label = "turned") {
        content(it, transition.animateFloat({ tween(350) }, label = "hidden") { state -> if (state == EnterExitState.Visible) 0f else 1f })
    }

@Composable
private fun Turning(color: Color) {
    val turn = rememberInfiniteTransition(label = "spinner").animateFloat(0f, 360f, infiniteRepeatable(tween(900, easing = LinearEasing)), label = "turn")
    Canvas(Modifier.size(13.dp).graphicsLayer { rotationZ = turn.value }) { drawArc(color, 0f, 252f, false, style = Stroke(2.dp.toPx(), cap = StrokeCap.Round)) }
}

private fun GraphicsLayerScope.faded(gone: Float) { alpha = (1 - gone).coerceIn(0f, 1f); blurred(gone * 8) }
/** Nothing happens below Android 12. */
private fun GraphicsLayerScope.blurred(points: Float) { renderEffect = if (points > 0.2f) (points * 1.7f).dp.toPx().let { BlurEffect(it, it, TileMode.Decal) } else null }

private fun DrawScope.capsule(width: Float, height: Float, color: Color, style: androidx.compose.ui.graphics.drawscope.DrawStyle = androidx.compose.ui.graphics.drawscope.Fill) =
    drawRoundRect(color, Offset((size.width - width) / 2, (size.height - height) / 2), Size(width, height), CornerRadius(height / 2), style)

/** The box at [place], also between two. The outer ones follow the round ends. */
private fun DrawScope.boxPath(place: Float, inner: Float): Path {
    fun corner(share: Float) = CornerRadius(13.dp.toPx() + (size.height / 2 - 13.dp.toPx()) * share.coerceIn(0f, 1f) - inner)
    val start = corner(1 - place)
    val end = corner(place - (codeLength - 2))
    return Path().apply { addRoundRect(RoundRect(inner, inner, size.width - inner, size.height - inner, start, end, end, start)) }
}
