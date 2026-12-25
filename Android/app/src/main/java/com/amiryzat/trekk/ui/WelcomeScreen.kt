package com.amiryzat.trekk.ui

import android.animation.ValueAnimator
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.view.inputmethod.InputMethodManager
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
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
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
import com.amiryzat.trekk.domain.EmailAddress
import com.amiryzat.trekk.domain.LogoDots
import com.amiryzat.trekk.domain.PasswordRules
import com.amiryzat.trekk.domain.Username
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.sin
import kotlinx.coroutines.launch

/** Opens Google's or Apple's page in the browser. The browser comes back through MainActivity. */
fun Context.browse(page: android.net.Uri) =
    try { startActivity(Intent(Intent.ACTION_VIEW, page).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
    catch (_: ActivityNotFoundException) { throw CloudError.NoBrowser() }

/** The pages, from left to right. */
private enum class Step { START, LOG_IN, FORGOT, CHECK, RESET, SIGN_UP, CODE, PASSWORD, NAME, USERNAME }

/** The pages of signing up, and which of its three parts each is. The code belongs to the email. */
private val signingUp = mapOf(Step.SIGN_UP to 1, Step.CODE to 1, Step.PASSWORD to 2, Step.NAME to 3)

/** Where the sign-in page opens. */
enum class SignIn { START, LOG_IN }

private const val moveMs = 420

/**
 * Signing in and signing up: the first page of a new phone, the page after Sign Out, and where an expired login signs in again.
 * Nobody gets to Home without an account. Signing up is an email, a password and a username, each on its own page. After the
 * email comes a code, once `login_options` says that codes can be sent.
 * One thing at a time. The pages slide, and the main button stays where the thumb is and rides up with the keyboard.
 * [done] opens the app, and is only called when someone is signed in and has a username, or whose login expired and who wants to go on.
 * Port of WelcomeView.swift; change both.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun Welcome(open: SignIn = SignIn.START, done: () -> Unit) {
    val context = LocalContext.current
    val keyboard = LocalSoftwareKeyboardController.current
    val sync = remember { Sync.get(context) }
    val state by sync.state.collectAsState()
    val passwords = state.passwords
    val codes = state.options.emailCodes
    LaunchedEffect(Unit) { sync.checkOptions() }
    val scope = rememberCoroutineScope()
    // Coming back from the mail app, even after Trekk was closed there.
    val sent = remember { sync.sentCode?.takeIf { (codes || it.recovering) && state.email == null && System.currentTimeMillis() - it.at < 600_000 } }
    var step by rememberSaveable { mutableStateOf(when {
        state.asking != null -> Step.USERNAME
        sent != null -> if (sent.recovering) Step.CHECK else Step.CODE
        open == SignIn.START -> Step.START
        else -> Step.LOG_IN
    }) }
    val form = step != Step.START
    var name by rememberSaveable { mutableStateOf("") }
    var address by rememberSaveable { mutableStateOf(sent?.email.orEmpty()) }
    var sentAt by rememberSaveable { mutableLongStateOf(sent?.at ?: 0) }
    // Never remembered beyond this page, and never written down.
    var code by remember { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var again by remember { mutableStateOf("") }
    var problem by remember { mutableStateOf<String?>(null) }
    /** Choosing a username didn't work. */
    var refused by remember { mutableStateOf(false) }
    var asked by rememberSaveable { mutableStateOf(false) }
    /** Good news from the page before. */
    var news by remember { mutableStateOf<String?>(null) }
    var working by remember { mutableStateOf(false) }
    /** Something was sent from here, so what went wrong belongs here. */
    var tried by rememberSaveable { mutableStateOf(false) }

    /** The link in a reset email was opened. Someone may be signed in then: only the reset's pages show, and that login stays. */
    val reset = state.reset
    val signedIn = state.email != null && reset == null
    val asking = state.asking
    val naming = step == Step.USERNAME
    val busy = working || state.busy && !naming // the sync every minute is no reason to stop typing
    val waiting = signedIn && !naming && (state.busy || state.error == null)
    val synced = signedIn && state.lastSynced != null && !state.busy && state.error == null
    val offered = state.offering && state.guest != null
    // A new account has nothing to wait for, so there the first upload can fail and be tried again later.
    val complete = asking == null && (synced && !offered || signedIn && state.registered && !state.busy && state.error != null)
    LaunchedEffect(complete) { if (complete) { keyboard?.hide(); done() } }
    // Once more when the page is gone: a keyboard that was still changing for the next field ignores the first one and stays over Home.
    val page = LocalView.current
    DisposableEffect(Unit) { onDispose { context.getSystemService(InputMethodManager::class.java).hideSoftInputFromWindow(page.windowToken, 0) } }
    if (synced && asking == null && offered) GuestQuestion {}

    fun go(to: Step) {
        problem = null; news = null; tried = false; code = ""
        if (step !in signingUp || to !in signingUp) { password = ""; again = "" }
        if (to != Step.RESET && to != Step.PASSWORD && to != Step.NAME) sync.dropUnfinished()
        // Only the keyboard goes: a cleared focus jumps to the first field and opens it again.
        if (to == Step.START || to == Step.CHECK && !codes) keyboard?.hide()
        step = to
    }
    val own = LocalBook.current.profile?.username
    LaunchedEffect(signedIn, asking, state.busy) {
        if (asking != null && signedIn && !state.busy) {
            if (step != Step.USERNAME) go(Step.USERNAME)
            if (asked) return@LaunchedEffect
            asked = true
            name = asking.taken ?: own ?: Username.suggestion(state.email)
            problem = asking.taken?.let { "Someone else already has “$it”. Choose another one." }
        } else if (asking == null && step == Step.USERNAME && !signedIn) { if (state.needsSignIn) go(Step.START) else done() } // the login expired
        else if (asking == null && signedIn && step != Step.START && !complete) go(Step.START)
    }
    LaunchedEffect(reset) {
        if (reset == null) return@LaunchedEffect
        address = reset.email
        go(if (reset.problem == null) Step.RESET else Step.FORGOT)
        problem = reset.problem
    }
    // Trekk was closed there, and neither the login nor the password was kept.
    LaunchedEffect(Unit) {
        if ((step == Step.RESET || (step == Step.PASSWORD || step == Step.NAME) && codes) && sync.unfinished == null && reset == null) go(Step.START)
        else if (step == Step.NAME && password.isEmpty()) go(Step.PASSWORD)
    }

    // Read when it is needed: the keyboard's Done keeps the first `send` it was given.
    val ready by remember { derivedStateOf { when (step) {
        Step.START -> false
        Step.FORGOT, Step.SIGN_UP -> address.isNotBlank()
        Step.USERNAME -> name.isNotBlank()
        Step.CODE, Step.CHECK -> code.length == codeLength
        Step.LOG_IN -> name.isNotBlank() && password.isNotEmpty()
        Step.RESET, Step.PASSWORD -> password.isNotEmpty() && again.isNotEmpty()
        Step.NAME -> name.isNotBlank() && password.isNotEmpty() && again.isNotEmpty()
    } } }
    fun work(ask: suspend () -> String?, then: () -> Unit) {
        working = true
        scope.launch { try { problem = ask() } finally { working = false }; if (problem == null) then() }
    }
    fun sendCode(recover: Boolean) = work({ sync.sendCode(address, recover) }) { sentAt = System.currentTimeMillis(); go(if (recover) Step.CHECK else Step.CODE) }
    /** True when that also leaves this page, because someone is signed in. */
    fun leaveReset(): Boolean {
        if (sync.state.value.reset == null) return false
        sync.closeReset()
        return (sync.state.value.email != null).also { if (it) { sync.dropUnfinished(); done() } }
    }
    fun send() {
        if (!ready || sync.state.value.busy && step != Step.USERNAME || working) return
        val username = name.trim()
        problem = when (step) {
            Step.FORGOT, Step.SIGN_UP -> if (EmailAddress.isValid(address)) null else CloudError.explain("email_address_invalid")
            Step.RESET, Step.PASSWORD -> PasswordRules.problem(password, again, email = EmailAddress.clean(address))
            Step.NAME -> Username.problem(username) ?: PasswordRules.problem(password, again, username, EmailAddress.clean(address))
            Step.USERNAME -> Username.problem(username)
            else -> null
        }
        if (problem != null) return
        when (step) {
            Step.START -> {}
            Step.FORGOT, Step.SIGN_UP -> if (step == Step.SIGN_UP && !codes) work({ sync.checkIsFree(address) }) { go(Step.PASSWORD) } else {
                val recover = step == Step.FORGOT
                // Back here just to look at the address: the code on its way still works, and another can't be sent yet.
                val last = sync.sentCode?.takeIf { it.recovering == recover && EmailAddress.key(it.email) == EmailAddress.key(address) && System.currentTimeMillis() - it.at < 60_000 }
                if (last == null) sendCode(recover) else { sentAt = last.at; go(if (recover) Step.CHECK else Step.CODE) }
            }
            Step.CHECK -> work({ sync.verify(code, address, recovering = true) }) { go(Step.RESET) }
            Step.CODE -> work({ sync.verify(code, address, recovering = false) }) {
                if (sync.unfinished == null) tried = true
                else go(Step.PASSWORD)
            }
            Step.PASSWORD -> { if (name.isBlank() || '@' in name) name = Username.suggestion(address); go(Step.NAME) }
            Step.LOG_IN -> { tried = true; sync.logIn(name, password) }
            Step.RESET -> work({ sync.resetPassword(password) }) { name = EmailAddress.clean(address); if (leaveReset()) return@work; go(Step.LOG_IN); news = "Password changed." }
            Step.NAME -> if (sync.unfinished == null) { tried = true; sync.signUp(username, password, address) } else work({ sync.finish(username, password) }) { tried = true }
            Step.USERNAME -> work({ sync.saveUsername(username).also { refused = it != null } }) {}
        }
    }
    fun enter(typed: String) {
        val digits = codeDigits(typed)
        if (digits == code) return
        problem = null; tried = false
        code = digits
        send()
    }
    /** What was wrong is being put right. */
    fun typed() { problem = null; news = null; tried = false }
    fun back() {
        if (step != Step.CHECK && leaveReset()) return
        go(when (step) {
            Step.START, Step.SIGN_UP, Step.LOG_IN, Step.USERNAME -> Step.START
            Step.FORGOT, Step.RESET -> Step.LOG_IN
            Step.CODE, Step.PASSWORD -> Step.SIGN_UP
            Step.NAME -> Step.PASSWORD
            Step.CHECK -> Step.FORGOT
        })
    }
    fun signUp() { if ('@' in name) { address = name; name = "" }; go(Step.SIGN_UP) }
    /** Opened from inside Trekk by someone whose login expired. */
    val opened = !state.needsSignIn && !signedIn
    fun leave() { if (sync.registering) sync.forgetCode(); done() }
    BackHandler(form && !naming || opened) { if (!busy) if (form) back() else leave() }

    Box(Modifier.fillMaxSize().background(c.canvas).glow().windowInsetsPadding(WindowInsets.systemBars.union(WindowInsets.displayCutout)), Alignment.TopCenter) {
        Column(Modifier.widthIn(max = 520.dp).fillMaxSize().padding(start = 24.dp, end = 24.dp, bottom = 12.dp)) {
            Box(Modifier.fillMaxWidth().height(44.dp)) {
                androidx.compose.animation.AnimatedVisibility(form && !naming, enter = fadeIn(tween(moveMs)), exit = fadeOut(tween(moveMs))) {
                    Box(Modifier.offset(x = (-12).dp).size(44.dp).clip(CircleShape).clickable(form && !busy, role = Role.Button) { back() }, Alignment.Center) {
                        Icon(painterResource(R.drawable.ic_chevron_left), "Back", Modifier.size(28.dp), c.text)
                    }
                }
                val part = signingUp[step]
                val last = remember { intArrayOf(1) } // while the bar fades, it stays as it was
                if (part != null) last[0] = part
                androidx.compose.animation.AnimatedVisibility(part != null, Modifier.align(Alignment.Center).padding(horizontal = 56.dp), enter = fadeIn(tween(moveMs)), exit = fadeOut(tween(moveMs))) { SignUpProgress(last[0]) }
            }
            AnimatedContent(step, Modifier.weight(1f).fillMaxWidth(), {
                val side = if (targetState > initialState) 1 else -1
                (slideInHorizontally(tween(moveMs)) { side * it } + fadeIn(tween(moveMs)) togetherWith slideOutHorizontally(tween(moveMs)) { -side * it } + fadeOut(tween(moveMs))).using(null)
            }, label = "page") { shown ->
                when (shown) {
                    Step.SIGN_UP -> SignUpStep(address, { typed(); address = it }, ::send)
                    Step.USERNAME -> UsernameStep(name, { typed(); name = it }, ::send, !busy, if (refused) sync::askNoMore else null)
                    Step.FORGOT -> ForgotStep(address, { typed(); address = it }, ::send)
                    Step.CODE -> CodeStep("We sent it to ${EmailAddress.clean(address)}.", code, ::enter, ::send, sentAt, !busy, { sendCode(false) }) { back() }
                    Step.CHECK -> CheckEmailStep(EmailAddress.clean(address), codes, code, ::enter, ::send, sentAt, !busy, { sendCode(true) }) { sync.forgetCode(); back() }
                    Step.LOG_IN -> LogIn(name, { typed(); name = it }, password, { typed(); password = it }, ::send, !busy) { if ('@' in name) address = name; go(Step.FORGOT) }
                    Step.RESET -> PasswordStep("New password", password, { typed(); password = it }, again, { typed(); again = it }, ::send)
                    Step.PASSWORD -> PasswordStep("Create a password", password, { typed(); password = it }, again, { typed(); again = it }, ::send)
                    Step.NAME -> UsernameStep(name, { typed(); name = it }, ::send, !busy, null)
                    Step.START -> Start(when { signedIn -> if (!waiting) "Almost there" else if (state.registered) "Setting up your account…" else "Getting your data…"; state.linked -> "Welcome back"; else -> "Trekk" }, waiting)
                }
            }
            // Offline, Trekk's usual words say that it keeps working. Here it can't.
            val wrong = (problem ?: state.error.takeIf { !naming && (tried || signedIn) })?.let { if (!signedIn && it == CloudError.Offline().message) "Can't reach the server. Check your connection." else it }
            val message = wrong ?: news
            if (message != null && !busy) Text(message, Modifier.fillMaxWidth().padding(top = 16.dp).semantics { liveRegion = LiveRegionMode.Polite }, style = F.subhead, color = if (wrong != null) c.error else c.muted, textAlign = TextAlign.Center)
            AnimatedVisibility(!waiting, enter = fadeIn(tween(moveMs)) + expandVertically(tween(moveMs)), exit = fadeOut(tween(120)) + shrinkVertically(tween(moveMs))) {
                Column {
                    // A phone on its side has room for the keyboard and a field, and the keyboard has its own Done.
                    val tight = form && WindowInsets.isImeVisible && LocalConfiguration.current.screenHeightDp < 480
                    if (!tight) Spacer(Modifier.height(16.dp))
                    AnimatedVisibility(!form && !signedIn, enter = slideInHorizontally(tween(moveMs)) { -it } + fadeIn(tween(moveMs)), exit = slideOutHorizontally(tween(moveMs)) { -it } + fadeOut(tween(moveMs))) {
                        Column(Modifier.padding(top = 16.dp, bottom = 12.dp), Arrangement.spacedBy(12.dp)) {
                            for ((provider, name, logo) in listOfNotNull(Triple("google", "Google", R.drawable.ic_google), Triple("apple", "Apple", R.drawable.ic_apple).takeIf { state.options.apple }))
                                Pill(c.text, enabled = !busy && !form, onClick = { problem = null; tried = true; sync.startLogin(provider, context::browse) }) {
                                    if (state.busy) Spinner(c.canvas) else Icon(painterResource(logo), null, Modifier.size(20.dp), if (provider == "google") Color.Unspecified else c.canvas)
                                    Text("Sign in with $name", style = F.headline, color = c.canvas, textAlign = TextAlign.Center)
                                }
                        }
                    }
                    // The button that never leaves. On the first page it opens the form, on the form it sends it.
                    val sends = form || signedIn
                    // Without codes there is nothing to enter while waiting for the reset email.
                    val resends = step == Step.CHECK && !codes
                    val wait = secondsLeft(sentAt)
                    if ((sends || passwords != false) && !tight) {
                        val fill by animateColorAsState(if (sends) c.actionFill else c.raised, tween(moveMs), label = "fill")
                        val ink by animateColorAsState(if (sends) c.onAction else c.text, tween(moveMs), label = "ink")
                        Pill(fill, enabled = !busy && (!form || ready || resends && wait == 0L), onClick = { if (resends) sendCode(true) else if (form) send() else if (signedIn) sync.now() else go(Step.LOG_IN) }) {
                            if (sends && busy) Spinner(ink)
                            AnimatedContent(when (step) {
                                Step.START -> if (signedIn) "Try Again" else "Sign in with email or username"
                                Step.SIGN_UP, Step.CODE, Step.PASSWORD, Step.USERNAME -> "Continue"
                                Step.CHECK -> if (!resends) "Continue" else if (wait > 0) "Send Again in ${countdown(wait)}" else "Send Again"
                                Step.FORGOT -> "Send Reset Email"
                                Step.LOG_IN -> "Sign In"
                                Step.RESET -> "Save Password"
                                Step.NAME -> "Sign Up"
                            }, transitionSpec = {
                                (fadeIn(tween(moveMs / 2, moveMs / 4)) togetherWith fadeOut(tween(moveMs / 4))).using(SizeTransform(clip = false))
                            }, contentAlignment = Alignment.Center, label = "label", contentKey = { it.substringBefore(" in ") }) // not a new label every second
                                { Text(it, style = F.headline, color = ink, textAlign = TextAlign.Center) }
                        }
                    }
                    // One line under the button leads to the other page, and there it stays above the keyboard. On the other pages it
                    // keeps its room and the keyboard slides over it, so the button only moves with the keyboard.
                    val turns = (step == Step.LOG_IN || step == Step.SIGN_UP) && !tight
                    val above by animateFloatAsState(if (turns) 1f else 0f, tween(moveMs), label = "link")
                    val linked = remember { arrayOf(step) } // while the line fades, it says what it said
                    if (turns || !form) linked[0] = step
                    val covered = WindowInsets.ime
                    val bars = WindowInsets.navigationBars
                    Column(Modifier.fillMaxWidth().padding(top = 12.dp).layout { links, room ->
                        val it = links.measure(room)
                        val keys = maxOf(0, covered.getBottom(this) - bars.getBottom(this) - 12.dp.roundToPx())
                        layout(it.width, maxOf(it.height, keys + (it.height * above).toInt())) { it.place(0, 0) }
                    }.shown(!form || turns), horizontalAlignment = Alignment.CenterHorizontally) {
                        // Leaving without a login is only for those who have an account.
                        val usable = (!form || turns) && !busy
                        if (linked[0] == Step.SIGN_UP) Turn("Already have an account? ", "Sign in", usable) { go(Step.LOG_IN) }
                        else if ((signedIn || opened) && linked[0] == Step.START) Link(if (signedIn) "Continue, sync later" else "Not now", !form && !busy, 44.dp) { if (signedIn) done() else leave() }
                        else if (passwords != false) Turn("Don't have an account? ", "Sign up", usable, ::signUp)
                    }
                }
            }
        }
    }
}

@Composable
private fun Turn(question: String, answer: String, enabled: Boolean, onClick: () -> Unit) = Link(buildAnnotatedString {
    withStyle(SpanStyle(c.muted, fontWeight = FontWeight.Normal)) { append(question) }
    withStyle(SpanStyle(c.amber)) { append(answer) }
}, enabled, 44.dp, onClick)

@Composable
private fun Start(title: String, waiting: Boolean) = BoxWithConstraints(Modifier.fillMaxSize()) {
    val room = maxHeight
    val words = with(LocalDensity.current) { 70.sp.toDp() } // the title
    Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).heightIn(min = room), Arrangement.SpaceBetween, Alignment.CenterHorizontally) {
        MovingLogo(Modifier.fillMaxWidth().height((room - words).coerceIn(100.dp, 320.dp)))
        Column(Modifier.padding(top = 8.dp).then(if (waiting) Modifier.semantics { liveRegion = LiveRegionMode.Polite } else Modifier), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
            Text(title, Modifier.semantics { heading() }, style = F.largeTitle, color = c.text, textAlign = TextAlign.Center)
        }
    }
}

