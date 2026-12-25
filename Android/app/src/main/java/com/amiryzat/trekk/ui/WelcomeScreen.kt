package com.amiryzat.trekk.ui

import android.animation.ValueAnimator
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import androidx.activity.compose.BackHandler
import androidx.compose.animation.*
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.zIndex
import com.amiryzat.trekk.CloudError
import com.amiryzat.trekk.R
import com.amiryzat.trekk.Sync
import com.amiryzat.trekk.passwordProblem
import com.amiryzat.trekk.domain.LogoDots
import com.amiryzat.trekk.domain.Username
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.sin

/** Opens Google's page in the browser. The browser comes back through MainActivity. */
fun Sync.openGoogle(context: Context) = startLogin { page ->
    try { context.startActivity(Intent(Intent.ACTION_VIEW, page).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
    catch (_: ActivityNotFoundException) { throw CloudError.NoBrowser() }
}

private const val moveMs = 420

/**
 * Signing in and signing up: the first page of a new phone, the page after Sign Out, and what Backup & Sync opens ([opened]).
 * One thing at a time. The pages slide, and the main button stays where the thumb is and rides up with the keyboard.
 * [done] opens the app: after the first sync, or when the user goes on without waiting. Port of WelcomeView.swift; change both.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun Welcome(opened: Boolean = false, done: () -> Unit) {
    val context = LocalContext.current
    val keyboard = LocalSoftwareKeyboardController.current
    val sync = remember { Sync.get(context) }
    val state by sync.state.collectAsState()
    val passwords by produceState<Boolean?>(null) { value = sync.passwordIsOn() }
    var form by rememberSaveable { mutableStateOf(false) }
    var creating by rememberSaveable { mutableStateOf(false) }
    var name by rememberSaveable { mutableStateOf("") }
    // Never remembered beyond this page, and never written down.
    var password by remember { mutableStateOf("") }
    var again by remember { mutableStateOf("") }
    var problem by remember { mutableStateOf<String?>(null) }
    /** Something was sent from here, so what went wrong belongs here. */
    var tried by rememberSaveable { mutableStateOf(false) }
    var removing by remember { mutableStateOf(false) }
    var explaining by remember { mutableStateOf(false) }
    var forgot by remember { mutableStateOf(false) }

    val signedIn = state.email != null
    val waiting = signedIn && (state.busy || state.error == null)
    val synced = signedIn && state.lastSynced != null && !state.busy && state.error == null
    LaunchedEffect(synced) { if (synced) done() }

    fun go(toForm: Boolean, create: Boolean = false) {
        problem = null; tried = false; again = ""
        // Only the keyboard goes: a cleared focus jumps to the first field and opens it again.
        if (toForm) creating = create else { password = ""; keyboard?.hide() }
        form = toForm
    }
    LaunchedEffect(signedIn) { if (signedIn) go(false) }
    // Read when it is needed: the keyboard's Done keeps the first `send` it was given.
    val ready by remember { derivedStateOf { name.isNotBlank() && password.isNotEmpty() && (!creating || again.isNotEmpty()) } }
    fun send() {
        if (!ready || state.busy) return
        problem = if (creating) Username.problem(name.trim()) ?: passwordProblem(password, again) else null
        if (problem != null) return
        tried = true
        if (creating) sync.signUp(name.trim(), password) else sync.logIn(name, password)
    }
    BackHandler(form) { if (!state.busy) go(false) }

    if (removing) Ask("Remove the data from this phone?", "Trekk starts empty. What is in your account stays there, and you get it back when you sign in." + unsavedWarning(state.unsaved),
        "Remove and Continue", close = { removing = false }) { sync.startWithoutAccount(done) }
    if (explaining) Explain("What gets uploaded?", "With an account, everything in Trekk is uploaded to it, including the text of bank alerts in Review. Verification codes are never saved. Without an account, your data stays on this phone.") { explaining = false }
    if (forgot) Explain("Forgot your password?", "Continue with Google, then set a new one in More → Profile. An account with only a username has no email, so its password can't be reset.") { forgot = false }
    ReplaceDataQuestion()

    Box(Modifier.fillMaxSize().background(c.canvas).glow().windowInsetsPadding(WindowInsets.systemBars.union(WindowInsets.displayCutout)), Alignment.TopCenter) {
        Column(Modifier.widthIn(max = 520.dp).fillMaxSize().padding(start = 24.dp, end = 24.dp, bottom = 12.dp)) {
            Box(Modifier.height(44.dp)) {
                androidx.compose.animation.AnimatedVisibility(form, enter = fadeIn(tween(moveMs)), exit = fadeOut(tween(moveMs))) {
                    Box(Modifier.offset(x = (-12).dp).size(44.dp).clip(CircleShape).clickable(form && !state.busy, role = Role.Button) { go(false) }, Alignment.Center) {
                        Icon(painterResource(R.drawable.ic_chevron_left), "Back", Modifier.size(28.dp), c.text)
                    }
                }
            }
            AnimatedContent(form, Modifier.weight(1f).fillMaxWidth(), {
                val side = if (targetState) 1 else -1 // the start page lives on the left, the form on the right
                (slideInHorizontally(tween(moveMs)) { side * it } + fadeIn(tween(moveMs)) togetherWith slideOutHorizontally(tween(moveMs)) { -side * it } + fadeOut(tween(moveMs))).using(null)
            }, label = "page") { shown ->
                if (shown) Form(creating, name, { name = it }, password, { password = it }, again, { again = it }, ::send) { forgot = true }
                else Start(when { signedIn -> if (waiting) "Getting your data…" else "Almost there"; state.signedOut -> "Welcome back"; else -> "Trekk" }, when {
                    signedIn -> if (waiting) "This takes a moment." else "You're signed in, but your data isn't here yet."
                    !state.signedOut -> "Know where your money goes."
                    state.unsaved == 0 -> "Your data is safe. Sign in to open it."
                    else -> "Your data is safe. ${plural(state.unsaved, "change")} will upload when you sign in."
                }, waiting)
            }
            val message = problem ?: state.error.takeIf { tried || signedIn }
            if (message != null && !state.busy) Text(message, Modifier.fillMaxWidth().padding(top = 16.dp).semantics { liveRegion = LiveRegionMode.Polite }, style = F.subhead, color = c.error, textAlign = TextAlign.Center)
            AnimatedVisibility(!waiting, enter = fadeIn(tween(moveMs)) + expandVertically(tween(moveMs)), exit = fadeOut(tween(120)) + shrinkVertically(tween(moveMs))) {
                Column {
                    Spacer(Modifier.height(16.dp))
                    AnimatedVisibility(!form && !signedIn, enter = slideInHorizontally(tween(moveMs)) { -it } + fadeIn(tween(moveMs)), exit = slideOutHorizontally(tween(moveMs)) { -it } + fadeOut(tween(moveMs))) {
                        Pill(c.text, Modifier.padding(top = 16.dp, bottom = 12.dp), enabled = !state.busy && !form, onClick = { problem = null; tried = true; sync.openGoogle(context) }) {
                            if (state.busy) Spinner(c.canvas) else Image(painterResource(R.drawable.ic_google), null, Modifier.size(20.dp))
                            Text("Continue with Google", style = F.headline, color = c.canvas, textAlign = TextAlign.Center)
                        }
                    }
                    // The button that never leaves. On the first page it opens the form, on the form it sends it.
                    val sends = form || signedIn
                    if (sends || passwords != false) {
                        val fill by animateColorAsState(if (sends) c.actionFill else c.raised, tween(moveMs), label = "fill")
                        val ink by animateColorAsState(if (sends) c.onAction else c.text, tween(moveMs), label = "ink")
                        Pill(fill, enabled = !state.busy && (!form || ready), onClick = { if (signedIn) sync.now() else if (form) send() else go(true) }) {
                            if (sends && state.busy) Spinner(ink)
                            AnimatedContent(if (signedIn) "Try Again" else if (!form) "Use a username" else if (creating) "Create Account" else "Log In", transitionSpec = {
                                (fadeIn(tween(moveMs / 2, moveMs / 4)) togetherWith fadeOut(tween(moveMs / 4))).using(SizeTransform(clip = false))
                            }, contentAlignment = Alignment.Center, label = "label") { Text(it, style = F.headline, color = ink, textAlign = TextAlign.Center) }
                        }
                    }
                    // Both sets of links keep their room and the keyboard slides over it, so the button only moves with the keyboard.
                    val covered = WindowInsets.ime
                    val bars = WindowInsets.navigationBars
                    Box(Modifier.fillMaxWidth().padding(top = 12.dp).layout { links, room ->
                        val it = links.measure(room)
                        layout(it.width, maxOf(it.height, covered.getBottom(this) - bars.getBottom(this) - 12.dp.roundToPx())) { it.place(0, 0) }
                    }, Alignment.TopCenter) {
                        Column(Modifier.shown(!form), horizontalAlignment = Alignment.CenterHorizontally) {
                            Link(if (signedIn) "Continue, sync later" else if (opened) "Not now" else "Continue without an account", !form && !state.busy, 44.dp) { if (state.signedOut) removing = true else done() }
                            if (!signedIn) Box(Modifier.heightIn(min = 32.dp).clip(CircleShape).clickable(!form && !state.busy, role = Role.Button) { explaining = true }.padding(horizontal = 12.dp), Alignment.Center) {
                                Text("What gets uploaded?", style = F.footnote, color = c.muted, textAlign = TextAlign.Center)
                            }
                        }
                        val open = form && !WindowInsets.isImeVisible
                        Box(Modifier.shown(open).heightIn(min = 44.dp).clip(CircleShape).clickable(open && !state.busy, role = Role.Button) { go(true, !creating) }.padding(horizontal = 12.dp), Alignment.Center) {
                            Text(buildAnnotatedString {
                                withStyle(SpanStyle(c.muted)) { append(if (creating) "Already have an account? " else "New here? ") }
                                withStyle(SpanStyle(c.text, fontWeight = FontWeight.SemiBold)) { append(if (creating) "Log in" else "Create account") }
                            }, style = F.subhead, textAlign = TextAlign.Center)
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun Start(title: String, line: String, waiting: Boolean) = BoxWithConstraints(Modifier.fillMaxSize()) {
    val room = maxHeight
    val words = with(LocalDensity.current) { 110.sp.toDp() } // the title and its line
    Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).heightIn(min = room), Arrangement.SpaceBetween, Alignment.CenterHorizontally) {
        MovingLogo(Modifier.fillMaxWidth().height((room - words).coerceIn(100.dp, 320.dp)))
        Column(Modifier.padding(top = 8.dp).then(if (waiting) Modifier.semantics { liveRegion = LiveRegionMode.Polite } else Modifier), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
            Text(title, Modifier.semantics { heading() }, style = F.largeTitle, color = c.text, textAlign = TextAlign.Center)
            Text(line, style = F.body, color = c.muted, textAlign = TextAlign.Center)
        }
    }
}

@Composable
private fun Form(creating: Boolean, name: String, setName: (String) -> Unit, password: String, setPassword: (String) -> Unit, again: String, setAgain: (String) -> Unit, send: () -> Unit, forgot: () -> Unit) =
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()), Arrangement.spacedBy(12.dp)) {
        val first = remember { FocusRequester() }
        val second = remember { FocusRequester() }
        LaunchedEffect(creating) { (if (name.isEmpty()) first else second).requestFocus() }
        Text(if (creating) "Create account" else "Welcome back", Modifier.padding(vertical = 12.dp).semantics { heading() }, style = F.largeTitle, color = c.text)
        // The email keyboard is the one that doesn't correct words.
        Field(R.drawable.ic_person, name, if (creating) "Username" else "Username or email", KeyboardType.Email, ContentType.Username, Modifier.focusRequester(first), next = true, onChange = setName)
        Field(R.drawable.ic_lock, password, "Password", KeyboardType.Password, if (creating) ContentType.NewPassword else ContentType.Password, Modifier.focusRequester(second), next = creating, onDone = if (creating) null else send, onChange = setPassword)
        if (creating) {
            Field(R.drawable.ic_lock, again, "Repeat password", KeyboardType.Password, ContentType.NewPassword, onDone = send, onChange = setAgain)
            Text("Keep it safe. There's no email to reset it with.", style = F.footnote, color = c.muted)
        } else Box(Modifier.align(Alignment.End).heightIn(min = 32.dp).clip(CircleShape).clickable(role = Role.Button, onClick = forgot).padding(horizontal = 8.dp), Alignment.Center) {
            Text("Forgot password?", style = F.subhead, color = c.muted)
        }
    }

@Composable
private fun Field(icon: Int, value: String, hint: String, keyboard: KeyboardType, fill: ContentType, modifier: Modifier = Modifier, next: Boolean = false, onDone: (() -> Unit)? = null, onChange: (String) -> Unit) =
    Row(Modifier.fillMaxWidth().heightIn(min = 54.dp).card(27.dp).padding(horizontal = 18.dp, vertical = 8.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Icon(painterResource(icon), null, Modifier.size(22.dp), c.muted)
        Input(value, hint, modifier.weight(1f), keyboard, caps = KeyboardCapitalization.None, fill = fill, next = next, onDone = onDone, onChange = onChange)
    }

@Composable
private fun Pill(fill: Color, modifier: Modifier = Modifier, enabled: Boolean, onClick: () -> Unit, content: @Composable RowScope.() -> Unit) {
    val light by animateFloatAsState(if (enabled) 1f else 0.4f, tween(moveMs / 2), label = "enabled")
    Row(modifier.fillMaxWidth().heightIn(min = 56.dp).alpha(light).clip(CircleShape).background(fill).clickable(enabled, role = Role.Button, onClick = onClick).padding(horizontal = 20.dp, vertical = 12.dp),
        Arrangement.spacedBy(10.dp, Alignment.CenterHorizontally), Alignment.CenterVertically, content)
}

@Composable private fun Spinner(color: Color) = CircularProgressIndicator(Modifier.size(20.dp), color, 2.dp)

@Composable
private fun Link(text: String, enabled: Boolean, height: Dp, onClick: () -> Unit) =
    Box(Modifier.heightIn(min = height).clip(CircleShape).clickable(enabled, role = Role.Button, onClick = onClick).padding(horizontal = 12.dp), Alignment.Center) {
        Text(text, style = F.subhead.semi, color = c.text, textAlign = TextAlign.Center)
    }

/** Keeps its room while it can't be seen, and lies below what can: a hidden link would still catch the finger. */
@Composable
private fun Modifier.shown(isShown: Boolean): Modifier {
    val alpha by animateFloatAsState(if (isShown) 1f else 0f, tween(moveMs / 2, if (isShown) moveMs / 2 else 0), label = "shown")
    return zIndex(if (isShown) 1f else 0f).alpha(alpha).then(if (isShown) Modifier else Modifier.clearAndSetSemantics {})
}

@Composable
private fun Explain(title: String, text: String, close: () -> Unit) = AlertDialog(close, { TextButton(close) { Text("OK", style = F.subhead.semi, color = c.amber) } },
    title = { Text(title, style = F.title3) }, text = { Text(text, style = F.subhead, color = c.muted) }, containerColor = c.card)

/** Dashes that gather into the logo. The logo by itself when the phone's animations are off. */
@Composable
private fun MovingLogo(modifier: Modifier) {
    val moves = remember { ValueAnimator.areAnimatorsEnabled() }
    // Read only while drawing, so a frame draws again without building anything.
    val time = remember { mutableDoubleStateOf(0.0) }
    if (moves) LaunchedEffect(Unit) {
        val start = withFrameNanos { it }
        while (true) withFrameNanos { time.doubleValue = (it - start) / 1e9 }
    }
    val color = c.text
    Canvas(modifier.clearAndSetSemantics {}) {
        val half = min(size.width, size.height) / 2
        for (dash in if (moves) LogoDots.shared.dashes(time.doubleValue) else LogoDots.shared.still) {
            val middle = center + Offset(dash.x.toFloat(), dash.y.toFloat()) * half
            val arm = Offset(cos(dash.angle).toFloat(), sin(dash.angle).toFloat()) * (dash.length.toFloat() * half / 2)
            drawLine(color.copy(alpha = dash.alpha.toFloat()), middle - arm, middle + arm, half * 0.013f, StrokeCap.Round)
        }
    }
}
