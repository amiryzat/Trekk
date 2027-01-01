package com.amiryzat.trekk.ui

import android.annotation.SuppressLint
import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import com.amiryzat.trekk.Book
import com.amiryzat.trekk.Kinds
import com.amiryzat.trekk.R
import com.amiryzat.trekk.domain.*
import java.time.YearMonth

/** What one account's card shows. The amounts are this month's. */
data class CardData(val id: String, val name: String, val style: CardStyle, val balance: Long = 0, val income: Long = 0, val spending: Long = 0,
    val extra: AccountExtra = AccountExtra(), val takesQr: Boolean = false)

fun accountCards(book: Book, month: YearMonth): List<CardData> {
    val byAccount = book.confirmed.groupBy { it.accountId }
    return book.accounts.map { a ->
        val totals = Ledger.totals(byAccount[a.id].orEmpty(), month)
        CardData(a.id, a.name, a.style, book.balances[a.id] ?: 0, totals.incomeSen, totals.spendingSen, a.extra, a.takesQr)
    }
}

/** Taller with larger text, so nothing on it is cut off. */
val cardHeight: Dp @Composable get() = 84.dp + 124.dp * LocalDensity.current.fontScale
/** The part with the logo and the name, which shows in the stack. */
val cardStrip: Dp @Composable get() = 24.dp + 40.dp * LocalDensity.current.fontScale.coerceAtLeast(1f)

val CardIcon.drawable get() = when (id) {
    "card" -> R.drawable.ic_credit_card
    "cash" -> R.drawable.ic_payments
    "wallet" -> R.drawable.ic_account_balance_wallet
    "savings" -> R.drawable.ic_savings
    "work" -> R.drawable.ic_work
    "family" -> R.drawable.ic_family_restroom
    "phone" -> R.drawable.ic_smartphone
    "paylater" -> R.drawable.ic_calendar_clock
    else -> R.drawable.ic_account_balance
}

/** The bank's logo, or the icon on a plain tile. A new one pops in. */
@Composable
fun CardLogo(style: CardStyle, size: Dp = 40.dp, tile: Color, ink: Color) {
    val context = LocalContext.current
    val provider = style.payLaterAccountId?.let { LocalBook.current[Kinds.payLaterAccounts][it]?.provider }
    val providerImage = provider?.imageName?.let { context.resources.getIdentifier(it, "drawable", context.packageName) } ?: 0
    AnimatedContent(Triple(style.logo, style.icon, providerImage), Modifier.size(size), { (scaleIn(spring(0.55f, 500f), 0.5f) + fadeIn()) togetherWith fadeOut(tween(120)) using SizeTransform(clip = false) },
        contentKey = { (logo, icon, image) -> logo?.id ?: if (image != 0) image.toString() else icon.name }, label = "logo") { (logo, icon, image) ->
        val shape = Modifier.size(size).clip(RoundedCornerShape(size / 4))
        if (logo != null) Image(painterResource(picture(logo)), null, shape)
        else if (image != 0) Image(painterResource(image), null, shape)
        else Box(shape.background(tile), Alignment.Center) { Icon(painterResource(icon.drawable), null, Modifier.size(size * 0.55f), ink) }
    }
}

/** By name, because the ids are stored data. CardStyleTest checks that every logo has its picture. */
@Composable
private fun picture(logo: BankLogo): Int = logoPicture(LocalContext.current, logo)
@SuppressLint("DiscouragedApi")
fun logoPicture(context: android.content.Context, logo: BankLogo): Int = context.resources.getIdentifier("logo_${logo.id}", "drawable", context.packageName)

/** Hides or shows the amounts on every card and in the accounts screen. */
@Composable
fun Eye(color: Color, active: Boolean = true) {
    val ui = LocalUi.current
    Box(Modifier.requiredSize(48.dp).then(if (active) Modifier.clip(CircleShape).clickable(role = Role.Button) { ui.balancesHidden = !ui.balancesHidden } else Modifier.clearAndSetSemantics {}), Alignment.Center) {
        Crossfade(ui.balancesHidden, label = "eye") { Icon(painterResource(if (it) R.drawable.ic_visibility_off else R.drawable.ic_visibility), if (it) "Show balances" else "Hide balances", Modifier.size(20.dp), color) }
    }
}