@Composable
private fun LogIn(name: String, setName: (String) -> Unit, password: String, setPassword: (String) -> Unit, send: () -> Unit, enabled: Boolean, forgot: () -> Unit) = StepPage("Sign in") {
    val first = remember { FocusRequester() }
    val second = remember { FocusRequester() }
    LaunchedEffect(Unit) { (if (name.isEmpty()) first else second).requestFocus() }
    // The email keyboard is the one that doesn't correct words.
    Field(R.drawable.ic_person, name, "Email or username", KeyboardType.Email, ContentType.Username, Modifier.focusRequester(first), next = true, onChange = setName)
    Field(R.drawable.ic_lock, password, "Password", KeyboardType.Password, ContentType.Password, Modifier.focusRequester(second), onDone = send, onChange = setPassword)
    Box(Modifier.align(Alignment.End)) { Link("Forgot password?", enabled, 44.dp, forgot) }
}

@Composable
fun Field(icon: Int, value: String, hint: String, keyboard: KeyboardType, fill: ContentType, modifier: Modifier = Modifier, next: Boolean = false, onDone: (() -> Unit)? = null, onChange: (String) -> Unit) =
    // A password's eye brings its own room.
    Row(Modifier.fillMaxWidth().heightIn(min = 54.dp).card(27.dp).then(if (keyboard == KeyboardType.Password) Modifier.padding(18.dp, 3.dp, 6.dp, 3.dp) else Modifier.padding(18.dp, 8.dp)), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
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

@Composable fun Link(text: String, enabled: Boolean, height: Dp, onClick: () -> Unit) = Link(AnnotatedString(text), enabled, height, onClick)
@Composable
fun Link(text: AnnotatedString, enabled: Boolean, height: Dp, onClick: () -> Unit) =
    Box(Modifier.heightIn(min = height).clip(CircleShape).clickable(enabled, role = Role.Button, onClick = onClick).padding(horizontal = 12.dp), Alignment.Center) {
        Text(text, style = F.subhead.semi, color = c.text, textAlign = TextAlign.Center)
    }

/** Keeps its room while it can't be seen, and lies below what can: a hidden link would still catch the finger. */
@Composable
private fun Modifier.shown(isShown: Boolean): Modifier {
    val alpha by animateFloatAsState(if (isShown) 1f else 0f, tween(moveMs / 2, if (isShown) moveMs / 2 else 0), label = "shown")
    return zIndex(if (isShown) 1f else 0f).alpha(alpha).then(if (isShown) Modifier else Modifier.clearAndSetSemantics {})
}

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
