package com.amiryzat.trekk.ui

import androidx.annotation.DrawableRes
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.*
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import com.amiryzat.trekk.R
import com.amiryzat.trekk.domain.Provider

/** The colours of Theme.swift, light and dark. */
class Palette(val dark: Boolean) {
    private fun of(light: Long, night: Long, lightAlpha: Float = 1f, nightAlpha: Float = 1f) =
        Color(0xFF000000 or if (dark) night else light).copy(alpha = if (dark) nightAlpha else lightAlpha)

    val canvas = of(0xF5F5F7, 0x000000)
    val background = of(0xF2F2F7, 0x080808)
    val card = of(0xFFFFFF, 0x191919)
    val raised = of(0xEBEBF0, 0x242424)
    val text = of(0x17171C, 0xFFFFFF)
    val muted = of(0x565662, 0xA1A1A1)
    val amber = of(0xB5471D, 0xFF7938)
    val apricot = of(0xB5471D, 0xFFAA70)
    val burntOrange = of(0xB5471D, 0xE95D20)
    val accentIcon = of(0xDA5D25, 0xFFAA70)
    val expenseIcon = of(0xDA5D25, 0xE95D20)
    val controlAccent = of(0xDA5D25, 0xFF7938)
    val income = of(0x146638, 0x4ADE80)
    val error = of(0xB42318, 0xFF453A)
    val warning = of(0xB42318, 0xFFAA70)
    val actionFill = of(0xFB7A3C, 0xFF7938)
    val onAction = of(0x17171C, 0xFFFFFF)
    val onRange = of(0x17171C, 0x080808)
    val amberWash = of(0xF97316, 0xFF7938, 0.10f, 0.14f)
    val badge = of(0xFFF3EC, 0x242424)
    val incomeMetric = of(0xFFF3EC, 0xFFAA70, 1f, 0.14f)
    val expenseMetric = of(0xFFF3EC, 0xE95D20, 1f, 0.14f)
    val hairline = of(0x000000, 0xFFFFFF, 0.05f, 0.10f)
    val divider = of(0x000000, 0xFFFFFF, 0.08f, 0.08f)
    val gridline = of(0x000000, 0xFFFFFF, 0.08f, 0.05f)
    val chartGuide = of(0x000000, 0xFFFFFF, 0.28f, 0.28f)
    val segment = of(0xFFFFFF, 0x48484A)
    val trendStroke = if (dark) listOf(amber, apricot) else List(2) { Color(0xFFEA6A2A) }
    val trendFill = if (dark) listOf(amber.copy(alpha = 0.34f), amber.copy(alpha = 0.02f)) else listOf(Color(0xFFF97316).copy(alpha = 0.14f), Color(0x00F97316))
    val chart = listOf(of(0xEA6A2A, 0xFFAA70), of(0xCC5337, 0xFF7938, 1f, 0.82f), of(0xCC7814, 0xE95D20, 1f, 0.78f), of(0xBC5D76, 0xC58E76),
        of(0x80688B, 0x92736A), of(0x606A77, 0x625955))

    fun category(hex: Int): Color {
        val rgb = hex.toLong() and 0xFFFFFF
        if (rgb == 0xE8742EL || rgb == 0xFF7938L) return of(0xDA5D25, rgb)
        // Darker on light badges, so pale custom colours stay readable.
        fun dim(shift: Int) = ((rgb shr shift and 255) * 2 / 5) shl shift
        return of(dim(16) or dim(8) or dim(0), rgb)
    }

    val scheme: ColorScheme get() = (if (dark) darkColorScheme() else lightColorScheme()).copy(primary = controlAccent, onPrimary = onAction,
        primaryContainer = actionFill, onPrimaryContainer = onAction, secondaryContainer = amberWash, onSecondaryContainer = apricot, tertiaryContainer = amberWash,
        onTertiaryContainer = apricot, background = background, onBackground = text, surface = background, onSurface = text, surfaceVariant = raised, onSurfaceVariant = muted,
        surfaceContainerLowest = canvas, surfaceContainerLow = card, surfaceContainer = card, surfaceContainerHigh = card, surfaceContainerHighest = raised,
        surfaceTint = Color.Transparent, outline = muted, outlineVariant = divider, error = error)
}

private val LocalPalette = staticCompositionLocalOf { Palette(true) }
val c: Palette @Composable @ReadOnlyComposable get() = LocalPalette.current

@Composable
fun TrekkTheme(dark: Boolean, content: @Composable () -> Unit) {
    val palette = remember(dark) { Palette(dark) }
    CompositionLocalProvider(LocalPalette provides palette) { MaterialTheme(palette.scheme, content = content) }
}

/** The iPhone app's text styles in the phone's own font. sp, so they follow the phone's text size. */
object F {
    /** Large letters look too far apart, so they sit closer. The iPhone's font does this by itself. */
    private fun style(size: Int, line: Int, weight: FontWeight = FontWeight.Normal) =
        TextStyle(fontSize = size.sp, lineHeight = line.sp, fontWeight = weight, letterSpacing = (if (size >= 28) -0.02f else if (size >= 20) -0.01f else 0f).em)
    val largeTitle = style(34, 41, FontWeight.Bold)
    val title = style(28, 34, FontWeight.Bold)
    val title2 = style(22, 28, FontWeight.SemiBold)
    val title3 = style(20, 25, FontWeight.SemiBold)
    val headline = style(17, 22, FontWeight.SemiBold)
    val body = style(17, 22)
    val callout = style(16, 21, FontWeight.SemiBold)
    val subhead = style(15, 20)
    val footnote = style(13, 18)
    val caption = style(12, 16)
    val caption2 = style(11, 13)
}
val TextStyle.bold get() = copy(fontWeight = FontWeight.Bold)
val TextStyle.semi get() = copy(fontWeight = FontWeight.SemiBold)
/** Small capitals labels: "AMOUNT FINANCED". */
val TextStyle.spaced get() = copy(fontWeight = FontWeight.SemiBold, letterSpacing = 1.sp)

val Provider.icon get() = when (this) {
    Provider.CASH -> R.drawable.ic_payments
    Provider.CREDIT_CARD -> R.drawable.ic_credit_card
    Provider.PAYLATER -> R.drawable.ic_calendar_clock
    else -> R.drawable.ic_account_balance
}

/** Category icons are stored and synced under their iPhone names. One Android doesn't know shows as a tag. */
private val symbols = mapOf("ellipsis.circle" to R.drawable.ic_pending, "wifi" to R.drawable.ic_wifi, "arrow.uturn.backward" to R.drawable.ic_undo,
    "arrow.up.right.circle" to R.drawable.ic_arrow_outward, "arrow.down.circle" to R.drawable.ic_arrow_circle_down, "heart.circle" to R.drawable.ic_favorite_fill,
    "heart" to R.drawable.ic_favorite, "cart" to R.drawable.ic_shopping_cart, "fork.knife" to R.drawable.ic_restaurant, "airplane" to R.drawable.ic_flight,
    "car" to R.drawable.ic_directions_car, "arrow.triangle.2.circlepath" to R.drawable.ic_autorenew, "doc.text" to R.drawable.ic_description,
    "bag" to R.drawable.ic_shopping_bag, "film" to R.drawable.ic_movie, "house" to R.drawable.ic_home, "gift" to R.drawable.ic_redeem, "graduationcap" to R.drawable.ic_school)
@DrawableRes fun symbolIcon(name: String): Int = symbols[name] ?: R.drawable.ic_sell
/** For screen readers, in the icon picker. */
fun symbolLabel(name: String) = name.replace(".", " ")
