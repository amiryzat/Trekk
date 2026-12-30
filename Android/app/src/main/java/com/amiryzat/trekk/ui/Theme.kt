package com.amiryzat.trekk.ui

import android.app.UiModeManager
import android.os.Build
import androidx.annotation.DrawableRes
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.*
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import com.amiryzat.trekk.R
import com.amiryzat.trekk.domain.RingMath

/** The colours of Theme.swift, light and dark. [strong]: with the phone's contrast turned up. `PaletteTest` measures every pair the app uses. */
class Palette(val dark: Boolean, val strong: Boolean = false, val accent: Accent = Accent("")) {
    private fun of(light: Long, night: Long, lightAlpha: Float = 1f, nightAlpha: Float = 1f) =
        Color(0xFF000000 or if (dark) night else light).copy(alpha = if (dark) nightAlpha else lightAlpha)
    private fun of(light: Long, night: Long, strongLight: Long, strongNight: Long) = if (strong) of(strongLight, strongNight) else of(light, night)

    // Surfaces, from the page up.
    val canvas = of(0xF5F5F5, 0x181818)
    /** The page of a form, and fields inside a card. */
    val background = canvas
    val card = of(0xFFFFFF, 0x242424)
    /** Chips, badges and tracks on a card. */
    val raised = of(0xEDEDED, 0x303030)
    /** Big charcoal cards, the same in both. */
    val account = Color(0xFF242424)

    // Text. The second is for lines below, labels and placeholders.
    val text = of(0x171717, 0xF5F5F5, 0x000000L, 0xFFFFFFL)
    val muted = of(0x606060, 0xA6A6A6, 0x404040L, 0xD0D0D0L)

    /** Dots of the pages that aren't shown, and the handle of a panel. */
    val inactive = muted.copy(alpha = 0.75f)

    // Accent.
    private val night = accent.tone(0.79, 0.14, 0xF2935F)
    private val bright = accent.tone(0.85, 0.11, 0xF5B185)
    private val day = accent.tone(0.46, 0.16, 0xAA401B)
    private val deep = accent.tone(0.37, 0.135, 0x852E13)
    private val mark = accent.tone(0.588, 0.17, 0xCF5828)
    val amber = of(day, night, deep, bright)
    val apricot = of(day, bright, deep, bright)
    val accentIcon = of(mark, bright)
    val controlAccent = if (strong && accent.hue >= 0) amber else of(mark, night)
    val actionFill = of(accent.tone(0.815, 0.115, 0xF4AB80), accent.tone(0.83, 0.105, 0xF4B28A))
    val onAction = Color(0xFF171717)
    // A deeper fill identifies the selection when system contrast is increased.
    private val darkSelection = accent.tone(0.92, 0.035, 0xF0E2D9)
    val selected = of(accent.tone(0.80, 0.095, 0xF2B697), darkSelection, accent.tone(0.50, 0.12, 0xA24423), darkSelection)
    val onSelected = of(0x171717, 0x171717, 0xFFFFFFL, 0x171717L)
    val amberWash = of(mark, night, 0.06f, 0.14f)
    val badge = of(0xF3F3F3, 0x303030)

    val expenseIcon = of(0xCF5828, 0xE87A48)
    val burntOrange = of(0xAA401B, 0xE87A48, 0x852E13L, 0xF5B185L)
    val financialHighlight = of(0xAA401B, 0xF5B185, 0x852E13L, 0xF5B185L)
    val outgoing = of(0xCF5828, 0xF2935F)
    val aggregate = of(0x495970, 0xABBAD0)

    // Status. Never by colour alone: a sign, a word or an icon says the same.
    val income = of(0x146638, 0x4ADE80)
    val error = of(0xB42318, 0xFF6B60)
    /** The button behind a swiped row: a calm red that doesn't shout next to the amounts, with its words. */
    val delete = of(0xFBE3E0, 0x4A2826)
    val onDelete = of(0xA82B20, 0xFFB0A8)
    val warning = of(0xB42318, 0xF5B185)
    /** Nearly used up. Apart from [warning], which is as red as [error] in Light. */
    val caution = of(0x854D0E, 0xFACC15)
    val budgetWithin = of(0x176945, 0xA4C6AE)
    val budgetOver = of(0xAD353D, 0xF2A39D)
    /** A finished step, with white on it. */
    val success = Color(0xFF15803D)

