package com.amiryzat.trekk.ui

import androidx.compose.ui.layout.layout
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.ui.layout.positionInParent
import androidx.compose.ui.layout.onPlaced
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.autofill.ContentType
import android.graphics.BitmapFactory
import android.util.Base64
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.graphics.lerp
import kotlin.math.abs
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import kotlinx.coroutines.delay
import androidx.compose.foundation.interaction.InteractionSource
import androidx.compose.foundation.interaction.collectIsDraggedAsState
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.amiryzat.trekk.*
import com.amiryzat.trekk.R
import com.amiryzat.trekk.domain.*
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.format.DateTimeFormatter
import java.time.temporal.TemporalAccessor
import java.util.Locale

// MARK: Dates

private val formats = java.util.concurrent.ConcurrentHashMap<String, DateTimeFormatter>()
/** English, like the rest of the app. */
fun TemporalAccessor.show(pattern: String): String = formats.getOrPut(pattern) { DateTimeFormatter.ofPattern(pattern, Locale.ENGLISH) }.format(this)
val LocalDate.dayText get() = show("d MMM")
fun kl(ms: Long) = Instant.ofEpochMilli(ms).atZone(Ledger.zone)!!
/** The phone's own 12 or 24 hour clock. */
@Composable fun clock(ms: Long): String = kl(ms).show(if (android.text.format.DateFormat.is24HourFormat(LocalContext.current)) "HH:mm" else "h:mm a")
@Composable fun stamp(ms: Long): String = "${kl(ms).show("d MMM yyyy")}, ${clock(ms)}"
fun plural(n: Int, one: String, many: String = one + "s") = "$n ${if (n == 1) one else many}"

// MARK: Surfaces

@Composable
fun Modifier.card(radius: Dp = 16.dp, fill: Color = c.card, edge: Color = c.hairline): Modifier =
    clip(RoundedCornerShape(radius)).background(fill).border(0.5.dp, edge, RoundedCornerShape(radius))

/** Children on top of each other with a hairline between them. */
@Composable
fun Rows(modifier: Modifier = Modifier, inset: Dp = 16.dp, endInset: Dp = 0.dp, content: @Composable () -> Unit) {
    val line = c.divider
    val edges = remember { mutableStateOf(emptyList<Int>()) }
    // Drawn last: rows that can be swiped away have a background of their own.
    Layout(content, modifier.drawWithContent { drawContent(); for (y in edges.value) drawLine(line, Offset(inset.toPx(), y.toFloat()), Offset(maxOf(inset.toPx(), size.width - endInset.toPx()), y.toFloat()), 1f) }) { children, limits ->
        val placed = children.map { it.measure(limits.copy(minWidth = limits.maxWidth, minHeight = 0)) }.filter { it.height > 0 }
        val tops = placed.runningFold(0) { y, p -> y + p.height }
        edges.value = tops.drop(1).dropLast(1)
        layout(limits.maxWidth, tops.last()) { placed.forEachIndexed { i, p -> p.place(0, tops[i]) } }
    }
}