private const val dots = "••••"

/** An amount that turns into dots, also for screen readers. */
@Composable
fun HideableMoney(text: String, style: TextStyle, color: Color, modifier: Modifier = Modifier, align: Alignment = Alignment.CenterStart, label: String = "Amount") =
    AnimatedContent(LocalUi.current.balancesHidden, modifier, { fadeIn() togetherWith fadeOut(tween(120)) using SizeTransform(clip = false) }, align, label = "amount") { hidden ->
        Fit(if (hidden) dots else text, style, color, Modifier.clearAndSetSemantics { contentDescription = if (hidden) "$label hidden" else if (label == "Amount") text else "$label $text" }, 0.6f)
    }

/** "RM 1,234.50" with a big whole part. A new amount rolls in. */
@Composable
fun BigMoney(sen: Long, color: Color, modifier: Modifier = Modifier, style: TextStyle = F.largeTitle.semi) =
    AnimatedContent(sen.takeIf { !LocalUi.current.balancesHidden }, modifier, { (fadeIn() + slideInVertically { it / 3 }) togetherWith (fadeOut(tween(120)) + slideOutVertically { -it / 3 }) using SizeTransform(clip = false) },
        Alignment.CenterStart, label = "balance") { shown ->
        val (sign, digits) = Money.format(shown ?: 0).split("RM")
        BasicText(buildAnnotatedString {
            withStyle(SpanStyle(fontSize = 0.5.em, fontWeight = FontWeight.Medium)) { append(if (sign.isEmpty() || shown == null) "RM " else "− RM ") }
            if (shown == null) append(dots) else {
                append(digits.dropLast(3))
                withStyle(SpanStyle(fontSize = 0.62.em)) { append(digits.takeLast(3)) }
            }
        }, Modifier.clearAndSetSemantics { contentDescription = if (shown == null) "Balance hidden" else Money.format(shown) }, style.copy(color = color), maxLines = 1, softWrap = false, overflow = TextOverflow.Ellipsis,
            autoSize = TextAutoSize.StepBased(style.fontSize * 0.4f, style.fontSize, 0.5.sp))
    }

/** The card's surface, the same in Dark and Light. A new design fades in while a light crosses it once. [content] gets the text colours. */
@Composable
fun CardFace(design: CardDesign, modifier: Modifier = Modifier, radius: Dp = 24.dp, content: @Composable BoxScope.(ink: Color, soft: Color) -> Unit = { _, _ -> }) {
    val glow by animateColorAsState(design.glow?.let { Color(0xFF000000 or it.toLong()) } ?: Color.Transparent, spring(stiffness = 250f), label = "glow")
    val light by animateFloatAsState(if (design.isLight) 1f else 0f, spring(stiffness = 250f), label = "light")
    val sweep = remember { Animatable(1f) }
    val last = remember { arrayOf(design) }
    LaunchedEffect(design) { if (last[0] != design) { last[0] = design; sweep.snapTo(0f); sweep.animateTo(1f, tween(700)) } }
    Box(modifier.clip(RoundedCornerShape(radius)).drawBehind {
        fun tone(night: Long, day: Long) = tone(light, night, day)
        cardSurface(light, glow)
        if (sweep.value < 1) {
            val at = size.width * (sweep.value * 1.8f - 0.4f)
            val half = size.width * 0.22f
            drawRect(Brush.linearGradient(0f to Color.Transparent, 0.5f to Color.White.copy(alpha = 0.10f + 0.35f * light.coerceIn(0f, 1f)), 1f to Color.Transparent, start = Offset(at - half, 0f), end = Offset(at + half, half * 0.8f)))
        }
        val rim = lerp(tone(0xFF38383C, 0xFFFFFFFF), glow.copy(alpha = 1f), 0.75f * glow.alpha)
        drawRoundRect(Brush.verticalGradient(0f to rim, 0.45f to rim.copy(alpha = 0.18f), 1f to rim.copy(alpha = 0.3f)), cornerRadius = CornerRadius(radius.toPx()), style = Stroke(1.5.dp.toPx()))
    }) { content(tone(light, 0xFFFFFFFF, 0xFF17171C), tone(light, 0xFFA1A1A8, 0xFF565A63)) }
}
private fun tone(light: Float, night: Long, day: Long) = lerp(Color(night), Color(day), light.coerceIn(0f, 1f))
/** Without the edge. [light] goes from 0, a dark card, to 1. */
private fun DrawScope.cardSurface(light: Float, glow: Color) {
    fun tone(night: Long, day: Long) = tone(light, night, day)
    val corner = Offset(size.width, size.height)
    drawRect(Brush.linearGradient(0f to tone(0xFF1A1A1D, 0xFFF3F4F6), 0.4f to tone(0xFF202023, 0xFFE4E7EC), 0.7f to tone(0xFF151517, 0xFFF1F3F6), 1f to tone(0xFF111113, 0xFFD3D8DF), start = Offset.Zero, end = corner))
    // A soft falloff: few stops would show as rings.
    drawRect(Brush.radialGradient(*Array(9) { i -> (i / 8f).let { it to glow.copy(alpha = glow.alpha * 0.95f * (1 - it) * (1 - it) * (1 + 2 * it)) } }, center = corner, radius = size.width * 0.57f))
}
fun DrawScope.cardSurface(design: CardDesign) = cardSurface(if (design.isLight) 1f else 0f, design.glow?.let { Color(0xFF000000 or it.toLong()) } ?: Color.Transparent)

