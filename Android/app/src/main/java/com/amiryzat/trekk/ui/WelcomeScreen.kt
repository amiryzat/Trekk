package com.amiryzat.trekk.ui

import android.animation.ValueAnimator
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.view.inputmethod.InputMethodManager
import androidx.activity.compose.BackHandler
import androidx.compose.animation.*
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.lerp
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PointMode
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.layout
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.amiryzat.trekk.CloudError
import com.amiryzat.trekk.R
import com.amiryzat.trekk.Sync
import com.amiryzat.trekk.domain.EmailAddress
import com.amiryzat.trekk.domain.LogoDots
import com.amiryzat.trekk.domain.PasswordRules
import com.amiryzat.trekk.domain.Username
import kotlin.math.cos
import kotlin.math.sin
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Opens Google's or Apple's page in the browser. The browser comes back through MainActivity. */
fun Context.browse(page: android.net.Uri) =
    try { startActivity(Intent(Intent.ACTION_VIEW, page).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
    catch (_: ActivityNotFoundException) { throw CloudError.NoBrowser() }

/** The pages, from left to right. */
private enum class Step { START, FORGOT, CHECK, RESET, SIGN_UP, CODE, PASSWORD, NAME, USERNAME }

/** The pages of signing up, and which of its three parts each is. The code belongs to the email. */
private val signingUp = mapOf(Step.SIGN_UP to 1, Step.CODE to 1, Step.PASSWORD to 2, Step.NAME to 3)

private const val moveMs = 420

/** Why no new account can be made with an address. */
private val taken = listOf("email_exists", "google_email").map { CloudError.explain(it) }

/** Offline, Trekk's usual words say that it keeps working. Here it can't. */
const val offline = "Can't reach the server. Check your connection."

/**
 * Signing in and signing up: the first page of a new phone, the page after Sign Out, and where an expired login signs in again.
 * Nobody gets to Home without an account. Signing up is an email, a password and a username, each on its own page. After the
 * email comes a code, once `login_options` says that codes can be sent.
 * The pages slide, and the main button is the same one on all of them: it glides to its place right under the fields.
 * What went wrong stands under the field it is about.
 * After a login the logo has the page to itself until the data is here. Then [reveal] builds Home behind it, and it comes closer until it is past.
 * [done] opens the app, and is only called when someone is signed in and has a username, or whose login expired and who wants to go on.
 * Port of WelcomeView.swift; change both.
 */
@Composable
fun Welcome(reveal: Reveal, done: () -> Unit) {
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
        else -> Step.START
    }) }
    val form = step != Step.START
    var name by rememberSaveable { mutableStateOf("") }
    var address by rememberSaveable { mutableStateOf(sent?.email.orEmpty()) }
    var sentAt by rememberSaveable { mutableLongStateOf(sent?.at ?: 0) }
    // Never remembered beyond this page, and never written down.
    val boxes = rememberCodeBoxes()
    var password by remember { mutableStateOf("") }
    var again by remember { mutableStateOf("") }
    var problem by remember { mutableStateOf<String?>(null) }
    /** Choosing a username didn't work. */
    var refused by remember { mutableStateOf(false) }
    var asked by rememberSaveable { mutableStateOf(false) }
    /** Good news from the page before. */
    var news by remember { mutableStateOf<String?>(null) }
    /** The account whose password is being reset never had one: it signs in with Google. */
    var creates by rememberSaveable { mutableStateOf(false) }
    var working by remember { mutableStateOf(false) }
    /** Something was sent from here, so what went wrong belongs here. */
    var tried by rememberSaveable { mutableStateOf(false) }

    /** The link in a reset email was opened. Someone may be signed in then: only the reset's pages show, and that login stays. */
    val reset = state.reset
    val signedIn = state.email != null && reset == null
    val asking = state.asking
    val naming = step == Step.USERNAME
    val busy = working || state.busy && !naming // the sync every minute is no reason to stop typing
    val synced = signedIn && state.lastSynced != null && !state.busy && state.error == null
    val offered = state.offering && state.guest != null
    // A new account has nothing to wait for, so there the first upload can fail and be tried again later.
    val complete = asking == null && (synced && !offered || signedIn && state.registered && !state.busy && state.error != null)
    var leaving by remember { mutableStateOf(false) }
    LaunchedEffect(complete) { if (complete) leaving = true }
    // Signed in, and nothing to ask or to say.
    val flying = leaving || signedIn && !naming && (state.busy || state.error == null || state.registered)
    val logo = remember { LogoPlace() }
    val flight = remember(flying) { if (flying) Flight(logo.frame.takeIf { step == Step.START }) else null }
    LaunchedEffect(flying) { if (flying) keyboard?.hide() }
    // The way in is closed again when the login ends on it.
    LaunchedEffect(state.needsSignIn) { if (state.needsSignIn || !leaving) { leaving = false; reveal.built = false; reveal.cover.snapTo(1f) } }
    LaunchedEffect(leaving) {
        if (!leaving || flight == null) return@LaunchedEffect
        val moves = ValueAnimator.areAnimatorsEnabled()
        if (moves) {
            withFrameNanos {}
            delay(((Flight.ARRIVAL - secondsSince(flight.since)) * 1000).toLong())
            flight.called = System.nanoTime()
            if (!LogoDots.isComplete(secondsSince(logo.start))) delay((LogoDots.callTime * 1000).toLong())
        }
        reveal.built = true // Home is built while the logo stands, so nothing is while it moves
        delay(350)
        flight.zoomed = System.nanoTime()
        launch { reveal.cover.animateTo(0f, tween(400, if (moves) 420 else 0)) }
        delay(if (moves) (LogoDots.zoomTime * 1000).toLong() else 400)
        done()
    }
    // Once more when the page is gone: a keyboard that was still changing for the next field ignores the first one and stays over Home.
    val page = LocalView.current
    DisposableEffect(Unit) { onDispose { context.getSystemService(InputMethodManager::class.java).hideSoftInputFromWindow(page.windowToken, 0) } }
    if (synced && asking == null && offered) GuestQuestion {}

    fun go(to: Step) {
        problem = null; news = null; tried = false
        if (to == Step.CODE || to == Step.CHECK) boxes.clear() // not while its page leaves, so "Verified" stays until then
        if (step !in signingUp || to !in signingUp) { password = ""; again = "" }
        if (to == Step.RESET) creates = sync.unfinished?.hasPassword != true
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
        Step.START -> name.isNotBlank() && password.isNotEmpty()
        Step.FORGOT, Step.SIGN_UP -> address.isNotBlank()
        Step.USERNAME -> name.isNotBlank()
        Step.CODE, Step.CHECK -> boxes.code.length == codeLength
        Step.RESET, Step.PASSWORD -> password.isNotEmpty() && again.isNotEmpty()
        Step.NAME -> name.isNotBlank() && password.isNotEmpty() && again.isNotEmpty()
    } } }
    /** True when signing up ends at the code page, because the address has an account by now. The reason belongs under the email. */
    fun endsAtCode(): Boolean {
        val reason = problem
        if (step != Step.CODE || reason !in taken) return false
        sync.forgetCode(); go(Step.SIGN_UP); problem = reason
        return true
    }
    fun work(ask: suspend () -> String?, then: () -> Unit) {
        working = true
        scope.launch { try { problem = ask(); endsAtCode() } finally { working = false }; if (problem == null) then() }
    }
    fun sendCode(recover: Boolean) = work({ sync.sendCode(address, recover) }) { sentAt = System.currentTimeMillis(); go(if (recover) Step.CHECK else Step.CODE) }
    /** True when that also leaves this page, because someone is signed in. */
    fun leaveReset(): Boolean {
        if (sync.state.value.reset == null) return false
        sync.closeReset()
        return (sync.state.value.email != null).also { if (it) { sync.dropUnfinished(); done() } }
    }
    fun send() {
        if (sync.state.value.busy && step != Step.USERNAME || working) return
        // Says which field is still empty, under it.
        if (!ready) {
            problem = when (step) {
                Step.START -> if (name.isBlank()) noName else "Enter your password."
                Step.FORGOT, Step.SIGN_UP -> "Enter your email."
                Step.USERNAME -> "Enter a username."
                Step.CODE, Step.CHECK -> "Enter the 6-digit code."
                Step.RESET, Step.PASSWORD -> if (password.isEmpty()) "Enter a password." else "Repeat your password."
                Step.NAME -> if (name.isBlank()) "Enter a username." else if (password.isEmpty()) "Enter a password." else "Repeat your password."
            }
            return
        }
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
            Step.START -> { tried = true; sync.logIn(name, password) }
            Step.FORGOT, Step.SIGN_UP -> if (step == Step.SIGN_UP && !codes) work({ sync.checkIsFree(address) }) { go(Step.PASSWORD) } else {
                val recover = step == Step.FORGOT
                // Back here just to look at the address: the code on its way still works, and another can't be sent yet.
                val last = sync.sentCode?.takeIf { it.recovering == recover && EmailAddress.key(it.email) == EmailAddress.key(address) && System.currentTimeMillis() - it.at < 60_000 }
                if (last == null) sendCode(recover) else { sentAt = last.at; go(if (recover) Step.CHECK else Step.CODE) }
            }
            Step.CODE, Step.CHECK -> {
                val recovering = step == Step.CHECK
                working = true; boxes.checking()
                scope.launch {
                    problem = sync.verify(boxes.code, address, recovering)
                    if (endsAtCode()) Unit
                    else if (problem != null) boxes.wrong()
                    else { boxes.right(); go(if (recovering) Step.RESET else Step.PASSWORD) }
                    working = false
                }
            }
            Step.PASSWORD -> { if (name.isBlank() || '@' in name) name = Username.suggestion(address); go(Step.NAME) }
            Step.RESET -> work({ sync.resetPassword(password) }) { name = EmailAddress.clean(address); if (leaveReset()) return@work; go(Step.START); news = if (creates) "Password created." else "Password changed." }
            Step.NAME -> if (sync.unfinished == null) { tried = true; sync.signUp(username, password, address) } else work({ sync.finish(username, password) }) { tried = true }
            Step.USERNAME -> work({ sync.saveUsername(username).also { refused = it != null } }) {}
        }
    }
    /** What was wrong is being put right. */
    fun typed() { problem = null; news = null; tried = false }
    // The way on is the Google button, and the keyboard hides it.
    LaunchedEffect(problem, state.error) { if (listOf("google_email", "google_no_password").any { code -> CloudError.explain(code).let { it == problem || it == state.error } }) keyboard?.hide() }
    fun back() {
        if (step != Step.CHECK && leaveReset()) return
        go(when (step) {
            Step.START, Step.SIGN_UP, Step.USERNAME, Step.FORGOT, Step.RESET -> Step.START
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

    // While the page fades it stays as it was. Then it changes, where nobody sees it.
    val before = remember { Before() }
    LaunchedEffect(flying) { if (flying) { delay(150); before.settled = true } }
    val settled = signedIn && (!flying || before.settled)
    val title = if (flying && !settled) before.title else if (signedIn) "Almost there" else if (state.linked) "Welcome back" else "Trekk"
    SideEffect { if (!flying) { before.settled = signedIn; before.title = title } }
    val visible = animateFloatAsState(if (flying) 0f else 1f, tween(if (flying) 120 else 300), label = "page")

    Box(Modifier.fillMaxSize().graphicsLayer { alpha = reveal.cover.value }.background(c.canvas))
    Box(Modifier.fillMaxSize().graphicsLayer { alpha = visible.value }.then(if (flying) Modifier.clearAndSetSemantics {} else Modifier).windowInsetsPadding(WindowInsets.systemBars.union(WindowInsets.displayCutout)), Alignment.TopCenter) {
        Column(Modifier.widthIn(max = 520.dp).fillMaxSize().imePadding().padding(start = 24.dp, end = 24.dp, bottom = 12.dp)) {
            val start = step == Step.START
            val slide = animateFloatAsState(if (start) 0f else 1f, tween(moveMs), label = "slide")
            // The first page has nothing up here, so its fields and links get the room.
            Box(Modifier.layout { bar, room -> bar.measure(room).let { layout(it.width, (it.height * slide.value).toInt()) { it.place(0, 0) } } }.fillMaxWidth().height(44.dp)) {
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
            val wrong = (problem ?: state.error.takeIf { !naming && (tried || settled) })?.takeIf { !busy }?.let { if (!settled && it == CloudError.Offline().message) offline else it }
            // With only the logo and the title, they stand together in the middle.
            val share = animateFloatAsState(if (!start) 0f else if (settled) 0.65f else 1f, tween(moveMs), label = "share")
            val scroll = rememberScrollState()
            LaunchedEffect(start) { if (start) scroll.animateScrollTo(0) }
            Stage(Modifier.weight(1f).verticalScroll(scroll), slide, share, logo, flying) {
                AnimatedContent(step, Modifier.fillMaxWidth(), {
                    val side = if (targetState > initialState) 1 else -1
                    (slideInHorizontally(tween(moveMs)) { side * it } + fadeIn(tween(moveMs)) togetherWith slideOutHorizontally(tween(moveMs)) { -side * it } + fadeOut(tween(moveMs))).using(SizeTransform(clip = false) { _, _ -> tween(moveMs) })
                }, label = "page") { shown ->
                    val mistake = wrong.takeIf { shown == step } // not on the page that is leaving
                    when (shown) {
                        Step.SIGN_UP -> EmailStep("Create Account", address, { typed(); address = it }, ::send, mistake)
                        Step.FORGOT -> EmailStep("Forgot your password?", address, { typed(); address = it }, ::send, mistake)
                        Step.USERNAME -> UsernameStep(name, { typed(); name = it }, ::send, !busy, mistake, if (refused) sync::askNoMore else null)
                        Step.CODE -> CodePage(EmailAddress.clean(address), boxes, mistake) { typed(); send() }
                        Step.CHECK -> CodePage(address, boxes, mistake, if (codes) null else "If ${EmailAddress.clean(address)} can be reset by email, a link is on its way.") { typed(); send() }
                        Step.RESET -> PasswordStep(if (creates) "Create a password" else "New password", password, { typed(); password = it }, again, { typed(); again = it }, ::send, mistake)
                        Step.PASSWORD -> PasswordStep("Create a password", password, { typed(); password = it }, again, { typed(); again = it }, ::send, mistake)
                        Step.NAME -> UsernameStep(name, { typed(); name = it }, ::send, !busy, mistake, null)
                        Step.START -> LogIn(title,
                            fields = !settled && passwords != false, mistake, news, name, { typed(); name = it }, password, { typed(); password = it }, ::send, !busy) { if ('@' in name) address = name; go(Step.FORGOT) }
                    }
                }
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    // The button that never leaves. Without codes there is nothing to enter while waiting for the reset email.
                    val resends = step == Step.CHECK && !codes
                    val wait = secondsLeft(sentAt)
                    // The boxes of a code check themselves once they are full.
                    val checks = step == Step.CODE || step == Step.CHECK && codes
                    AnimatedVisibility(!checks && (form || settled || passwords != false), enter = fadeIn(tween(moveMs)) + expandVertically(tween(moveMs)), exit = fadeOut(tween(moveMs / 4)) + shrinkVertically(tween(moveMs))) {
                        val light by animateFloatAsState(if (!busy && (start && settled || ready || resends && wait == 0L)) 1f else 0.4f, tween(moveMs / 2), label = "enabled")
                        Row(Modifier.padding(top = 20.dp).fillMaxWidth().heightIn(min = 56.dp).alpha(light).clip(RoundedCornerShape(16.dp)).background(c.actionFill)
                            .clickable(!busy && !(resends && wait > 0L), role = Role.Button) { if (resends) sendCode(true) else if (start && settled) sync.now() else send() }
                            .padding(horizontal = 20.dp, vertical = 12.dp), Arrangement.spacedBy(10.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
                            if (busy && boxes.stage != CodeBoxes.Stage.CHECKING && boxes.stage != CodeBoxes.Stage.RIGHT) LoadingDots(c.onAction)
                            AnimatedContent(when (step) {
                                Step.START -> if (settled) "Try Again" else "Sign In"
                                Step.SIGN_UP, Step.CODE, Step.PASSWORD, Step.USERNAME -> "Continue"
                                Step.CHECK -> if (!resends) "Continue" else if (wait > 0) "Send Again in ${countdown(wait)}" else "Send Again"
                                Step.FORGOT -> "Send Reset Email"
                                Step.RESET -> "Save Password"
                                Step.NAME -> "Sign Up"
                            }, transitionSpec = {
                                (fadeIn(tween(moveMs / 2, moveMs / 4)) togetherWith fadeOut(tween(moveMs / 4))).using(SizeTransform(clip = false))
                            }, contentAlignment = Alignment.Center, label = "label", contentKey = { it.substringBefore(" in ") }) // not a new label every second
                                { Text(it, style = F.headline, color = c.onAction, textAlign = TextAlign.Center) }
                        }
                    }
                    AnimatedVisibility(checks, enter = fadeIn(tween(moveMs)) + expandVertically(tween(moveMs)), exit = fadeOut(tween(moveMs / 2)) + shrinkVertically(tween(moveMs))) {
                        Box(Modifier.padding(top = 8.dp)) { ResendLine(sentAt, !busy) { sendCode(step == Step.CHECK) } }
                    }
                    val turns = start || step == Step.SIGN_UP
                    val linked = remember { arrayOf(step) } // while the lines fade, they say what they said
                    if (turns) linked[0] = step
                    AnimatedVisibility(turns, enter = fadeIn(tween(moveMs)) + expandVertically(tween(moveMs)), exit = fadeOut(tween(moveMs / 2)) + shrinkVertically(tween(moveMs))) {
                        Column(horizontalAlignment = Alignment.CenterHorizontally) {
                            if (!settled) Column(Modifier.withoutKeyboard(), Arrangement.spacedBy(20.dp), Alignment.CenterHorizontally) {
                                if (passwords != false) Row(Modifier.padding(top = 24.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                                    Box(Modifier.weight(1f).height(1.dp).background(c.hairline))
                                    Text("or continue with", style = F.footnote, color = c.muted)
                                    Box(Modifier.weight(1f).height(1.dp).background(c.hairline))
                                }
                                Row(Modifier.padding(bottom = 8.dp), Arrangement.spacedBy(16.dp)) {
                                    for ((provider, brand, logo) in listOfNotNull(Triple("google", "Google", R.drawable.ic_google), Triple("apple", "Apple", R.drawable.ic_apple).takeIf { state.options.apple }))
                                        Box(Modifier.size(60.dp).card(18.dp).clickable(turns && !busy, role = Role.Button) { problem = null; tried = true; sync.startLogin(provider, context::browse) }.semantics { contentDescription = "Sign in with $brand" }, Alignment.Center) {
                                            if (busy && passwords == false) LoadingDots() else Icon(painterResource(logo), null, Modifier.size(24.dp), if (provider == "google") Color.Unspecified else c.text)
                                        }
                                }
                            }
                            val usable = turns && !busy
                            Box(Modifier.padding(top = 8.dp)) {
                                if (linked[0] == Step.SIGN_UP) Turn("Already have an account? ", "Sign in", usable) { if (address.isNotBlank()) name = address; go(Step.START) }
                                // Leaving without a login is only for those who have an account.
                                else if (settled || opened) Link(if (settled) "Continue, sync later" else "Not now", usable, 44.dp) { if (settled) leaving = true else leave() }
                                else if (passwords != false) Turn("Don't have an account? ", "Sign up", usable, ::signUp)
                            }
                        }
                    }
                }
            }
        }
    }
    val shown = lastKnown(flight)
    AnimatedVisibility(flight != null, enter = EnterTransition.None, exit = fadeOut(tween(300))) { if (shown != null) LogoFlight(shown, logo.start) }
}

/** The logo in the [share] of the room that [content] leaves, and gone when that is too little. [slide] takes it away with the first page. Both are read while measuring, so nothing is built again. */
@Composable
private fun Stage(modifier: Modifier, slide: State<Float>, share: State<Float>, place: LogoPlace, hidden: Boolean, content: @Composable ColumnScope.() -> Unit) {
    val seen by remember { derivedStateOf { slide.value < 1f } }
    Layout({ Box { if (seen) MovingLogo(place) }; Column(content = content) }, modifier.fillMaxWidth()) { (logo, page), limits ->
        val below = page.measure(Constraints.fixedWidth(limits.maxWidth))
        val high = (maxOf(0, limits.minHeight - below.height) * share.value).toInt()
        val above = logo.measure(Constraints.fixed(limits.maxWidth, high))
        layout(limits.maxWidth, maxOf(limits.minHeight, high + below.height)) {
            above.placeWithLayer((-limits.maxWidth * slide.value).toInt(), 0) { alpha = if (hidden) 0f else (1 - slide.value) * ((high - 60.dp.toPx()) / 60.dp.toPx()).coerceIn(0f, 1f) }
            below.place(0, high)
        }
    }
}

/** Gives its room to the keyboard, in step with it. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Modifier.withoutKeyboard(): Modifier {
    val now = WindowInsets.ime
    val from = WindowInsets.imeAnimationSource
    val to = WindowInsets.imeAnimationTarget
    return clipToBounds().layout { content, room ->
        val it = content.measure(room)
        val whole = maxOf(from.getBottom(this), to.getBottom(this))
        val open = 1 - (if (whole == 0) 0f else now.getBottom(this) / whole.toFloat()).coerceIn(0f, 1f)
        layout(it.width, (it.height * open).toInt()) { it.placeWithLayer(0, 0) { alpha = open } }
    }
}

@Composable
private fun Turn(question: String, answer: String, enabled: Boolean, onClick: () -> Unit) = Link(buildAnnotatedString {
    withStyle(SpanStyle(c.muted, fontWeight = FontWeight.Normal)) { append(question) }
    withStyle(SpanStyle(c.amber)) { append(answer) }
}, enabled, 44.dp, onClick = onClick)

private const val noName = "Enter your email or username."

/** The first page. After a login that couldn't get the data, only its title and why. */
@Composable
private fun LogIn(title: String, fields: Boolean, wrong: String?, news: String?, name: String, setName: (String) -> Unit, password: String, setPassword: (String) -> Unit, send: () -> Unit, enabled: Boolean, forgot: () -> Unit) =
    Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
        Text(title, Modifier.padding(top = 8.dp).semantics { heading() }, style = F.largeTitle, color = c.text, textAlign = TextAlign.Center)
        val message = wrong.takeIf { !fields } ?: news
        if (message != null) Text(message, Modifier.padding(top = 8.dp).semantics { liveRegion = LiveRegionMode.Polite }, style = F.subhead, color = if (message == news) c.muted else c.error, textAlign = TextAlign.Center)
        AnimatedVisibility(fields, enter = fadeIn(tween(moveMs)) + expandVertically(tween(moveMs)), exit = fadeOut(tween(120)) + shrinkVertically(tween(moveMs))) {
            val second = remember { FocusRequester() }
            // The keyboard comes by itself only after a new password was chosen.
            LaunchedEffect(Unit) { if (news != null) second.requestFocus() }
            Column(Modifier.padding(top = 20.dp)) {
                // The email keyboard is the one that doesn't correct words.
                Field("Email or username", name, "you@example.com", KeyboardType.Email, ContentType.Username, wrong = wrong.takeIf { it == noName }, next = true, onChange = setName)
                Spacer(Modifier.height(16.dp))
                Field("Password", password, "Enter your password", KeyboardType.Password, ContentType.Password, Modifier.focusRequester(second), wrong.takeIf { it != noName }, onDone = send, onChange = setPassword)
                Box(Modifier.align(Alignment.End).offset(x = 12.dp)) { Link("Forgot password?", enabled, 44.dp, onClick = forgot) }
            }
        }
    }

/** Its name, the box, and what is wrong with it. */
@Composable
fun Field(label: String, value: String, hint: String, keyboard: KeyboardType, fill: ContentType, modifier: Modifier = Modifier, wrong: String? = null, next: Boolean = false, onDone: (() -> Unit)? = null, below: @Composable () -> Unit = { Mistake(wrong) }, onChange: (String) -> Unit) = Column {
    Text(label, Modifier.padding(start = 4.dp, bottom = 8.dp).clearAndSetSemantics {}, style = F.subhead, color = c.muted)
    // A password's eye brings its own room.
    Row(Modifier.fillMaxWidth().heightIn(min = 56.dp).card(16.dp, edge = if (wrong != null) c.error else c.hairline).then(if (keyboard == KeyboardType.Password) Modifier.padding(16.dp, 4.dp, 6.dp, 4.dp) else Modifier.padding(16.dp, 8.dp)), verticalAlignment = Alignment.CenterVertically) {
        Input(value, hint, modifier.weight(1f), keyboard, caps = KeyboardCapitalization.None, label = label, fill = fill, next = next, onDone = onDone, onChange = onChange)
    }
    Box(Modifier.padding(top = 6.dp)) { below() }
}

/** Under the field it is about. */
@Composable
fun Mistake(text: String?, style: TextStyle = F.footnote, align: TextAlign = TextAlign.Start, below: Dp = 0.dp) {
    val last = remember { arrayOf("") } // while it closes
    if (text != null) last[0] = text
    AnimatedVisibility(text != null, enter = fadeIn() + expandVertically(), exit = fadeOut() + shrinkVertically()) {
        Text(last[0], Modifier.padding(4.dp, 0.dp, 4.dp, below).semantics { liveRegion = LiveRegionMode.Polite }, style = style, color = c.error, textAlign = align)
    }
}

@Composable fun Link(text: String, enabled: Boolean, height: Dp, color: Color = c.text, onClick: () -> Unit) = Link(AnnotatedString(text), enabled, height, color, onClick)
@Composable
fun Link(text: AnnotatedString, enabled: Boolean, height: Dp, color: Color = c.text, onClick: () -> Unit) =
    Box(Modifier.heightIn(min = height).clip(CircleShape).clickable(enabled, role = Role.Button, onClick = onClick).padding(horizontal = 12.dp), Alignment.Center) {
        Text(text, style = F.subhead.semi, color = color, textAlign = TextAlign.Center)
    }

/** Dashes that gather into the logo. The logo by itself when the phone's animations are off. */
@Composable
private fun MovingLogo(place: LogoPlace) {
    val now = frames()
    val color = c.text
    DisposableEffect(place) { onDispose { place.frame = Rect.Zero } }
    Canvas(Modifier.fillMaxSize().onGloballyPositioned { place.frame = it.boundsInRoot() }.clearAndSetSemantics {}) {
        draw(if (now != null) LogoDots.shared.dashes(seconds(place.start, now.longValue)) else LogoDots.shared.still, center, minOf(size.width, size.height, 320.dp.toPx()) / 2, color)
    }
}

/** Home is [built] behind the sign-in page, and shows as the page's background, the [cover], fades. */
class Reveal {
    var built by mutableStateOf(false)
    val cover = Animatable(1f)
}

/** Where the logo of the first page is, and when it began to move. Nothing is built again for it. */
private class LogoPlace(val start: Long = System.nanoTime(), var frame: Rect = Rect.Zero)

private class Before(var title: String = "") { var settled by mutableStateOf(false) }

/** The logo from the first page to the middle of the screen, where it waits, and from there past the user into Home. [from] is null when there was no logo to start from. */
private class Flight(val from: Rect?, val since: Long = System.nanoTime()) {
    var called by mutableStateOf<Long?>(null)
    var zoomed by mutableStateOf<Long?>(null)
    companion object { const val ARRIVAL = 0.6 }
}

private fun seconds(from: Long, to: Long) = maxOf(0L, to - from) / 1e9
private fun secondsSince(from: Long) = seconds(from, System.nanoTime())

/** The time of each frame. Read it only while drawing, so a frame draws again without building anything. Null when the phone's animations are off. */
@Composable
private fun frames(): LongState? {
    if (!remember { ValueAnimator.areAnimatorsEnabled() }) return null
    val now = remember { mutableLongStateOf(System.nanoTime()) }
    LaunchedEffect(Unit) { while (true) withFrameNanos { now.longValue = it } }
    return now
}

/** One stroke for each shade: the finished logo has a single one, so it is quick to draw however large. */
private fun DrawScope.draw(dashes: List<LogoDots.Dash>, middle: Offset, half: Float, color: Color, light: Float = 1f) {
    val page = Rect(Offset.Zero, size).inflate(half * 0.05f)
    val shades = HashMap<Double, MutableList<Offset>>()
    for (dash in dashes) {
        val at = middle + Offset(dash.x.toFloat(), dash.y.toFloat()) * half
        if (at !in page) continue
        val arm = Offset(cos(dash.angle).toFloat(), sin(dash.angle).toFloat()) * (dash.length.toFloat() * half / 2)
        shades.getOrPut(dash.alpha) { mutableListOf() }.run { add(at - arm); add(at + arm) }
    }
    for ((shade, ends) in shades) drawPoints(ends, PointMode.Lines, color.copy(alpha = shade.toFloat() * light), half * 0.013f, StrokeCap.Round)
}

@Composable
private fun LogoFlight(flight: Flight, start: Long) {
    val now = frames()
    val color = c.text
    val shape = Modifier.fillMaxSize().pointerInput(Unit) { awaitPointerEventScope { while (true) awaitPointerEvent().changes.forEach { it.consume() } } }
    Canvas(shape.clearAndSetSemantics { contentDescription = "Getting your data"; liveRegion = LiveRegionMode.Polite }) {
        val half = minOf(size.width * 0.8f, 320.dp.toPx()) / 2
        val time = now?.longValue ?: return@Canvas draw(LogoDots.shared.still, center, half, color, if (flight.zoomed == null) 1f else 0f)
        val clock = seconds(start, time)
        val way = LogoDots.ease(seconds(flight.since, time) / Flight.ARRIVAL).toFloat()
        val called = flight.called?.let { LogoDots.ease(seconds(it, time) / LogoDots.callTime) } ?: 0.0
        val zoomed = flight.zoomed?.let { seconds(it, time) } ?: 0.0
        // It hovers while it waits, and is still when it leaves.
        val hover = (sin(clock * 1.7) * (1 - called)).toFloat() * 7.dp.toPx() * way
        val from = flight.from?.takeIf { it.height > 120.dp.toPx() } // hardly there while the keyboard is open
        val middle = if (from == null) center else lerp(from.center, center, way)
        val size = if (from == null) half * (0.8f + 0.2f * way) else minOf(from.width, from.height, 320.dp.toPx()) / 2 * (1 - way) + half * way
        draw(LogoDots.shared.dashes(clock, called), middle + Offset(0f, hover), size * LogoDots.zoom(zoomed).toFloat(), color, (if (from == null) way else 1f) * LogoDots.zoomAlpha(zoomed).toFloat())
    }
}