/** A form section: small title, a card of rows held together by its space, without lines, and a note below. */
@Composable
fun Section(title: String? = null, footer: String? = null, trailing: (@Composable () -> Unit)? = null, content: @Composable () -> Unit) = Column {
    if (title != null || trailing != null) Row(Modifier.fillMaxWidth().padding(start = 16.dp, end = 12.dp, bottom = 8.dp).heightIn(min = 24.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(title.orEmpty(), Modifier.weight(1f).semantics { heading() }, style = F.subhead.semi, color = c.muted)
        trailing?.invoke()
    }
    Column(Modifier.fillMaxWidth().card().padding(vertical = 4.dp)) { content() }
    if (footer != null) Note(footer, Modifier.padding(start = 16.dp, end = 16.dp, top = 8.dp))
}

@Composable fun Note(text: String, modifier: Modifier = Modifier, color: Color = c.muted) = Text(text, modifier, style = F.caption, color = color)

/** Title above a card in a list. */
@Composable
fun Heading(title: String, modifier: Modifier = Modifier, note: String? = null, trailing: (@Composable () -> Unit)? = null) =
    Row(modifier.fillMaxWidth().padding(top = 10.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(title, Modifier.semantics { heading() }, style = F.headline, color = c.text)
            if (note != null) Note(note)
        }
        trailing?.invoke()
    }

/** For words in a place that can't grow: they follow the phone's text size only up to [most] times the normal one. */
@Composable
fun TextStyle.capped(most: Float) = copy(fontSize = fontSize * minOf(1f, most / LocalDensity.current.fontScale), lineHeight = lineHeight * minOf(1f, most / LocalDensity.current.fontScale))

/** Shrinks to stay on one line. */
@Composable
fun Fit(text: String, style: TextStyle, color: Color, modifier: Modifier = Modifier, least: Float = 0.7f) = BasicText(text, modifier, style.copy(color = color),
    maxLines = 1, softWrap = false, overflow = TextOverflow.Ellipsis, autoSize = TextAutoSize.StepBased(minFontSize = style.fontSize * least, maxFontSize = style.fontSize, stepSize = 0.5.sp))

// MARK: Pages

/** Clears the status bar. Pages have a round back button and their title in the middle, as on iPhone; forms close with a cross, like Material's full screen dialogs. */
@Composable
fun Bar(title: String, form: Boolean, header: (@Composable () -> Unit)?, close: (() -> Unit)? = null, /** Small, under the title of a page. */ subtitle: (@Composable () -> Unit)? = null, actions: @Composable RowScope.() -> Unit) {
    val ui = LocalUi.current
    if (!form && header == null) return Layout({
        BackButton(close ?: ui::back)
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Text(title, Modifier.semantics { heading() }, style = F.headline, color = c.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
            subtitle?.invoke()
        }
        Row(verticalAlignment = Alignment.CenterVertically, content = actions)
    }, Modifier.fillMaxWidth().statusBarsPadding().height(60.dp).padding(start = 16.dp, end = 6.dp)) { (back, name, more), limits ->
        val loose = limits.copy(minWidth = 0, minHeight = 0)
        val left = back.measure(loose)
        val right = more.measure(loose)
        val gap = 8.dp.roundToPx()
        val from = left.width + gap
        val to = limits.maxWidth - right.width - gap
        val text = name.measure(loose.copy(maxWidth = maxOf(0, to - from)))
        // The middle of the screen, unless the buttons need that room.
        val middle = (limits.maxWidth - 10.dp.roundToPx() - text.width) / 2
        layout(limits.maxWidth, limits.maxHeight) {
            left.place(0, (limits.maxHeight - left.height) / 2)
            text.place(middle.coerceIn(from, maxOf(from, to - text.width)), (limits.maxHeight - text.height) / 2)
            right.place(limits.maxWidth - right.width, (limits.maxHeight - right.height) / 2)
        }
    }
    Row(Modifier.fillMaxWidth().statusBarsPadding().height(60.dp).padding(start = if (form) 6.dp else 16.dp, end = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        if (form) IconButton(close ?: ui::back) { Icon(painterResource(R.drawable.ic_close), "Cancel", tint = c.text) } else BackButton(close ?: ui::back)
        Box(Modifier.weight(1f).padding(horizontal = 6.dp)) { header?.invoke() ?: Text(title, Modifier.semantics { heading() }, style = F.title3, color = c.text, maxLines = 1, overflow = TextOverflow.Ellipsis) }
        actions()
    }
}

@Composable
private fun BackButton(back: () -> Unit) =
    Box(Modifier.size(44.dp).clip(CircleShape).background(c.raised).border(1.dp, c.hairline, CircleShape).clickable(role = Role.Button, onClick = back), Alignment.Center) {
        Icon(painterResource(R.drawable.ic_chevron_left), "Back", Modifier.size(26.dp), c.text)
    }

internal val pageHorizontalInset = 20.dp

@Composable
fun Page(title: String, header: (@Composable () -> Unit)? = null, actions: @Composable RowScope.() -> Unit = {}, bottom: (@Composable () -> Unit)? = null,
    state: LazyListState = rememberLazyListState(), gap: Dp = 10.dp, /** Left free at the end, for something that lies over the list. */ room: Dp = 0.dp, /** See [moving]. */ moves: Boolean = true, /** Small, under the title. */ subtitle: (@Composable () -> Unit)? = null, /** A selector: the first thing in the list, so it scrolls away with it. It keeps still while the rest changes. */ top: (@Composable () -> Unit)? = null, /** For a search, where a drag is to read the results. Anywhere else the keyboard stays, to scroll to the next field. */ dragClosesKeyboard: Boolean = false, content: LazyListScope.() -> Unit) =
    Column(Modifier.fillMaxSize().background(c.canvas).displaySides().imePadding()) {
        Bar(title, false, header, subtitle = subtitle, actions = actions)
        val below = if (bottom == null) WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding() else 0.dp
        val keyboardDismissal = if (dragClosesKeyboard) Modifier.closesKeyboard(state.interactionSource) else Modifier.formKeyboard()
        LazyColumn(Modifier.weight(1f).fillMaxWidth().then(keyboardDismissal), state, PaddingValues(pageHorizontalInset, 4.dp, pageHorizontalInset, 24.dp + below + room), verticalArrangement = Arrangement.spacedBy(gap)) {
            if (top != null) item("top") { top() }
            if (moves) moving(content) else content()
        }
        if (bottom != null) Box(Modifier.fillMaxWidth().background(c.canvas).drawTop(c.hairline).navigationBarsPadding().padding(20.dp, 12.dp)) { bottom() }
    }

@Composable
fun FormPage(title: String, save: String? = "Save", onSave: () -> Unit = {}, enabled: Boolean = true, close: (() -> Unit)? = null, keyboardAccessory: @Composable () -> Unit = {}, horizontalInset: Dp = 16.dp, content: @Composable ColumnScope.() -> Unit) {
    val ui = LocalUi.current
    val scroll = rememberScrollState()
    Column(Modifier.fillMaxSize().background(c.background).displaySides().imePadding()) {
        Bar(title, true, null, close) { if (save != null) TextButton(onSave, enabled = enabled && !ui.busy) { Text(save, style = F.headline, color = if (enabled && !ui.busy) c.amber else c.muted) } }
        Column(Modifier.weight(1f).formKeyboard().verticalScroll(scroll).padding(horizontal = horizontalInset).padding(top = 8.dp, bottom = 24.dp).navigationBarsPadding(),
            Arrangement.spacedBy(22.dp), content = content)
        keyboardAccessory()
    }
}

@Composable
fun Modifier.formKeyboard(): Modifier {
    val focus = LocalFocusManager.current
    // A form drag only scrolls content. The IME opens through text input.
    return pointerInput(focus) { detectTapGestures { focus.clearFocus() } }
}

/** For a search: a drag through the results, or a tap on nothing in particular, closes the keyboard. */
@Composable
fun Modifier.closesKeyboard(scroll: InteractionSource): Modifier {
    val focus = LocalFocusManager.current
    val dragged by scroll.collectIsDraggedAsState()
    LaunchedEffect(dragged) { if (dragged) focus.clearFocus() }
    return pointerInput(Unit) { detectTapGestures { focus.clearFocus() } }
}

private fun Modifier.drawTop(color: Color) = drawBehind { drawLine(color, Offset.Zero, Offset(size.width, 0f), 1f) }
@Composable fun Modifier.displaySides() = windowInsetsPadding(WindowInsets.displayCutout.only(WindowInsetsSides.Horizontal))

// MARK: Buttons

@Composable
fun BigButton(title: String, modifier: Modifier = Modifier, icon: Int? = null, enabled: Boolean = true, fill: Color = c.actionFill, color: Color = c.onAction, onClick: () -> Unit) =
    Row(modifier.fillMaxWidth().heightIn(min = 54.dp).clip(RoundedCornerShape(16.dp)).background(if (enabled) fill else c.raised).clickable(enabled, role = Role.Button, onClick = onClick)
        .padding(horizontal = 16.dp, vertical = 12.dp), Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
        val ink = if (enabled) color else c.muted
        if (icon != null) Icon(painterResource(icon), null, Modifier.size(20.dp), ink)
        Text(title, style = F.headline, color = ink, textAlign = TextAlign.Center)
    }

@Composable
fun AddPill(label: String, onClick: () -> Unit) = Row(Modifier.clip(CircleShape).background(c.raised).clickable(onClickLabel = label, role = Role.Button, onClick = onClick)
    .semantics { contentDescription = label }.padding(start = 8.dp, end = 12.dp, top = 7.dp, bottom = 7.dp), Arrangement.spacedBy(4.dp), Alignment.CenterVertically) {
    Icon(painterResource(R.drawable.ic_add), null, Modifier.size(16.dp), c.apricot)
    Text("Add", style = F.caption.semi, color = c.apricot)
}

/** A row in a form that does something. */
@Composable
fun ActionRow(title: String, color: Color = c.amber, icon: Int? = null, center: Boolean = false, enabled: Boolean = true, onClick: () -> Unit) =
    Row(Modifier.fillMaxWidth().heightIn(min = 52.dp).clickable(enabled, role = Role.Button, onClick = onClick).padding(16.dp, 12.dp),
        Arrangement.spacedBy(12.dp, if (center) Alignment.CenterHorizontally else Alignment.Start), Alignment.CenterVertically) {
        val ink = if (enabled) color else c.muted
        if (icon != null) Icon(painterResource(icon), null, Modifier.size(22.dp), ink)
        Text(title, style = F.body, color = ink)
    }

class MenuItem(val title: String, val icon: Int, val enabled: Boolean = true, val color: Color? = null, val action: () -> Unit)

@Composable
fun Menu(open: Boolean, close: () -> Unit, items: List<MenuItem>) = DropdownMenu(open, close, containerColor = c.card, shape = RoundedCornerShape(16.dp)) {
    for (item in items) DropdownMenuItem({ Text(item.title, style = F.subhead, color = if (item.enabled) item.color ?: c.text else c.muted) }, { close(); item.action() },
        leadingIcon = { Icon(painterResource(item.icon), null, Modifier.size(20.dp), if (item.enabled) item.color ?: c.accentIcon else c.muted) }, enabled = item.enabled)
}

@Composable
fun MenuButton(icon: Int, label: String, items: List<MenuItem>, tint: Color = c.amber) {
    var open by remember { mutableStateOf(false) }
    Box { IconButton({ open = true }) { Icon(painterResource(icon), label, tint = tint) }; Menu(open, { open = false }, items) }
}

/** Tap opens it; holding it offers one more action, like the iPhone's context menu. */
@Composable
fun HoldRow(action: MenuItem, onClick: () -> Unit, modifier: Modifier = Modifier, first: MenuItem? = null, content: @Composable () -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box(modifier) {
        Box(Modifier.fillMaxWidth().combinedClickable(onLongClickLabel = action.title, onLongClick = { open = true }, onClick = onClick)) { content() }
        Menu(open, { open = false }, listOfNotNull(first, action))
    }
}

@Composable
fun Ask(title: String, text: String, confirm: String, danger: Boolean = true, close: () -> Unit, action: () -> Unit) = AlertDialog(close,
    { TextButton({ close(); action() }) { Text(confirm, style = F.subhead.semi, color = if (danger) c.error else c.amber) } },
    dismissButton = { TextButton(close) { Text("Cancel", style = F.subhead.semi, color = c.muted) } },
    title = { Text(title, style = F.title3) }, text = if (text.isEmpty()) null else { { Text(text, style = F.subhead, color = c.muted) } }, containerColor = c.card)

// MARK: Rows

@Composable
fun IconBadge(icon: Int, highlighted: Boolean = false, color: Color = c.accentIcon, size: Dp = 40.dp) =
    Box(Modifier.size(size).clip(RoundedCornerShape(size * 0.3f)).background(if (highlighted) c.amberWash else c.badge), Alignment.Center) { Icon(painterResource(icon), null, Modifier.size(size * 0.52f), color) }

/** Badge, title and subtitle, with an optional amount on the right. [small] is for rows inside another card.
 *  [grouped] rows are as large as a card and sit together in one. [aligned] rows are always two lines and keep the same room for the amount, so they line up. [shrink] lets a long title get smaller. [rolls]: its numbers follow a filter, so they roll to their new values. [share]: a bar under the subtitle, as long as this part of the longest one in the list. */
@Composable
fun CardRow(icon: Int, title: String, subtitle: String? = null, modifier: Modifier = Modifier, highlighted: Boolean = false, iconColor: Color = c.accentIcon, amount: String? = null,
    amountColor: Color = c.text, caption: String? = null, small: Boolean = false, aligned: Boolean = false, shrink: Boolean = false, card: Boolean = !small, grouped: Boolean = false, accountStyle: CardStyle? = null, rolls: Boolean = false, share: Float? = null, shareColor: Color = c.controlAccent, titleLines: Int = 1, /** Stands instead of the icon. */ badge: (@Composable () -> Unit)? = null, onClick: (() -> Unit)? = null) =
    Row((if (card && !grouped) modifier.card() else modifier).fillMaxWidth().then(if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier)
        .padding(if (card) PaddingValues(14.dp) else PaddingValues(vertical = if (small) 7.dp else 8.dp)).semantics(mergeDescendants = true) {},
        Arrangement.spacedBy(if (small) 10.dp else 12.dp), Alignment.CenterVertically) {
        // With very large text the amount goes under the title: beside it, only two letters of a shop would be left.
        val stacked = LocalDensity.current.fontScale >= 1.5f
        val room = with(LocalDensity.current) { 80.sp.toDp() }
        val amounts = @Composable {
            if (amount != null) Column(if (aligned && !stacked) Modifier.widthIn(min = room) else Modifier, horizontalAlignment = if (stacked) Alignment.Start else Alignment.End, verticalArrangement = Arrangement.spacedBy(2.dp)) {
                val style = if (small) F.footnote.semi else F.callout
                if (rolls) RollingText(amount, style, amountColor, maxLines = 1) else Text(amount, style = style, color = amountColor, maxLines = 1)
                if (caption != null) Text(caption, if (stacked) Modifier else Modifier.widthIn(max = if (aligned) room else 130.dp), style = if (small) F.caption2 else F.caption, color = c.muted, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
        if (badge != null) badge()
        else if (accountStyle != null) CardLogo(accountStyle, tile = c.badge, ink = c.accentIcon)
        else IconBadge(icon, highlighted, iconColor)
        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
            val style = if (small) F.subhead.semi else F.headline
            if (shrink && !stacked) Fit(title, style, c.text, least = 0.8f) else Text(title, style = style, color = c.text, maxLines = if (stacked) maxOf(2, titleLines) else titleLines, overflow = TextOverflow.Ellipsis)
            if (!subtitle.isNullOrEmpty()) {
                val below = if (small) F.caption2 else F.caption
                val lines = if (stacked) 3 else if (aligned) 1 else 2
                if (rolls) RollingText(subtitle, below, c.muted, maxLines = lines) else Text(subtitle, style = below, color = c.muted, maxLines = lines, overflow = TextOverflow.Ellipsis)
            }
            if (share != null) {
                val long by androidx.compose.animation.core.animateFloatAsState(share.coerceIn(0f, 1f), snappy(), label = "share")
                Spacer(Modifier.padding(top = 3.dp, bottom = 2.dp).fillMaxWidth().height(4.dp).drawBehind { drawRoundRect(shareColor, size = Size(maxOf(size.width * long, size.height), size.height), cornerRadius = CornerRadius(size.height / 2)) })
            }
            if (stacked) amounts()
        }
        if (!stacked) amounts()
    }

/** One transaction inside a card. Opens the right screen for its kind; hold it to delete it. Swiped to the left it shows Delete, in every list. [duplicates]: in a day card, as on the iPhone, where it can be duplicated too. [inside]: how far the card reaches beyond its rows. */
@Composable
fun TransactionRow(t: Transaction, showDate: Boolean, remove: String = "Delete", duplicates: Boolean = false, hidden: Boolean = false, inside: Dp = 18.dp, /** On a plan's page: a payment for several plans shows its part, and only that is taken back. */ of: String? = null) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val account = book.account(t.accountId)?.name ?: if (t.extra.groupId != null) "Paid by others" else "Unknown account"
    val category = book.category(t.categoryId)
    val transfer = t.type == TransactionType.TRANSFER
    // A PayLater payment shows its plan's picture, and what was bought rather than the note Trekk gave it.
    val plan = t.payLaterPurchaseId?.let { book[Kinds.purchases][it] }
    // One payment for several instalments looks like the lender's.
    val lender = plan?.accountId ?: t.planParts.firstNotNullOfOrNull { book[Kinds.purchases][it.purchaseId] }?.accountId
    val named = if (plan != null && t.note == "${book.account(plan.accountId)?.name} instalment") t.copy(note = null) else t
    val title = if (transfer) "$account → ${book.account(t.destinationId)?.name ?: "Unknown account"}" else named.title(category?.label(t.extra))
    val detail = when {
        t.extra.groupId != null && t.extra.personalSen == null -> "Bill repayment"
        t.extra.personalSen != null -> if (hidden) "Bill split" else "Your share ${Money.format(t.extra.personalSen)}"
        t.type?.isAdjustment == true -> t.note ?: account
        transfer -> t.note
        else -> category?.label(t.extra) ?: t.type?.label ?: "Transaction"
    }
    val incoming = t.type == TransactionType.INCOME || t.type == TransactionType.REFUND || t.type == TransactionType.BALANCE_INCREASE
    val sen = (if (of != null) t.senFor(of) else t.amountSen)?.let { if (hidden) "••••" else Money.format(it) }
    val copy = if (duplicates && t.type?.isAdjustment != true) MenuItem("Duplicate", R.drawable.ic_add) { ui.push(form = true) { TransactionForm(copy = remember { t.duplicate(System.currentTimeMillis()) }) } } else null
    val deletes = remove == "Delete"
    val gone = { ui.write("Couldn't delete") { if (deletes) deleteTransaction(t.id) else reversePayment(t.id, of) } }
    val row = @Composable { HoldRow(MenuItem(remove, if (deletes) R.drawable.ic_delete else R.drawable.ic_undo, color = c.error, action = { gone() }), { ui.open(t) }, first = copy) {
        CardRow(when {
            transfer -> R.drawable.ic_swap_horiz
            t.type?.isAdjustment == true -> R.drawable.ic_tune
            category != null -> symbolIcon(category.symbol(t.extra))
            t.type == TransactionType.INCOME -> R.drawable.ic_account_balance
            t.type == TransactionType.REFUND -> R.drawable.ic_undo
            else -> R.drawable.ic_sell
        }, title, listOfNotNull(detail.takeIf { !it.isNullOrBlank() && it != title }, "Auto".takeIf { t.autoCategory == true && category != null },
            if (showDate) "${Ledger.day(t.occurredAt).dayText} · ${clock(t.occurredAt)}" else clock(t.occurredAt)).joinToString(" · "),
            iconColor = category?.let { c.category(it.color) } ?: c.financialHighlight,
            amount = when { sen == null -> "—"; hidden || transfer || t.type == null || t.accountId.isEmpty() -> sen; incoming -> "+$sen"; else -> "-$sen" },
            amountColor = if (incoming) c.income else if (transfer) c.muted else c.text, caption = if (transfer) "Transfer" else account, small = true, aligned = true, shrink = transfer,
            badge = lender?.let { { book[Kinds.payLaterAccounts][it].let { profile -> ProviderBadge(profile?.provider, if (plan == null) null else plan.logo ?: profile?.logo) } } })
    } }
    if (deletes) SwipeDelete(title, { gone() }, inside) { row() } else SwipeDelete(title, { gone() }, inside, "Reverse", R.drawable.ic_undo) { row() }
}

/** A page with nothing to show says so in its middle, in one line: no explanation and no buttons. */
fun LazyListScope.emptyPage(title: String, icon: Int, /** Less under a selector. */ share: Float = 1f) = item("empty") { Box(Modifier.fillParentMaxWidth().fillParentMaxHeight(share), Alignment.Center) { Empty(title, icon) } }

/** The same under a card: in the middle of the room the phone has left there. */
fun LazyListScope.emptyBelow(title: String, icon: Int) = item("empty") { EmptyBelow(title, icon) }
@Composable
fun EmptyBelow(title: String, icon: Int) = Box(Modifier.fillMaxWidth().heightIn(min = 330.dp), Alignment.Center) { Empty(title, icon) }

@Composable
fun Empty(title: String, icon: Int) = Column(Modifier.fillMaxWidth().padding(24.dp), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
    Icon(painterResource(icon), null, Modifier.size(44.dp), c.muted)
    Text(title, style = F.title3, color = c.text, textAlign = TextAlign.Center)
}

@Composable
fun Track(progress: Float, color: Color, modifier: Modifier = Modifier, track: Color = c.raised) {
    val shown by androidx.compose.animation.core.animateFloatAsState(progress.coerceIn(0f, 1f), androidx.compose.animation.core.tween(400), label = "progress")
    Spacer(modifier.fillMaxWidth().height(8.dp).semantics { progressBarRangeInfo = ProgressBarRangeInfo(progress.coerceIn(0f, 1f), 0f..1f) }.drawBehind {
        val round = CornerRadius(size.height / 2)
        drawRoundRect(track, cornerRadius = round)
        if (shown > 0) drawRoundRect(color, size = Size(maxOf(size.width * shown, size.height), size.height), cornerRadius = round)
    })
}

/** Keeps confirmed, estimated and possible amounts visibly apart: only confirmed ones have a solid outline. */
enum class AmountKind(val label: String) { ESTIMATE("Estimate"), POSSIBLE("Possible fee"), CONFIRMED("Confirmed") }
@Composable
fun KindTag(kind: AmountKind) {
    val ink = when (kind) { AmountKind.ESTIMATE -> c.financialHighlight; AmountKind.POSSIBLE -> c.warning; AmountKind.CONFIRMED -> c.income }
    Text(kind.label, Modifier.drawBehind {
        drawRoundRect(ink, cornerRadius = CornerRadius(size.height / 2), style = Stroke(1.dp.toPx(), pathEffect = if (kind == AmountKind.CONFIRMED) null else PathEffect.dashPathEffect(floatArrayOf(3.dp.toPx(), 2.dp.toPx()))))
    }.padding(7.dp, 3.dp), style = F.caption2.semi, color = ink, maxLines = 1)
}
@Composable fun Tag(text: String, color: Color) = Box(Modifier.clip(CircleShape).background(c.tint(color)).padding(8.dp, 3.dp)) { RollingText(text, F.caption.semi, color, maxLines = 1) }

// MARK: Images

/** Logos are kept and synced as Base64 PNG of at most 256 px, see [CropPicture]. */
@Composable
fun picture(base64: String?) = remember(base64) {
    base64?.let { try { Base64.decode(it, Base64.DEFAULT).let { b -> BitmapFactory.decodeByteArray(b, 0, b.size) }?.apply { setHasMipMap(true) /* or thin lines break up when shown small */ }?.asImageBitmap() } catch (_: IllegalArgumentException) { null } }
}

/** One that isn't square, as before there was a crop page, fills its tile. */
@Composable
fun Logo(logo: String?, size: Dp = 40.dp, empty: Int = R.drawable.ic_autorenew) {
    val image = picture(logo) ?: return IconBadge(empty, size = size)
    Image(image, null, Modifier.size(size).clip(RoundedCornerShape(size * 0.3f)).background(c.badge), contentScale = ContentScale.Crop)
}

/** The user's picture, else the first letter of their name, else a person. */
@Composable
fun Avatar(profile: Profile?, size: Dp, modifier: Modifier = Modifier) {
    val shape = modifier.size(size).clip(CircleShape).background(c.badge)
    picture(profile?.picture)?.let { return Image(it, null, shape, contentScale = ContentScale.Crop) }
    Box(shape, Alignment.Center) {
        val name = profile?.username
        if (name.isNullOrEmpty()) Icon(painterResource(R.drawable.ic_account_circle_fill), null, Modifier.size(size), c.accentIcon)
        else Text(name.substring(0, name.offsetByCodePoints(0, 1)).uppercase(), Modifier.clearAndSetSemantics {}, fontSize = (size.value * 0.42f).sp, fontWeight = FontWeight.Bold, color = c.apricot)
    }
}

/** The user's own picture, else the provider's app icon. */
@Composable
fun ProviderBadge(provider: PayLaterProvider?, logo: String? = null, size: Dp = 40.dp, selected: Boolean = false) {
    val shape = Modifier.size(size).clip(RoundedCornerShape(size * 0.28f))
    picture(logo)?.let { return Image(it, null, shape, contentScale = ContentScale.Crop) }
    val context = androidx.compose.ui.platform.LocalContext.current
    val icon = remember(provider) { provider?.imageName?.let { context.resources.getIdentifier(it, "drawable", context.packageName) } ?: 0 }
    if (icon != 0) return Image(painterResource(icon), null, shape, contentScale = ContentScale.Crop)
    Box(shape.background(if (selected) Color.Black.copy(alpha = 0.12f) else c.badge), Alignment.Center) {
        Icon(painterResource(R.drawable.ic_account_balance), null, Modifier.size(size * 0.5f), if (selected) c.onSelected else c.accentIcon)
    }
}

// MARK: Form rows

private val rowPad = PaddingValues(16.dp, 12.dp)

@Composable
fun FormRow(modifier: Modifier = Modifier, content: @Composable RowScope.() -> Unit) =
    Row(modifier.fillMaxWidth().heightIn(min = 52.dp).padding(rowPad), Arrangement.spacedBy(12.dp), Alignment.CenterVertically, content)

@Composable fun FormText(text: String, color: Color = c.muted, style: TextStyle = F.subhead) = Text(text, Modifier.padding(rowPad), style = style, color = color)

@Composable
fun ValueRow(label: String, value: String, strong: Boolean = false, onClick: (() -> Unit)? = null) =
    FormRow(Modifier.then(if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier).semantics(mergeDescendants = true) {}) {
        Text(label, Modifier.weight(1f), style = if (strong) F.body.semi else F.body, color = c.text)
        Text(value, Modifier.widthIn(max = 230.dp), style = if (strong) F.body.semi else F.body, color = if (strong) c.text else c.muted, textAlign = TextAlign.End)
    }

/** The heading of an expandable value inside a form card. */
@Composable
fun FormDisclosureRow(title: String, value: String? = null, detail: String? = null, warning: Boolean = false, expanded: Boolean, onClick: () -> Unit) {
    Column(Modifier.fillMaxWidth().heightIn(min = 52.dp)
        .clickable(role = Role.Button, onClick = onClick)
        .semantics(mergeDescendants = true) { stateDescription = if (expanded) "Expanded" else "Collapsed" }
        .padding(rowPad), Arrangement.spacedBy(3.dp)) {
        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
            val align = if (value == null) Modifier else Modifier.alignByBaseline()
            Text(title, Modifier.weight(1f).then(align), style = F.body, color = c.text)
            Row(align, Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                if (value != null) Text(value, style = F.subhead.semi, color = c.text)
                DisclosureChevron(expanded)
            }
        }
        if (detail != null) Text(detail, style = F.caption, color = if (warning) c.warning else c.muted)
    }
}

/** A label with an input on the right. */
@Composable
fun LabelRow(label: String, detail: String? = null, content: @Composable () -> Unit) = FormRow {
    Labelled({
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(label, style = F.body, color = c.text)
            if (detail != null) Text(detail, style = F.caption, color = c.muted)
        }
    }) { Box(Modifier.width(170.dp)) { content() } }
}

/** What a row is called and what it holds: beside each other, or with very large text below, where no word has to break. */
@Composable
private fun RowScope.Labelled(label: @Composable () -> Unit, content: @Composable () -> Unit) {
    if (LocalDensity.current.fontScale < 1.5f) { Box(Modifier.weight(1f)) { label() }; content() }
    else Column(Modifier.weight(1f), Arrangement.spacedBy(6.dp)) { label(); content() }
}

@Composable
private fun Clear(label: String, icon: Int = R.drawable.ic_cancel_fill, size: Dp = 28.dp, onClick: () -> Unit) = Box(Modifier.focusProperties { canFocus = false }.size(size).clip(CircleShape).clickable(onClickLabel = label, role = Role.Button, onClick = onClick), Alignment.Center) {
    Icon(painterResource(icon), label, Modifier.size(20.dp), c.muted)
}

/** Text with a one-tap clear button. Every password field is this one, with an eye instead. */
@Composable
fun Input(value: String, hint: String, modifier: Modifier = Modifier, keyboard: KeyboardType = KeyboardType.Text, lines: Int = 1, caps: KeyboardCapitalization = KeyboardCapitalization.Sentences,
    style: TextStyle = F.body, label: String = hint, fill: ContentType? = null, next: Boolean = false, /** The keyboard stays: it may not have worked. */ onDone: (() -> Unit)? = null, clearable: Boolean = true, onChange: (String) -> Unit) = Row(modifier, verticalAlignment = Alignment.CenterVertically) {
    val secret = keyboard == KeyboardType.Password
    var seen by remember { mutableStateOf(false) }
    // What is filled in already gets the cursor at its end, where typing and backspace go on. Given only the text, it would be at the start.
    var typed by remember { mutableStateOf(TextFieldValue(value, TextRange(value.length))) }
    val shown = if (typed.text == value) typed else if (typed.text.isEmpty()) TextFieldValue(value, TextRange(value.length)) else typed.copy(value)
    BasicTextField(shown, { typed = it; if (it.text != value) onChange(it.text) }, Modifier.weight(1f).semantics { contentDescription = label; if (fill != null) contentType = fill }, textStyle = style.copy(color = c.text), cursorBrush = SolidColor(c.amber),
        visualTransformation = if (secret && !seen) PasswordVisualTransformation() else VisualTransformation.None, keyboardOptions = KeyboardOptions(caps, keyboardType = keyboard, imeAction = if (next) ImeAction.Next else if (onDone != null) ImeAction.Done else ImeAction.Default),
        keyboardActions = KeyboardActions(onDone = onDone?.let { done -> { done() } }), singleLine = lines == 1, maxLines = lines, decorationBox = { field ->
            Box(contentAlignment = Alignment.CenterStart, propagateMinConstraints = true) { if (value.isEmpty()) Text(hint, style = style, color = c.muted, maxLines = 1, overflow = TextOverflow.Ellipsis); field() }
        })
    // A password's eye takes no focus, so the cursor and the keyboard stay. No clear button beside it: one slip would empty it.
    if (secret) Clear(if (seen) "Hide password" else "Show password", if (seen) R.drawable.ic_visibility_off else R.drawable.ic_visibility, 48.dp) { seen = !seen }
    else if (clearable && value.isNotEmpty()) Clear("Clear $label") { onChange("") }
}
@Composable fun InputRow(value: String, hint: String, lines: Int = 1, onDone: (() -> Unit)? = null, onChange: (String) -> Unit) = Input(value, hint, Modifier.fillMaxWidth().heightIn(min = 52.dp).padding(16.dp, 10.dp), lines = lines, onDone = onDone, onChange = onChange)

/** The page-level search field used by transactions and other searchable lists. */
@Composable
fun SearchField(value: String, onChange: (String) -> Unit) {
    Row(Modifier.fillMaxWidth().height(48.dp).clip(CircleShape).background(c.card).padding(start = 14.dp, end = 8.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
        Icon(painterResource(R.drawable.ic_search), null, Modifier.size(22.dp), c.muted)
        Input(value, "Search", Modifier.weight(1f), caps = KeyboardCapitalization.None, onChange = onChange)
    }
}

/** "RM", at most two decimals, a clear button, and ± where a balance may be negative (number pads have no minus). */
@Composable
fun MoneyInput(value: String, modifier: Modifier = Modifier, hint: String = "0.00", label: String = "Amount", negative: Boolean = false, large: Boolean = false, centered: Boolean = false, trailing: Boolean = false, percent: Boolean = false, clearable: Boolean = true, emphasized: Boolean = false, onChange: (String) -> Unit) {
    val style = when {
        large && emphasized -> F.largeTitle.semi.copy(fontSize = 37.sp, lineHeight = 44.sp)
        large -> F.largeTitle.semi
        else -> F.body
    }
    /** The digits of a form's big amount slide in as they are typed. The field itself is invisible under them. */
    val slides = large && centered && !emphasized
    val compact = trailing || centered && emphasized || slides
    val entry = if (compact) {
        // Measure the displayed value so RM stays next to the digits and the group can align as a whole.
        val measurer = rememberTextMeasurer()
        val width = measurer.measure(value.ifEmpty { hint }, style, maxLines = 1, softWrap = false).size.width
        val target = with(LocalDensity.current) { width.toDp() } + 2.dp
        // RM and the digits glide to their places instead of jumping there.
        Modifier.width(if (slides) animateDpAsState(target, label = "amount").value else target)
    } else Modifier
    val alignment = if (centered) Alignment.CenterHorizontally else if (trailing) Alignment.End else Alignment.Start
    Row(if (trailing) modifier.fillMaxWidth() else modifier, Arrangement.spacedBy(8.dp, alignment), Alignment.CenterVertically) {
        // Its own row, so "RM" and the digits share a baseline and both stay in the middle of a taller row.
        Row(if (centered || trailing) Modifier else Modifier.weight(1f), Arrangement.spacedBy(if (trailing) 5.dp else 8.dp)) {
            if (!percent) Text("RM", Modifier.alignByBaseline().clearAndSetSemantics {}, style = if (large) F.title2 else F.body.semi, color = c.amber)
            BasicTextField(value, { onChange(Money.limitDecimals(it)) },
                (if (compact) entry else if (centered) Modifier.width(IntrinsicSize.Min).widthIn(min = 78.dp) else Modifier.weight(1f)).alignByBaseline().semantics { contentDescription = if (percent) "$label percent" else "$label in ringgit" },
                textStyle = style.copy(color = if (slides) Color.Transparent else c.text, textAlign = TextAlign.Start), cursorBrush = SolidColor(c.amber), keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal), singleLine = true,
                decorationBox = { field -> Box(contentAlignment = Alignment.CenterStart) {
                    if (value.isEmpty() && !slides) Text(hint, style = style, color = c.muted, maxLines = 1, softWrap = false)
                    field()
                    // The hint makes way for the first digit in the same movement.
                    if (slides) SlidingDigits(value.ifEmpty { hint }, style.copy(color = if (value.isEmpty()) c.muted else c.text))
                } })
            if (percent) Text("%", Modifier.alignByBaseline(), style = style, color = c.muted)
        }
        if (negative) Box(Modifier.size(28.dp).clip(CircleShape).clickable(role = Role.Button) { onChange(if (value.startsWith("-")) value.drop(1) else "-$value") }, Alignment.Center) {
            Icon(painterResource(R.drawable.ic_exposure), "Change sign", Modifier.size(20.dp), c.apricot)
        }
        if (clearable && !trailing && value.isNotEmpty()) Clear("Clear ${label.lowercase()}") { onChange("") }
    }
}
@Composable
fun MoneyRow(value: String, label: String = "Amount", hint: String = "0.00", negative: Boolean = false, large: Boolean = false, onChange: (String) -> Unit) =
    MoneyInput(value, Modifier.fillMaxWidth().heightIn(min = 52.dp).padding(16.dp, 8.dp), hint, label, negative, large, onChange = onChange)
/** The characters of an amount, each sliding in from below as it is typed and out again as it is deleted. */
@Composable
private fun SlidingDigits(value: String, style: TextStyle) =
    Row(Modifier.wrapContentWidth(Alignment.Start, unbounded = true).clearAndSetSemantics {}) {
        // Each place is there before its digit, so that the first one to arrive slides in too.
        repeat(maxOf(value.length, 16)) { place ->
            AnimatedContent(value.getOrNull(place), transitionSpec = {
                (slideInVertically { it / 2 } + fadeIn() togetherWith slideOutVertically { it / 2 } + fadeOut()) using SizeTransform(clip = false)
            }, label = "digit") { Text(it?.toString().orEmpty(), style = style, maxLines = 1, softWrap = false) }
        }
    }

/** The big centred amount at the top of a form. */
@Composable
fun HeroAmount(title: String, value: String, onChange: (String) -> Unit, clearable: Boolean = true, emphasized: Boolean = false, below: @Composable ColumnScope.() -> Unit = {}) =
    // Room of its own above and below: it has no card to set it apart.
    Column(Modifier.fillMaxWidth().padding(vertical = 20.dp), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
        Text(title.uppercase(), style = F.caption.spaced, color = c.muted)
        MoneyInput(value, label = title, large = true, centered = true, clearable = clearable, emphasized = emphasized, onChange = onChange)
        below()
    }

/** The only way to choose a payment method: each with its icon, in the colour of its words. */
@Composable
fun PaymentMethodPicker(selected: PaymentMethod?, label: String = "Payment method", onSelect: (PaymentMethod?) -> Unit) =
    Picker(label, listOf(null) + PaymentMethod.entries, selected, { it?.label ?: "None" }, { m -> m?.let { symbolIcon(it.symbol) } ?: R.drawable.ic_block }, onSelect)

/** Shows the choice; tapping opens a menu. [icon]: beside a choice, where it has one. */
@Composable
fun <T> Picker(label: String, options: List<T>, selected: T, title: (T) -> String, icon: ((T) -> Int?)? = null, onSelect: (T) -> Unit) {
    var open by remember { mutableStateOf(false) }
    FormRow(Modifier.clickable(onClickLabel = "Change", role = Role.DropdownList) { open = true }.semantics(mergeDescendants = true) {}) {
        Text(label, Modifier.weight(1f), style = F.body, color = c.text)
        Box(Modifier.widthIn(max = 220.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(title(selected), Modifier.weight(1f, false), style = F.body, color = c.muted, maxLines = 1, overflow = TextOverflow.Ellipsis)
                // Below the category's.
                icon?.invoke(selected)?.let { Box(Modifier.padding(horizontal = 8.dp).width(32.dp), Alignment.Center) { Icon(painterResource(it), null, Modifier.size(20.dp), c.muted) } }
                Icon(painterResource(R.drawable.ic_keyboard_arrow_down), null, Modifier.size(20.dp), c.muted)
            }
            DropdownMenu(open, { open = false }, Modifier.heightIn(max = 420.dp), containerColor = c.card, shape = RoundedCornerShape(16.dp)) {
                for (item in options) DropdownMenuItem({ Text(title(item), style = F.subhead, color = if (item == selected) c.apricot else c.text) }, { open = false; onSelect(item) },
                    // Also beside a choice without one, so that all the words start at the same place.
                    leadingIcon = if (icon == null) null else ({ Box(Modifier.size(20.dp)) { icon(item)?.let { Icon(painterResource(it), null, tint = c.text) } } }),
                    trailingIcon = if (item == selected) ({ Icon(painterResource(R.drawable.ic_check), "Selected", Modifier.size(18.dp), c.apricot) }) else null)
            }
        }
    }
}

@Composable
internal fun Modifier.choiceBackground(on: Boolean, shape: androidx.compose.ui.graphics.Shape, idle: Color): Modifier =
    clip(shape).background(if (on) c.selected else idle)

/** One of a few things side by side, the only such control in the app. The chosen one slides to its place. [inCard]: on a card instead of directly on the page.
 *  [at]: where it is, kept by a page that is made anew when the choice changes. */
@Composable
fun <T> Segments(options: List<T>, selected: T, title: (T) -> String, modifier: Modifier = Modifier, inCard: Boolean = false, at: State<Float> = chosenPlace(options.indexOf(selected)), icon: ((T) -> Int)? = null, onSelect: (T) -> Unit) {
    val stacked = LocalDensity.current.fontScale >= 1.5f && options.size > 2
    // One size for all of them: long or many words take the smaller one.
    val font = if (options.size * options.maxOf { title(it).length } > 36) F.footnote.semi else F.subhead.semi
    val fill = if (selected in options) c.selected else Color.Transparent
    val shape = RoundedCornerShape(9.dp)
    val option = @Composable { item: T, place: Modifier ->
        // As much in the other colour as the orange one covers it, so they always fit together.
        val ink = lerp(c.text, c.onSelected, if (selected in options) (1 - abs(at.value - options.indexOf(item))).coerceIn(0f, 1f) else 0f)
        Box(place.heightIn(min = 42.dp).clip(shape).clickable(role = Role.RadioButton) { onSelect(item) }.semantics { this.selected = item == selected }.padding(4.dp, 6.dp), Alignment.Center) {
            if (icon == null) Fit(title(item), font, ink, least = 0.6f)
            else Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(painterResource(icon(item)), null, Modifier.size(14.dp), ink)
                Fit(title(item), font, ink, least = 0.6f)
            }
        }
    }
    val bar = modifier.fillMaxWidth().then(if (inCard) Modifier.clip(RoundedCornerShape(13.dp)).background(c.raised) else Modifier.card(13.dp)).padding(4.dp).drawBehind {
        val part = if (stacked) Size(size.width, size.height / options.size) else Size(size.width / options.size, size.height)
        val start = if (stacked) Offset(0f, at.value * part.height) else Offset(at.value * part.width, 0f)
        drawRoundRect(fill, start, part, CornerRadius(9.dp.toPx()))
    }.semantics { selectableGroup() }
    if (stacked) Column(bar) { for (item in options) option(item, Modifier.fillMaxWidth()) } else Row(bar) { for (item in options) option(item, Modifier.weight(1f)) }
}
@Composable fun chosenPlace(index: Int) = animateFloatAsState(index.coerceAtLeast(0).toFloat(), snappy(), label = "chosen")
@Composable fun <T> SegmentRow(options: List<T>, selected: T, title: (T) -> String, onSelect: (T) -> Unit) = Segments(options, selected, title, Modifier.padding(12.dp), inCard = true, onSelect = onSelect)