    /** Behind a word or an icon in the same colour. */
    fun tint(color: Color) = color.copy(alpha = 0.12f)
    /** The link on [notice]. */
    val noticeLink = Color(0xFF000000 or night)

    // Lines.
    val hairline = of(0xDADADA, 0x3A3A3A, 0x767676L, 0x8A8A8AL)
    val divider = hairline
    val gridline = of(0x000000, 0xFFFFFF, 0.08f, 0.07f)
    val chartGuide = of(0x000000, 0xFFFFFF, 0.28f, 0.28f)
    /** The bar that says what was logged. Dark in both, so it stands out from the cards. */
    val notice = of(0x242424, 0x3A3A3A)

    // Charts.
    val trendStroke = if (dark) listOf(amber, apricot) else List(2) { controlAccent }
    val trendFill = if (dark) listOf(amber.copy(alpha = 0.34f), amber.copy(alpha = 0.02f)) else of(accent.tone(0.74, 0.13, 0xEF8450), night).let { listOf(it.copy(alpha = 0.14f), it.copy(alpha = 0f)) }
    val chart = listOf(of(0xCF5828, 0xF5B185), of(0xCC5337, 0xF2935F, 1f, 0.82f), of(0xCC7814, 0xE95D20, 1f, 0.82f), of(0xBC5D76, 0xC58E76),
        of(0x80688B, 0x9A7B71), of(0x606A77, 0x877E7A))

    /** A category in the user's own colour, for its icon and in charts, so that both show the same. Null is no category. */
    fun category(hex: Int?): Color {
        val rgb = (hex ?: return Color(0xFF7C7C7C)) and 0xFFFFFF
        // The default colour is stored with the category.
        return if (rgb == 0xE8742E || rgb == 0xFF7938) of(0xDC5F2B, 0xF2935F) else of(RingMath.onWhite(rgb).toLong(), rgb.toLong())
    }
    /** On a circle filled with one of them. */
    val onSwatch = Color(0xFF171717)

    val scheme: ColorScheme get() = (if (dark) darkColorScheme() else lightColorScheme()).copy(primary = if (dark) controlAccent else amber, onPrimary = if (dark) onAction else Color.White,
        secondary = apricot, onSecondary = if (dark) onAction else Color.White, tertiary = amber, onTertiary = if (dark) onAction else Color.White,
        primaryContainer = actionFill, onPrimaryContainer = onAction, secondaryContainer = amberWash, onSecondaryContainer = apricot, tertiaryContainer = amberWash,
        onTertiaryContainer = apricot, background = background, onBackground = text, surface = background, onSurface = text, surfaceVariant = raised, onSurfaceVariant = muted,
        surfaceContainerLowest = canvas, surfaceContainerLow = card, surfaceContainer = card, surfaceContainerHigh = card, surfaceContainerHighest = raised,
        surfaceTint = Color.Transparent, outline = muted, outlineVariant = divider, error = error)
}

internal val LocalAccent = staticCompositionLocalOf<MutableState<Accent>> { error("Outside TrekkTheme") }
private val LocalPalette = compositionLocalOf { Palette(true) }
val c: Palette @Composable @ReadOnlyComposable get() = LocalPalette.current

@Composable
fun TrekkTheme(dark: Boolean, content: @Composable () -> Unit) {
    // The contrast slider of Android 14 and newer: 0 is normal, 0.5 and 1 are more.
    val strong = Build.VERSION.SDK_INT >= 34 && LocalContext.current.getSystemService(UiModeManager::class.java).contrast >= 0.5f
    val context = LocalContext.current
    val choice = remember { mutableStateOf(Accent.read(context)) }
    val palette = remember(dark, strong, choice.value) { Palette(dark, strong, choice.value) }
    CompositionLocalProvider(LocalAccent provides choice, LocalPalette provides palette, LocalContentColor provides palette.text) { MaterialTheme(palette.scheme, content = content) }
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

/** Category icons are stored and synced under their iPhone names. One Android doesn't know shows as a tag. */
@DrawableRes fun symbolIcon(name: String): Int = sharedIcons[name] ?: R.drawable.ic_sell
/** For screen readers, in the icon picker. */
fun symbolLabel(name: String) = name.replace(".", " ")