/** An account's card. [eye]: false where another card covers it. [shown]: how much of the text shows. */
@Composable
fun AccountCard(card: CardData, modifier: Modifier = Modifier, eye: Boolean = true, shown: () -> Float = { 1f }, logoSize: Dp = 34.dp) {
    val sides = LocalCardSides.current?.takeIf { card.takesQr }
    if (sides == null) CardFront(card, modifier, eye, shown, logoSize, null)
    else TurningCard(card, sides, modifier.fillMaxWidth().height(cardHeight)) { CardFront(card, Modifier, eye, shown, logoSize, sides) }
}

@Composable
private fun CardFront(card: CardData, modifier: Modifier, eye: Boolean, shown: () -> Float, logoSize: Dp, sides: CardSides?) = CardFace(card.style.design, modifier.fillMaxWidth().height(cardHeight)) { ink, soft ->
    Column(Modifier.fillMaxSize().graphicsLayer { alpha = shown() }.padding(start = 18.dp, top = 14.dp, end = 18.dp, bottom = 16.dp)) {
        Row(Modifier.heightIn(min = 40.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
            CardLogo(card.style, size = logoSize, tile = ink.copy(alpha = 0.08f), ink = ink)
            Column(Modifier.weight(1f)) {
                Text(card.name.ifBlank { accountNameHint }, style = F.subhead.semi, color = if (card.name.isBlank()) soft else ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(card.style.kind, style = F.caption, color = soft, maxLines = 1)
            }
            if (sides != null) Box(Modifier.size(36.dp), Alignment.Center) { CardQrButton(card.id, card.extra.qr != null, sides, ink) }
        }
        Row(Modifier.weight(1f), verticalAlignment = Alignment.CenterVertically) {
            BigMoney(card.balance, ink, Modifier.weight(1f, false))
            Eye(soft, active = eye)
        }
        Row(Modifier.height(IntrinsicSize.Min), verticalAlignment = Alignment.CenterVertically) {
            Flow("Income this month", card.income, ink, Modifier.weight(1f))
            Box(Modifier.padding(end = 20.dp).width(1.dp).fillMaxHeight(0.7f).background(ink.copy(alpha = 0.14f)))
            Flow("Spent this month", card.spending, ink, Modifier.weight(1f))
        }
    }
}
const val accountNameHint = "e.g. Maybank, TnG eWallet"

@Composable
private fun Flow(label: String, sen: Long, ink: Color, modifier: Modifier) = Column(modifier.padding(end = 8.dp)) {
    Fit(label, F.caption2, ink.copy(alpha = 0.72f))
    HideableMoney(Money.format(sen), F.footnote.copy(fontWeight = FontWeight.Medium), ink)
}