@Composable
fun SwitchRow(title: String, on: Boolean, subtitle: String? = null, icon: Int? = null, onChange: (Boolean) -> Unit) =
    FormRow(Modifier.clickable(role = Role.Switch) { onChange(!on) }.semantics(mergeDescendants = true) { toggleableState = if (on) androidx.compose.ui.state.ToggleableState.On else androidx.compose.ui.state.ToggleableState.Off }) {
        if (icon != null) Icon(painterResource(icon), null, Modifier.size(22.dp), c.accentIcon)
        Column(Modifier.weight(1f)) { Text(title, style = F.body, color = c.text); if (subtitle != null) Note(subtitle) }
        Switch(on, null, colors = SwitchDefaults.colors(checkedTrackColor = c.controlAccent, checkedThumbColor = Color.White, uncheckedTrackColor = c.raised, uncheckedBorderColor = c.muted, uncheckedThumbColor = c.muted))
    }

@Composable
fun <T> Chips(items: List<T>, selected: T, title: (T) -> String, modifier: Modifier = Modifier.padding(horizontal = 12.dp, vertical = 10.dp), detail: (T) -> String? = { null }, /** An account's, for its logo. */ style: (T) -> CardStyle? = { null }, onSelect: (T) -> Unit) {
    val scroll = rememberScrollState()
    // Where the chosen one is: chosen elsewhere, it may lie past the edge.
    var place by remember { mutableStateOf<IntRange?>(null) }
    LaunchedEffect(place, scroll.viewportSize) {
        val (start, end) = place?.let { it.first to it.last } ?: return@LaunchedEffect
        if (scroll.viewportSize == 0) return@LaunchedEffect
        if (start < scroll.value) scroll.animateScrollTo(start) else if (end > scroll.value + scroll.viewportSize) scroll.animateScrollTo(end - scroll.viewportSize)
    }
    Row(Modifier.fillMaxWidth().horizontalScroll(scroll).then(modifier).semantics { selectableGroup() }, Arrangement.spacedBy(8.dp)) {
        for (item in items) {
            val on = item == selected
            Row((if (on) Modifier.onPlaced { val x = it.positionInParent().x.toInt(); place = x - it.size.height / 2..x + it.size.width + it.size.height } else Modifier)
                .choiceBackground(on, CircleShape, c.raised).clickable(role = Role.RadioButton) { onSelect(item) }.semantics { this.selected = on }
                .heightIn(min = 42.dp).padding(start = if (style(item) == null) 14.dp else 9.dp, end = 14.dp, top = 6.dp, bottom = 6.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                style(item)?.let { CardLogo(it, 24.dp, if (on) Color.Black.copy(alpha = 0.12f) else c.badge, if (on) c.onSelected else c.text) }
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    Text(title(item), style = F.subhead.semi, color = if (on) c.onSelected else c.text)
                    detail(item)?.let { Text(it, style = F.caption2.semi, color = if (on) c.onSelected else c.income) }
                }
            }
        }
    }
}

