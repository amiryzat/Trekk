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

/** The brand colour, in the shades each appearance needs. A new brand colour only changes these, here and in Theme.swift. */
private object Brand {
    const val DARK = 0xF2935FL; const val DARK_SOFT = 0xF5B185L; const val DARK_DEEP = 0xE87A48L
    const val LIGHT = 0xC55E30L; const val LIGHT_TEXT = 0xA84A20L; const val LIGHT_STRONG = 0x8F330BL
    /** A main button, lighter than the rest, and what stands on it. */
    const val DARK_FILL = 0xF4B28AL; const val LIGHT_FILL = 0xF2A87EL; const val ON_FILL = 0x171717L
}

/** The colours of Theme.swift, light and dark. [strong]: with the phone's contrast turned up. `PaletteTest` measures every pair the app uses. */
class Palette(val dark: Boolean, private val strong: Boolean = false) {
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
    val amber = of(Brand.LIGHT_TEXT, Brand.DARK, Brand.LIGHT_STRONG, Brand.DARK_SOFT)
    val apricot = of(Brand.LIGHT_TEXT, Brand.DARK_SOFT, Brand.LIGHT_STRONG, Brand.DARK_SOFT)
    val burntOrange = of(Brand.LIGHT_TEXT, Brand.DARK_DEEP, Brand.LIGHT_STRONG, Brand.DARK_SOFT)
    val accentIcon = of(Brand.LIGHT, Brand.DARK_SOFT)
    val expenseIcon = of(Brand.LIGHT, Brand.DARK_DEEP)
    /** Switches, rings, progress and chart lines. */
    val controlAccent = of(Brand.LIGHT, Brand.DARK)
    /** Main buttons, with [onAction] on it. */
    val actionFill = of(Brand.LIGHT_FILL, Brand.DARK_FILL)
    val onAction = of(Brand.ON_FILL, Brand.ON_FILL)
    /** What is chosen, with [onSelected] on it. Not orange: beside a bank's logo that was too much, and it is left for the main button. */
    val selected = of(0x3A2F29, 0xF0E2D9)
    val onSelected = of(0xFFFFFF, 0x171717)
    val amberWash = of(Brand.LIGHT, Brand.DARK, 0.06f, 0.14f)
    val badge = of(0xFFF3EC, 0x303030)

    // Status. Never by colour alone: a sign, a word or an icon says the same.
    val income = of(0x146638, 0x4ADE80)
    val error = of(0xB42318, 0xFF6B60)
    /** The button behind a swiped row: a calm red that doesn't shout next to the amounts, with its words. */
    val delete = of(0xFBE3E0, 0x4A2826)
    val onDelete = of(0xA82B20, 0xFFB0A8)
    val warning = of(0xB42318, Brand.DARK_SOFT)
    /** Nearly used up. Apart from [warning], which is as red as [error] in Light. */
    val caution = of(0x854D0E, 0xFACC15)
    val budgetWithin = of(0x3B614C, 0xA4C6AE)
    val budgetOver = of(0x954541, 0xF2A39D)
    /** A finished step, with white on it. */
    val success = Color(0xFF15803D)

    /** Behind a word or an icon in the same colour. */
    fun tint(color: Color) = color.copy(alpha = 0.12f)
    /** The link on [notice]. */
    val noticeLink = Color(0xFF000000 or Brand.DARK)

    // Lines.
    val hairline = of(0xDADADA, 0x3A3A3A, 0x767676L, 0x8A8A8AL)
    val divider = hairline
    val gridline = of(0x000000, 0xFFFFFF, 0.08f, 0.07f)
    val chartGuide = of(0x000000, 0xFFFFFF, 0.28f, 0.28f)
    /** The bar that says what was logged. Dark in both, so it stands out from the cards. */
    val notice = of(0x242424, 0x3A3A3A)

    // Charts.
    val trendStroke = if (dark) listOf(amber, apricot) else List(2) { Color(0xFFD9713C) }
    val trendFill = if (dark) listOf(amber.copy(alpha = 0.34f), amber.copy(alpha = 0.02f)) else listOf(Color(0xFFE88A55).copy(alpha = 0.14f), Color(0x00E88A55))
    val chart = listOf(of(0xD9713C, Brand.DARK_SOFT), of(0xCC5337, Brand.DARK, 1f, 0.82f), of(0xCC7814, 0xE95D20, 1f, 0.82f), of(0xBC5D76, 0xC58E76),
        of(0x80688B, 0x9A7B71), of(0x606A77, 0x877E7A))

    /** A category in the user's own colour, for its icon and in charts, so that both show the same. Null is no category. */
    fun category(hex: Int?): Color {
        val rgb = (hex ?: return Color(0xFF7C7C7C)) and 0xFFFFFF
        // The default colour is stored with the category.
        return if (rgb == 0xE8742E || rgb == 0xFF7938) controlAccent else of(RingMath.onWhite(rgb).toLong(), rgb.toLong())
    }
    /** On a circle filled with one of them. */
    val onSwatch = Color(0xFF171717)

    val scheme: ColorScheme get() = (if (dark) darkColorScheme() else lightColorScheme()).copy(primary = controlAccent, onPrimary = onSelected,
        primaryContainer = actionFill, onPrimaryContainer = onAction, secondaryContainer = amberWash, onSecondaryContainer = apricot, tertiaryContainer = amberWash,
        onTertiaryContainer = apricot, background = background, onBackground = text, surface = background, onSurface = text, surfaceVariant = raised, onSurfaceVariant = muted,
        surfaceContainerLowest = canvas, surfaceContainerLow = card, surfaceContainer = card, surfaceContainerHigh = card, surfaceContainerHighest = raised,
        surfaceTint = Color.Transparent, outline = muted, outlineVariant = divider, error = error)
}

private val LocalPalette = staticCompositionLocalOf { Palette(true) }
val c: Palette @Composable @ReadOnlyComposable get() = LocalPalette.current