/** The accounts, each with its bank's logo. [none]: what no account is called, or null where one is needed. */
@Composable
fun AccountChips(accounts: List<Account>, selected: String?, none: String? = "None", onSelect: (String?) -> Unit) =
    Chips((if (none == null) emptyList() else listOf(null)) + accounts.inOrder.map { it.id }, selected, { id -> accounts.find { it.id == id }?.name ?: none.orEmpty() }, style = { id -> accounts.find { it.id == id }?.style }, onSelect = onSelect)

/** The only way a form asks for an account. */
@Composable
fun AccountPicker(title: String, accounts: List<Account>, selected: String?, none: String? = null, onSelect: (String?) -> Unit) = Column(Modifier.padding(top = 8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
    Text(title, Modifier.padding(horizontal = 16.dp), style = F.body, color = c.text)
    Box(Modifier.fillMaxWidth().padding(horizontal = 16.dp).clip(RoundedCornerShape(16.dp)).background(c.canvas)) {
        AccountChips(accounts, selected, none, onSelect)
    }
}

/** Where a transfer comes from and where it goes. They can't be the same: choosing the other one's account swaps them. */
@Composable
fun TransferAccounts(accounts: List<Account>, from: String?, to: String?, none: String? = null, asking: Asking? = null, onSelect: (from: String?, to: String?) -> Unit) = Column {
    val source = @Composable { AccountPicker("From account", accounts, from, none) { onSelect(it, if (it != null && it == to) from else to) } }
    val target = @Composable { AccountPicker("To account", accounts.filter { it.id != from }, to, none) { onSelect(from, it) } }
    if (asking == null) { source(); target() } else { Asked(asking, Spot.ACCOUNT, from) { source() }; Asked(asking, Spot.DESTINATION, to) { target() } }
}

// MARK: What Save asks for

/** The fields a form can ask for. */
enum class Spot { AMOUNT, NAME, ACCOUNT, DESTINATION, ITEMS, PERSON, TARGET, SAVED, STEP, LIMIT, AVAILABLE, BUFFER, ESSENTIAL, FEE, DISCOUNT, DOWN, SCHEDULE, PEOPLE, SUMMARY, CHOICE, PASSWORD }

/** Why Save did nothing. The [Asked] field of that spot says it and comes into view. */
class Asking {
    var at by mutableStateOf<Spot?>(null); private set
    var why by mutableStateOf(""); private set
    /** So that the next tap on Save goes there again. */
    var taps by mutableIntStateOf(0); private set
    fun ask(spot: Spot, text: String) { at = spot; why = text; taps++ }
    fun clear() { at = null }
}

@Composable fun rememberAsking() = remember { Asking() }

/** A field Save may ask for: what is wrong stands right under it until [value] changes. */
@Composable
fun Asked(asking: Asking, spot: Spot, value: Any?, centered: Boolean = false, field: @Composable () -> Unit) {
    val view = remember { BringIntoViewRequester() }
    val focus = LocalFocusManager.current
    var before by remember { mutableStateOf(value) }
    LaunchedEffect(value) { if (value != before) { before = value; if (asking.at == spot) asking.clear() } }
    LaunchedEffect(asking.taps) {
        if (asking.at != spot) return@LaunchedEffect
        // The keyboard closes and the message takes its place first, or the field comes up short.
        focus.clearFocus()
        delay(250)
        view.bringIntoView()
    }
    Column(Modifier.fillMaxWidth().bringIntoViewRequester(view), horizontalAlignment = if (centered) Alignment.CenterHorizontally else Alignment.Start) {
        field()
        if (asking.at == spot) Text(asking.why, Modifier.padding(start = 16.dp, end = 16.dp, bottom = 10.dp).semantics { liveRegion = LiveRegionMode.Polite }, style = F.caption, color = c.error)
    }
}

@Composable private fun Value(text: String, label: String? = null, style: TextStyle = F.subhead, onClick: () -> Unit) = Text(text, Modifier.semantics { if (label != null) contentDescription = "$label $text" }.clip(RoundedCornerShape(10.dp)).background(c.raised).clickable(role = Role.Button, onClick = onClick).padding(12.dp, 8.dp), style = style, color = c.text)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun DateButton(date: LocalDate, from: LocalDate? = null, to: LocalDate? = null, /** Read out before the date. */ label: String? = null, style: TextStyle = F.subhead, onChange: (LocalDate) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Value(date.short, label, style) { open = true }
    if (!open) return
    val day = 86_400_000L
    val state = rememberDatePickerState(date.toEpochDay() * day, selectableDates = object : SelectableDates {
        override fun isSelectableDate(utcTimeMillis: Long) = LocalDate.ofEpochDay(utcTimeMillis / day).let { (from == null || it >= from) && (to == null || it <= to) }
    })
    DatePickerDialog({ open = false }, { TextButton({ open = false; state.selectedDateMillis?.let { onChange(LocalDate.ofEpochDay(Math.floorDiv(it, day))) } }) { Text("OK", color = c.amber) } },
        dismissButton = { TextButton({ open = false }) { Text("Cancel", color = c.muted) } }, colors = DatePickerDefaults.colors(containerColor = c.card)) {
        DatePicker(state, colors = DatePickerDefaults.colors(containerColor = c.card, selectedDayContainerColor = c.selected, selectedDayContentColor = c.onSelected, todayDateBorderColor = c.controlAccent, todayContentColor = c.amber))
    }
}
@Composable
fun DateRow(label: String, date: LocalDate, from: LocalDate? = null, to: LocalDate? = null, onChange: (LocalDate) -> Unit) =
    FormRow { Text(label, Modifier.weight(1f), style = F.body, color = c.text); DateButton(date, from, to, onChange = onChange) }

/** Date and time, in Kuala Lumpur. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun MomentRow(label: String, ms: Long, onChange: (Long) -> Unit) = FormRow {
    var picking by remember { mutableStateOf(false) }
    val now = kl(ms)
    val set = { day: LocalDate, time: LocalTime -> onChange(day.atTime(time).atZone(Ledger.zone).toInstant().toEpochMilli()) }
    Labelled({ Text(label, style = F.body, color = c.text) }) {
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            DateButton(now.toLocalDate()) { set(it, now.toLocalTime()) }
            Value(clock(ms)) { picking = true }
        }
    }
    if (picking) {
        val state = rememberTimePickerState(now.hour, now.minute, android.text.format.DateFormat.is24HourFormat(LocalContext.current))
        AlertDialog({ picking = false }, { TextButton({ picking = false; set(now.toLocalDate(), LocalTime.of(state.hour, state.minute)) }) { Text("OK", color = c.amber) } },
            dismissButton = { TextButton({ picking = false }) { Text("Cancel", color = c.muted) } }, containerColor = c.card,
            text = { Box(Modifier.fillMaxWidth(), Alignment.Center) { TimePicker(state) } })
    }
}

/** Something to tick, with its row beside it. */
@Composable
fun TickRow(done: Boolean, name: String, enabled: Boolean, onTick: () -> Unit, badge: @Composable () -> Unit, status: String, warn: Boolean, amount: String, onClick: () -> Unit) =
    Row(verticalAlignment = Alignment.CenterVertically) {
        IconButton(onTick, enabled = enabled) {
            Icon(painterResource(if (done) R.drawable.ic_check_circle_fill else R.drawable.ic_radio_button_unchecked), if (done) "Undo payment for $name" else "Mark $name paid", Modifier.size(26.dp),
                if (done) c.income else if (enabled) c.financialHighlight else c.muted.copy(alpha = 0.4f))
        }
        DueRow(badge, name, status, warn, amount, Modifier.weight(1f).clickable(onClick = onClick), done)
    }

/** A logo, a name, one line about it and an amount. [quiet]: nothing left to do. */
@Composable
fun DueRow(badge: (@Composable () -> Unit)?, title: String, status: String, warns: Boolean, amount: String?, modifier: Modifier = Modifier, quiet: Boolean = false, paid: String? = null, /** A third line, under the status. */ detail: String? = null,
    /** The name stays on one line, with as many of its words as fit and no "…", so that rows are equally high. */ oneLine: Boolean = false, compactStatus: Boolean = false) =
    Row(modifier.fillMaxWidth().heightIn(min = 60.dp).padding(vertical = 10.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        val stacked = LocalDensity.current.fontScale >= 1.5f
        val ink = if (quiet) c.muted else c.text
        badge?.invoke()
        Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp)) {
            // Cut off after one line, the text ends with a whole word. At very large text that line would hold a single word.
            val whole = oneLine && !stacked
            Text(title, style = F.subhead.semi, color = ink, maxLines = if (whole) 1 else 2, overflow = if (whole) TextOverflow.Clip else TextOverflow.Ellipsis)
            DueText(status, warns, paid = paid, compact = compactStatus && !stacked)
            if (detail != null) RollingText(detail, F.caption, c.muted)
            if (stacked && amount != null) RollingText(amount, F.subhead.semi, ink, maxLines = 1)
        }
        if (!stacked && amount != null) RollingText(amount, F.subhead.semi, ink, maxLines = 1)
    }