@Composable
fun TrekkTheme(dark: Boolean, content: @Composable () -> Unit) {
    // The contrast slider of Android 14 and newer: 0 is normal, 0.5 and 1 are more.
    val strong = Build.VERSION.SDK_INT >= 34 && LocalContext.current.getSystemService(UiModeManager::class.java).contrast >= 0.5f
    val palette = remember(dark, strong) { Palette(dark, strong) }
    CompositionLocalProvider(LocalPalette provides palette, LocalContentColor provides palette.text) { MaterialTheme(palette.scheme, content = content) }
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
private val symbols = mapOf("ellipsis.circle" to R.drawable.ic_pending, "wifi" to R.drawable.ic_wifi, "arrow.uturn.backward" to R.drawable.ic_undo,
    "arrow.up.right.circle" to R.drawable.ic_arrow_outward, "arrow.down.circle" to R.drawable.ic_arrow_circle_down, "heart.circle" to R.drawable.ic_favorite_fill,
    "heart" to R.drawable.ic_favorite, "cart" to R.drawable.ic_shopping_cart, "fork.knife" to R.drawable.ic_restaurant, "airplane" to R.drawable.ic_flight,
    "car" to R.drawable.ic_directions_car, "arrow.triangle.2.circlepath" to R.drawable.ic_autorenew, "doc.text" to R.drawable.ic_description,
    "bag" to R.drawable.ic_shopping_bag, "film" to R.drawable.ic_movie, "figure.stand" to R.drawable.ic_person, "house" to R.drawable.ic_home, "gift" to R.drawable.ic_redeem, "graduationcap" to R.drawable.ic_school,
    "scissors" to R.drawable.ic_content_cut, "figure.and.child.holdinghands" to R.drawable.ic_family_restroom, "banknote" to R.drawable.ic_payments,
    // Subcategories.
    "car.side.rear.and.collision.and.car.side.front" to R.drawable.ic_car_crash, "lock.shield" to R.drawable.ic_shield_with_house, "umbrella" to R.drawable.ic_umbrella,
    "car.badge.gearshape" to R.drawable.ic_car_repair, "licenseplate" to R.drawable.ic_pin, "creditcard" to R.drawable.ic_credit_card,
    "car.2" to R.drawable.ic_car_rental, "takeoutbag.and.cup.and.straw" to R.drawable.ic_fastfood, "fork.knife.circle" to R.drawable.ic_dinner_dining,
    "cup.and.saucer" to R.drawable.ic_local_cafe, "popcorn" to R.drawable.ic_cookie, "moped" to R.drawable.ic_moped, "fuelpump" to R.drawable.ic_local_gas_station,
    "parkingsign.circle" to R.drawable.ic_local_parking, "road.lanes" to R.drawable.ic_road, "figure.wave" to R.drawable.ic_hail,
    "train.side.front.car" to R.drawable.ic_train, "bus" to R.drawable.ic_directions_bus, "tshirt" to R.drawable.ic_apparel, "laptopcomputer" to R.drawable.ic_laptop_mac,
    "watch.analog" to R.drawable.ic_watch, "shippingbox" to R.drawable.ic_package_2, "envelope" to R.drawable.ic_mail, "bolt" to R.drawable.ic_bolt,
    "drop" to R.drawable.ic_water_drop, "iphone" to R.drawable.ic_smartphone, "flame" to R.drawable.ic_local_fire_department, "key" to R.drawable.ic_key,
    "building.columns" to R.drawable.ic_account_balance, "sofa" to R.drawable.ic_chair, "washer" to R.drawable.ic_local_laundry_service,
    "bubbles.and.sparkles" to R.drawable.ic_cleaning_services, "leaf" to R.drawable.ic_potted_plant, "hammer" to R.drawable.ic_hardware,
    "wrench.and.screwdriver" to R.drawable.ic_build, "tv" to R.drawable.ic_tv, "square.grid.2x2" to R.drawable.ic_apps, "cloud" to R.drawable.ic_cloud,
    "person.text.rectangle" to R.drawable.ic_id_card, "headphones" to R.drawable.ic_headphones, "stethoscope" to R.drawable.ic_stethoscope, "pills" to R.drawable.ic_pill,
    "mouth" to R.drawable.ic_dentistry, "eyeglasses" to R.drawable.ic_eyeglasses, "dumbbell" to R.drawable.ic_fitness_center, "comb" to R.drawable.ic_self_care,
    "face.smiling" to R.drawable.ic_face_retouching_natural, "paintbrush.pointed" to R.drawable.ic_brush, "camera.macro" to R.drawable.ic_spa,
    "shower" to R.drawable.ic_shower, "movieclapper" to R.drawable.ic_theaters, "gamecontroller" to R.drawable.ic_sports_esports,
    "ticket" to R.drawable.ic_local_activity, "soccerball" to R.drawable.ic_sports_soccer, "paintpalette" to R.drawable.ic_palette, "wineglass" to R.drawable.ic_wine_bar,
    "dice" to R.drawable.ic_casino, "airplane.departure" to R.drawable.ic_flight_takeoff, "bed.double" to R.drawable.ic_bed, "map" to R.drawable.ic_map,
    "suitcase.rolling" to R.drawable.ic_luggage, "briefcase" to R.drawable.ic_business_center, "play.rectangle" to R.drawable.ic_smart_display,
    "book" to R.drawable.ic_menu_book, "pencil.and.ruler" to R.drawable.ic_design_services, "figure.2" to R.drawable.ic_group, "stroller" to R.drawable.ic_stroller,
    "figure.child" to R.drawable.ic_child_care, "pawprint" to R.drawable.ic_pets, "giftcard" to R.drawable.ic_featured_seasonal_and_gifts,
    "hands.and.sparkles" to R.drawable.ic_volunteer_activism, "party.popper" to R.drawable.ic_celebration, "signature" to R.drawable.ic_signature,
    "chart.line.uptrend.xyaxis" to R.drawable.ic_trending_up, "moon.stars" to R.drawable.ic_mosque, "percent" to R.drawable.ic_percent,
    "exclamationmark.triangle" to R.drawable.ic_warning, "bubble.left.and.bubble.right" to R.drawable.ic_forum, "star" to R.drawable.ic_star,
    "chart.pie" to R.drawable.ic_pie_chart, "wallet.bifold" to R.drawable.ic_account_balance_wallet, "storefront" to R.drawable.ic_storefront,
    "trophy" to R.drawable.ic_trophy, "creditcard.fill" to R.drawable.ic_credit_card_fill, "qrcode" to R.drawable.ic_qr_code_2, "globe" to R.drawable.ic_language)
@DrawableRes fun symbolIcon(name: String): Int = symbols[name] ?: R.drawable.ic_sell
/** For screen readers, in the icon picker. */
fun symbolLabel(name: String) = name.replace(".", " ")