/** When something is due. What needs attention has a sign beside its colour. */
@Composable
fun DueText(text: String, warns: Boolean, modifier: Modifier = Modifier, /** "Paid", with a green tick before the rest. */ paid: String? = null, compact: Boolean = false) = Row(modifier, Arrangement.spacedBy(4.dp), Alignment.CenterVertically) {
    if (paid != null) {
        Icon(painterResource(R.drawable.ic_check_circle_fill), null, Modifier.size(14.dp), c.income)
        Text(paid, style = F.caption, color = c.income, maxLines = 1)
    }
    if (warns) Icon(painterResource(R.drawable.ic_error_fill), null, Modifier.size(14.dp), c.warning)
    RollingText(if (paid == null) text else "· $text", F.caption, if (warns) c.warning else c.muted, least = if (compact) 0.75f else 1f)
}

/** How far away a due date is: near ones in days, others by their date. */
fun LocalDate.dueText(today: LocalDate): String {
    val days = java.time.temporal.ChronoUnit.DAYS.between(today, this).toInt()
    return when {
        days < 0 -> "${plural(-days, "day")} overdue"
        days == 0 -> "Due today"
        days == 1 -> "Due tomorrow"
        days <= 7 -> "Due in $days days"
        days <= 300 -> "Due $dayText"
        else -> "Due ${show("d MMM yyyy")}"
    }
}

/** A small button beside a row. */
@Composable
fun Pill(title: String, label: String, onClick: () -> Unit) = Box(Modifier.clip(CircleShape).clickable(role = Role.Button, onClick = onClick).padding(vertical = 8.dp)) {
    Text(title, Modifier.clip(CircleShape).background(c.raised).padding(12.dp, 8.dp).semantics { contentDescription = label }, style = F.caption.semi, color = c.apricot, maxLines = 1)
}

/** Takes [by] less room above and below than it is drawn and touched in, so that a link in a title row doesn't push what follows away. */
fun Modifier.tucked(by: Dp = 6.dp) = layout { measurable, constraints ->
    val placed = measurable.measure(constraints)
    val cut = by.roundToPx()
    layout(placed.width, maxOf(placed.height - 2 * cut, 0)) { placed.place(0, -cut) }
}

/** A small link to a page with more, in or above a card. */
@Composable
fun MoreLink(title: String, onClick: () -> Unit) = Row(Modifier.tucked().clip(CircleShape).clickable(role = Role.Button, onClick = onClick).padding(vertical = 6.dp).padding(start = 8.dp), Arrangement.spacedBy(2.dp), Alignment.CenterVertically) {
    Text(title, style = F.subhead.semi, color = c.apricot)
    Icon(painterResource(R.drawable.ic_chevron_right), null, Modifier.size(18.dp), c.apricot)
}

/** A card that shows what is in it when its title is tapped. */
@Composable
fun FoldCard(title: String, note: String? = null, modifier: Modifier = Modifier, /** Until it is tapped. */ opensByItself: Boolean = false,
    /** Where the page remembers what was tapped, when the card itself can go away. */ kept: MutableState<Boolean?> = rememberSaveable { mutableStateOf(null) }, foldsInPlace: Boolean = false, content: @Composable () -> Unit) {
    var choice by kept
    val open = choice ?: opensByItself
    Column(modifier.movingCard(20.dp).fillMaxWidth()) {
        Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(20.dp)).clickable(role = Role.Button) { choice = !open }.heightIn(min = 52.dp).padding(16.dp, 10.dp)
            .semantics(mergeDescendants = true) { stateDescription = if (open) "Expanded" else "Collapsed" }, Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
            Text(title, Modifier.weight(1f), style = F.headline, color = c.text)
            if (note != null) RollingText(note, F.subhead, c.muted)
            DisclosureChevron(open)
        }
        Folds(open, fades = !foldsInPlace) { Box(Modifier.padding(start = 16.dp, end = 16.dp, bottom = 8.dp)) { content() } }
    }
}

@Composable
private fun DisclosureChevron(expanded: Boolean) {
    val turn by animateFloatAsState(if (expanded) 180f else 0f, snappy(), label = "disclosure")
    Icon(painterResource(R.drawable.ic_keyboard_arrow_down), null, Modifier.size(20.dp).rotate(turn), c.muted)
}

/** Keeps a deleted record on screen while its page slides away. */
@Composable fun <T : Any> lastKnown(value: T?): T? { val kept = remember { arrayOfNulls<Any>(1) }; if (value != null) kept[0] = value; @Suppress("UNCHECKED_CAST") return kept[0] as T? }

fun moneyText(sen: Long?): String = sen?.takeIf { it != 0L }?.let(Money::plain).orEmpty()
