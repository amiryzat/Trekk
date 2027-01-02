package com.amiryzat.trekk.ui

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageDecoder
import android.util.Base64
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Slider
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.CanvasDrawScope
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import com.amiryzat.trekk.R
import com.amiryzat.trekk.domain.ImageCrop
import com.amiryzat.trekk.domain.*
import com.amiryzat.trekk.Book
import com.amiryzat.trekk.ItemType
import com.amiryzat.trekk.Kinds
import com.amiryzat.trekk.QrBackgroundType
import com.amiryzat.trekk.QrLookType
import com.amiryzat.trekk.Store
import com.amiryzat.trekk.item
import com.amiryzat.trekk.meta
import com.amiryzat.trekk.saveItem
import com.amiryzat.trekk.updateDetails
import com.google.mlkit.vision.barcode.BarcodeScannerOptions
import com.google.mlkit.vision.barcode.BarcodeScanning
import com.google.mlkit.vision.barcode.common.Barcode
import com.google.mlkit.vision.common.InputImage
import java.nio.ByteBuffer
import org.json.JSONObject
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import kotlin.coroutines.resume
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.sin

// Port of AccountQR.swift and QRCode.swift.

/** Which card shows its other side. In a [stack] only the [open] card has the button: the others show a strip, which is easily touched by mistake. */
class CardSides(private val stack: Boolean = false) {
    var turned by mutableStateOf<String?>(null)
    var open by mutableStateOf<String?>(null)
    fun hasButton(id: String) = !stack || open == id
    /** Whether a tap on the card was used to turn it back. */
    fun turnsBack(id: String?) = (id != null && turned == id).also { if (it) turned = null }
}
/** Null where a card can't be turned over, such as the editor. */
val LocalCardSides = staticCompositionLocalOf<CardSides?> { null }

/** Money can be received there, so its card offers a QR. */
val Account.takesQr get() = extra.qr != null || provider !in listOf(Provider.CASH, Provider.CREDIT_CARD, Provider.PAYLATER)

/** What the other side of a card and a shared picture say. */
data class QrDetails(val bank: String, val logo: BankLogo?, val holder: String?, val number: String?, val text: String, val color: Int, val design: CardDesign)
/** Null without a QR. */
fun qrDetails(name: String, style: CardStyle, extra: AccountExtra) = extra.qr?.let { QrDetails(style.logo?.name ?: name, style.logo, extra.holder?.uppercase(), extra.number, it, extra.qrColor ?: 0, style.design) }

// MARK: Reading

/** The largest QR in a picture, such as a bank's screenshot or a poster, and its colour. It stays on the phone. */
private suspend fun readQr(image: Bitmap): Pair<String, Int>? {
    val codes = BarcodeScanning.getClient(BarcodeScannerOptions.Builder().setBarcodeFormats(Barcode.FORMAT_QR_CODE).build()).use { scanner ->
        suspendCancellableCoroutine { wait -> scanner.process(InputImage.fromBitmap(image, 0)).addOnSuccessListener { wait.resume(it) }.addOnFailureListener { wait.resume(emptyList<Barcode>()) } }
    }
    val code = codes.filter { !it.rawValue.isNullOrEmpty() }.maxByOrNull { it.boundingBox?.let { box -> box.width() * box.height() } ?: 0 } ?: return null
    val text = code.rawValue!!
    if (withContext(Dispatchers.Default) { QrCode.of(text) } == null) return null
    val corners = code.cornerPoints?.takeIf { it.size == 4 } ?: return text to 0
    // From the middle of the squares in three corners. In a turned picture one of those corners has none, so the middle value counts.
    val samples = listOf(0, 1, 3).map { index ->
        // That far from both edges it is the dark middle in every size a bank uses.
        val u = 0.085f
        fun place(part: (android.graphics.Point) -> Int): Int {
            val (from, next, far, last) = List(4) { part(corners[(index + it) % 4]) }
            return (from * (1 - u) * (1 - u) + next * u * (1 - u) + far * u * u + last * (1 - u) * u).toInt()
        }
        val x = place { it.x }
        val y = place { it.y }
        val around = (-1..1).flatMap { dy -> (-1..1).map { dx -> image.getPixel((x + dx).coerceIn(0, image.width - 1), (y + dy).coerceIn(0, image.height - 1)) } }
        listOf(16, 8, 0).map { shift -> around.sumOf { it shr shift and 255 } / around.size }
    }
    val (red, green, blue) = samples.sortedBy { it.sum() }[1]
    return text to PaymentQr.color(red, green, blue)
}

// MARK: Drawing

enum class QrLayout(val id: String, val title: String, val width: Int, val height: Int) { POSTER("poster", "Poster", 360, 450), CARD("card", "Card", 360, 226) }

/**
 * The shared picture has a font of its own, as the user asked. The app keeps the system's.
 * The file is a variable font, Thin unless told otherwise, and Compose's settings for it did not take: the words came out
 * hairline. So Android's own builder makes each weight.
 */
private val faces = HashMap<Int, FontFamily>()
private fun montserrat(context: Context, weight: Int) = faces.getOrPut(weight) {
    val font = android.graphics.fonts.Font.Builder(context.resources, R.font.montserrat).setWeight(weight).setFontVariationSettings("'wght' $weight").build()
    val face = android.graphics.Typeface.CustomFallbackBuilder(android.graphics.fonts.FontFamily.Builder(font).build())
        .setStyle(android.graphics.fonts.FontStyle(weight, android.graphics.fonts.FontStyle.FONT_SLANT_UPRIGHT)).build()
    FontFamily(face)
}

/** The user's own picture behind a shared QR. It is the same on every phone. */
private object QrPhoto {
    const val ID = "photo"

    private fun bytes(photo: String) = Base64.decode(photo, Base64.DEFAULT)
    fun decode(photo: String?): ImageBitmap? = photo?.let { bytes(it) }?.let { BitmapFactory.decodeByteArray(it, 0, it.size)?.asImageBitmap() }
    fun source(photo: String) = ImageDecoder.createSource(ByteBuffer.wrap(bytes(photo)))

    /** The part of the photo that [layout] shows. */
    fun framed(photo: ImageBitmap, crop: ImageCrop, layout: QrLayout): ImageBitmap {
        val source = photo.asAndroidBitmap()
        val part = crop.copy(aspect = shape(layout)).part(source.width, source.height)
        return Bitmap.createBitmap(source, part.x, part.y, part.width, part.height).asImageBitmap()
    }

    fun shape(layout: QrLayout) = layout.width.toDouble() / layout.height

    /** Small enough to travel, and for one database row (see `QrBackground`). */
    fun packed(image: Bitmap): String {
        val scale = minOf(1f, 1600f / maxOf(image.width, image.height))
        val small = if (scale >= 1) image else Bitmap.createScaledBitmap(image, (image.width * scale).toInt().coerceAtLeast(1), (image.height * scale).toInt().coerceAtLeast(1), true)
        var jpeg = ByteArray(0)
        for (quality in listOf(80, 60, 40)) {
            jpeg = ByteArrayOutputStream().also { small.compress(Bitmap.CompressFormat.JPEG, quality, it) }.toByteArray()
            if (jpeg.size <= 500_000) break
        }
        return Base64.encodeToString(jpeg, Base64.NO_WRAP)
    }
}

/** Light and dark specks, made once. */
private val grain by lazy {
    val random = java.util.Random(1)
    val side = 256
    val pixels = IntArray(side * side) {
        val value = random.nextInt(69) - 34
        android.graphics.Color.argb(abs(value), if (value > 0) 255 else 0, if (value > 0) 255 else 0, if (value > 0) 255 else 0)
    }
    ShaderBrush(ImageShader(Bitmap.createBitmap(pixels, side, side, Bitmap.Config.ARGB_8888).asImageBitmap(), TileMode.Repeated, TileMode.Repeated))
}

/** As small as the soft copy is made. */
private fun shrunk(photo: ImageBitmap): ImageBitmap {
    val source = photo.asAndroidBitmap()
    val scale = minOf(1f, 480f / maxOf(source.width, source.height))
    return Bitmap.createScaledBitmap(source, (source.width * scale).toInt().coerceAtLeast(1), (source.height * scale).toInt().coerceAtLeast(1), true).asImageBitmap()
}

/** A soft copy of a photo, [amount] from 0 to 1: made small, then averaged three times over each way. Drawn large again it is smooth. */
private fun blurred(photo: ImageBitmap, amount: Float): ImageBitmap {
    val radius = (amount * 16).toInt()
    if (radius < 1) return photo
    val small = shrunk(photo).asAndroidBitmap()
    val width = small.width
    val height = small.height
    var pixels = IntArray(width * height).also { small.getPixels(it, 0, width, 0, 0, width, height) }
    var next = IntArray(width * height)
    repeat(3) {
        for (across in listOf(true, false)) {
            val lines = if (across) height else width
            val length = if (across) width else height
            val step = if (across) 1 else width
            for (line in 0..<lines) {
                val start = if (across) line * width else line
                var red = 0; var green = 0; var blue = 0
                fun add(at: Int, sign: Int) {
                    val pixel = pixels[start + at.coerceIn(0, length - 1) * step]
                    red += sign * (pixel shr 16 and 255); green += sign * (pixel shr 8 and 255); blue += sign * (pixel and 255)
                }
                for (at in -radius..radius) add(at, 1)
                val count = radius * 2 + 1
                for (at in 0..<length) {
                    next[start + at * step] = android.graphics.Color.rgb(red / count, green / count, blue / count)
                    add(at - radius, -1); add(at + radius + 1, 1)
                }
            }
            pixels = next.also { next = pixels }
        }
    }
    return Bitmap.createBitmap(pixels, width, height, Bitmap.Config.ARGB_8888).asImageBitmap()
}

/** Behind the shared picture: the user's photo, filling it, or the design's glow under a fine grain. */
private fun DrawScope.backdrop(u: Float, design: CardDesign, photo: ImageBitmap?) {
    if (photo != null) {
        val scale = maxOf(size.width / photo.width, size.height / photo.height)
        val part = IntSize((size.width / scale).toInt().coerceIn(1, photo.width), (size.height / scale).toInt().coerceIn(1, photo.height))
        drawImage(photo, IntOffset((photo.width - part.width) / 2, (photo.height - part.height) / 2), part,
            dstSize = IntSize(size.width.toInt(), size.height.toInt()), filterQuality = FilterQuality.High)
        drawRect(Color.Black.copy(alpha = 0.45f)) // white words stay readable on any picture
    } else {
        cardSurface(design)
        // A speck is half a dp of the layout, as on iPhone.
        withTransform({ scale(u / 2, u / 2, Offset.Zero) }) { drawRect(grain, size = size / (u / 2)) }
    }
}

/** A QR's squares as one shape, each 1 wide, with soft corners where a square has no neighbour. */
private fun squares(code: QrCode) = Path().apply {
    for (y in 0..<code.size) for (x in 0..<code.size) if (code.dark(x, y)) {
        val left = code.dark(x - 1, y)
        val right = code.dark(x + 1, y)
        val up = code.dark(x, y - 1)
        val down = code.dark(x, y + 1)
        fun round(a: Boolean, b: Boolean) = if (a || b) CornerRadius.Zero else CornerRadius(0.5f)
        val place = Rect(Offset(x.toFloat(), y.toFloat()), Size(1f, 1f))
        addRoundRect(RoundRect(place, round(left, up), round(right, up), round(right, down), round(left, down)))
        // Into the neighbours, or a hair of white shows between two squares.
        if (right) addRect(place.translate(0.5f, 0f))
        if (down) addRect(place.translate(0f, 0.5f))
    }
}

/** Draws a QR with its words, for the other side of a card and for a picture to share. [u] is how many pixels a dp has there. */
private class QrArt(val details: QrDetails, private val logo: ImageBitmap?, private val measurer: TextMeasurer, private val faces: Map<Int, FontFamily>) {
    private fun TextStyle.picture(weight: Int = 600) = copy(fontFamily = faces.getValue(weight), fontWeight = FontWeight(weight))
    private val code = QrCode.of(details.text)
    private val shape = code?.let(::squares)

    /** As large as fits in [width], on up to [lines] lines. */
    private fun words(text: String, style: TextStyle, width: Float, u: Float, lines: Int = 1): TextLayoutResult {
        var size = 1f
        while (true) {
            val set = measurer.measure(text, style.copy(fontSize = style.fontSize * size, lineHeight = style.lineHeight * size), TextOverflow.Ellipsis, true, lines,
                constraints = Constraints(maxWidth = width.toInt().coerceAtLeast(1)), density = Density(u, 1f))
            if (size < 0.6f || !set.hasVisualOverflow) return set
            size -= 0.05f
        }
    }

    private fun DrawScope.tile(at: Offset, side: Float) {
        drawRoundRect(Color.White, at, Size(side, side), CornerRadius(side * 0.1f))
        if (code == null || shape == null) return
        val edge = side * 0.09f
        val one = (side - 2 * edge) / code.size
        withTransform({ translate(at.x + edge, at.y + edge); scale(one, one, Offset.Zero) }) { drawPath(shape, Color(0xFF000000 or details.color.toLong())) }
    }

    private fun DrawScope.mark(at: Offset, side: Float) {
        val picture = logo ?: return
        clipPath(Path().apply { addRoundRect(RoundRect(Rect(at, Size(side, side)), CornerRadius(side / 4))) }) {
            drawImage(picture, dstOffset = IntOffset(at.x.toInt(), at.y.toInt()), dstSize = IntSize(side.toInt(), side.toInt()), filterQuality = FilterQuality.High)
        }
    }

    private fun ink(design: CardDesign) = if (design.isLight) Color(0xFF17171C) else Color.White

    /** Lying like a card: the words on the left, the QR on the right. [below] is the room that buttons take. [shared]: to be sent, not the other side of a card. */
    fun card(scope: DrawScope, u: Float, design: CardDesign, hidesNumber: Boolean, below: Float = 0f, shared: Boolean = false, photo: ImageBitmap? = null) = with(scope) {
        if (shared) backdrop(u, design, photo) else cardSurface(design)
        fun TextStyle.own(weight: Int) = if (shared) picture(weight) else this
        val ink = ink(design)
        val side = size.height - 44 * u
        val top = 22 * u
        val tileSide = if (shared) side else minOf(side, 136 * u)
        tile(Offset(size.width - 20 * u - tileSide, (size.height - tileSide) / 2), tileSide)
        val left = 16 * u
        val width = size.width - 48 * u - tileSide
        var y = top
        if (logo != null) { mark(Offset(left, y), 32 * u); y += 40 * u }
        drawText(words(details.bank, F.subhead.semi.own(600), width, u), ink, Offset(left, y))
        var end = top + side - below
        if (!hidesNumber) details.number?.let { val set = words(it, F.caption.own(400), width, u); end -= set.size.height; drawText(set, ink.copy(alpha = 0.72f), Offset(left, end)) }
        details.holder?.let { val set = words(it, F.caption.copy(fontWeight = FontWeight.Medium).own(500), width, u, 2); end -= set.size.height + 2 * u; drawText(set, ink, Offset(left, end)) }
    }

    /** The bank on top, the QR, and whose it is. */
    private fun poster(scope: DrawScope, u: Float, design: CardDesign, hidesNumber: Boolean, photo: ImageBitmap?) = with(scope) {
        backdrop(u, design, photo)
        val ink = ink(design)
        val side = 224 * u // 0.62 of the width, about the golden section
        val most = size.width - 48 * u
        val mark = if (logo == null) 0f else 44 * u
        val bank = words(details.bank, F.title3.picture(), most - mark, u)
        val left = (size.width - mark - bank.size.width) / 2
        mark(Offset(left, 40 * u), 34 * u)
        drawText(bank, ink, Offset(left + mark, 57 * u - bank.size.height / 2))
        val holder = details.holder?.let { words(it, F.callout.picture(), most, u) }
        val number = details.number?.takeIf { !hidesNumber }?.let { words(it, F.subhead.picture(500), most, u) }
        val below = (holder?.size?.height ?: 0) + (number?.let { it.size.height + 5 * u } ?: 0f)
        // In the middle of what the words leave.
        tile(Offset((size.width - side) / 2, 74 * u + (size.height - 114 * u - below - side) / 2), side)
        var y = size.height - 40 * u - below
        if (holder != null) { drawText(holder, ink, Offset((size.width - holder.size.width) / 2, y)); y += holder.size.height }
        if (number != null) drawText(number, ink.copy(alpha = 0.8f), Offset((size.width - number.size.width) / 2, y + 5 * u))
    }

    /** [photo] takes the place of the design; on it the words are white, as on a dark card. */
    fun picture(scope: DrawScope, layout: QrLayout, design: CardDesign, hidesNumber: Boolean, photo: ImageBitmap?) = (scope.size.width / layout.width).let { u ->
        val look = if (photo == null) design else CardDesign.all[0]
        if (layout == QrLayout.CARD) card(scope, u, look, hidesNumber, shared = true, photo = photo) else poster(scope, u, look, hidesNumber, photo)
    }

    /** Three pixels for each dp of the layout: the poster is an Instagram post, 1080 × 1350. */
    fun jpg(layout: QrLayout, design: CardDesign, hidesNumber: Boolean, photo: ImageBitmap?): ByteArray {
        val image = ImageBitmap(layout.width * 3, layout.height * 3)
        CanvasDrawScope().draw(Density(3f), LayoutDirection.Ltr, androidx.compose.ui.graphics.Canvas(image), Size(image.width.toFloat(), image.height.toFloat())) { picture(this, layout, design, hidesNumber, photo) }
        return ByteArrayOutputStream().also { image.asAndroidBitmap().compress(Bitmap.CompressFormat.JPEG, 85, it) }.toByteArray()
    }
}

@Composable
private fun rememberArt(details: QrDetails): QrArt {
    val context = LocalContext.current
    val measurer = rememberTextMeasurer(cacheSize = 32)
    val logo = remember(details.logo) { details.logo?.let { BitmapFactory.decodeResource(context.resources, logoPicture(context, it))?.asImageBitmap() } }
    val faces = remember { listOf(400, 500, 600).associateWith { montserrat(context, it) } }
    return remember(details, logo) { QrArt(details, logo, measurer, faces) }
}

private val QrLookItem.shape get() = QrLayout.entries.find { it.id == layout } ?: QrLayout.POSTER

/** Where a layout frames the photo. */
private fun QrLookItem.crop(layout: QrLayout): ImageCrop {
    val kept = if (layout == QrLayout.POSTER) poster else card
    val crop = if (kept?.size == 3) ImageCrop(kept[0], kept[1], kept[2]) else ImageCrop()
    return crop.copy(aspect = QrPhoto.shape(layout))
}

private fun QrLookItem.framing(layout: QrLayout, crop: ImageCrop) = listOf(crop.zoom, crop.x, crop.y).let { if (layout == QrLayout.POSTER) copy(poster = it) else copy(card = it) }
private fun QrLookItem.design(details: QrDetails) = CardDesign.find(design) ?: details.design
/** The account's own. Until it has one, it takes the layout, design and hidden number that all accounts had, but not the photo. */
private fun Book.qrLook(account: String): QrLookItem {
    val id = QrLookItem.idOf(account)
    return item(QrLookType, id) ?: (item(QrLookType, QrLookItem.ID) ?: QrLookItem()).let {
        it.copy(design = it.design.takeIf { design -> design != QrPhoto.ID }, blur = null, poster = null, card = null, id = id)
    }
}
private fun Book.qrPhoto(account: String) = item(QrBackgroundType, QrBackground.idOf(account))?.photo

/**
 * Until 0.32 the look and the photo stayed on each phone. This phone's go to the account only where it has none, and as
 * the oldest edit: the iPhone's lead.
 */
fun bringOverQrLook(context: Context, prefs: SharedPreferences, store: Store) {
    if (prefs.getBoolean("trekk.qr.synced", false)) return
    val file = File(context.filesDir, "qr-background.jpg")
    if (!file.exists() && prefs.all.keys.none { it.startsWith("trekk.qr.") }) return
    runCatching { // tried again at the next start
        val photo = if (file.exists()) BitmapFactory.decodeFile(file.path)?.let { QrPhoto.packed(it) } else null
        fun crop(layout: String) = prefs.getString("trekk.qr.crop.$layout", null)?.split(",")?.mapNotNull { it.toDoubleOrNull() }?.takeIf { it.size == 3 }
        val look = QrLookItem(prefs.getString("trekk.qr.design", null), prefs.getString("trekk.qr.layout", null),
            prefs.getBoolean("trekk.qr.hidesNumber", false).takeIf { prefs.contains("trekk.qr.hidesNumber") },
            if (prefs.contains("trekk.qr.blur")) prefs.getFloat("trekk.qr.blur", 0f).toDouble() else null, crop("poster"), crop("card"))
        val linked = store.write {
            if (db.meta("user") == null) return@write false // never into what belongs to nobody yet
            fun <T : Record> add(type: ItemType<T>, value: T) {
                if (value.id in book[Kinds.items]) return
                val data = JSONObject().put("id", value.id.uppercase()).also { type.write(it, value) }.toString()
                put(Kinds.items, Item(value.id, type.kind, data, now, 1))
            }
            photo?.let { add(QrBackgroundType, QrBackground(it)) }
            add(QrLookType, look)
            true
        }
        if (linked) prefs.edit().putBoolean("trekk.qr.synced", true).apply()
    }
}

private suspend fun share(context: Context, ui: Ui, art: QrArt, look: QrLookItem, photo: String?, message: String? = null) {
    val layout = look.shape
    val design = look.design(art.details)
    val isPhoto = look.design == QrPhoto.ID
    val hides = look.hidesNumber == true
    val blur = (look.blur ?: 0.0).toFloat()
    val file = try {
        withContext(Dispatchers.Default) {
            val folder = File(context.cacheDir, "reports")
            folder.deleteRecursively()
            folder.mkdirs()
            File(folder, "${art.details.bank.replace('/', ' ')} QR.jpg").also { it.writeBytes(art.jpg(layout, design, hides, if (isPhoto) QrPhoto.decode(photo)?.let { blurred(QrPhoto.framed(it, look.crop(layout), layout), blur) } else null)) }
        }
    } catch (_: IOException) { ui.problem = "Couldn't share" to "Could not make the picture. Please try again."; return }
    val uri = FileProvider.getUriForFile(context, "${context.packageName}.files", file)
    context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("image/jpeg").putExtra(Intent.EXTRA_STREAM, uri).putExtra(Intent.EXTRA_TEXT, message)
        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION).apply { clipData = ClipData.newRawUri(null, uri) }, null))
}

/** The picture that an account sends, for pages other than its own. [send] takes the words that go with it. */
class QrPicture(val details: QrDetails, val hidesNumber: Boolean, val layout: QrLayout, val draw: DrawScope.() -> Unit, val send: (String) -> Unit)

/** Null without a QR. */
@Composable
fun rememberQrPicture(account: Account): QrPicture? {
    val details = qrDetails(account.name, account.style, account.extra) ?: return null
    val context = LocalContext.current
    val ui = LocalUi.current
    val scope = rememberCoroutineScope()
    val book = LocalBook.current
    val art = rememberArt(details)
    val look = remember(book, account.id) { book.qrLook(account.id) }
    val photo = remember(book[Kinds.items][QrBackground.idOf(account.id)]) { book.qrPhoto(account.id) }
    val layout = look.shape
    val isPhoto = look.design == QrPhoto.ID
    val backdrop by produceState<ImageBitmap?>(null, photo, look) {
        value = if (!isPhoto) null else withContext(Dispatchers.Default) { QrPhoto.decode(photo)?.let { blurred(QrPhoto.framed(it, look.crop(layout), layout), (look.blur ?: 0.0).toFloat()) } }
    }
    return QrPicture(details, look.hidesNumber == true, layout, { art.picture(this, layout, look.design(details), look.hidesNumber == true, backdrop) }) { scope.launch { share(context, ui, art, look, photo, it) } }
}

// MARK: On the card

/** In the corner of a card: turns it over to its QR, or adds one. */
@Composable
fun CardQrButton(id: String, hasQr: Boolean, sides: CardSides, ink: Color) {
    val ui = LocalUi.current
    val shows = sides.hasButton(id) && sides.turned != id
    val seen by animateFloatAsState(if (sides.hasButton(id)) 1f else 0f, tween(200), label = "QR button")
    Box(Modifier.requiredSize(48.dp).graphicsLayer { alpha = seen }.clip(CircleShape)
        .then(if (shows) Modifier.clickable(role = Role.Button) { if (hasQr) sides.turned = id else ui.push { AccountQrPage(id) } } else Modifier.clearAndSetSemantics {}), Alignment.Center) {
        Box(Modifier.size(36.dp).clip(CircleShape).background(ink.copy(alpha = 0.1f)), Alignment.Center) {
            Icon(painterResource(R.drawable.ic_qr_code_2), if (hasQr) "Show QR" else "Add QR", Modifier.size(20.dp), ink)
        }
    }
}

/** Turns a card over in its place. The other side is built when it is first asked for. */
@Composable
fun TurningCard(card: CardData, sides: CardSides, modifier: Modifier, front: @Composable () -> Unit) {
    val isTurned = sides.turned == card.id
    val details = qrDetails(card.name, card.style, card.extra)
    LaunchedEffect(details == null) { if (details == null) sides.turnsBack(card.id) }
    val angle = animateFloatAsState(if (isTurned) 180f else 0f, tween(450), label = "turn")
    val hasBack by remember { derivedStateOf { angle.value > 0f } }
    // It gets a little smaller on the way, so the near edge stays inside the deck, which is as high as a card.
    fun GraphicsLayerScope.side(turn: Float) {
        rotationY = turn
        cameraDistance = 16 * density
        val small = 1 - 0.15f * abs(sin(turn * PI.toFloat() / 180))
        scaleX = small
        scaleY = small
        alpha = if (abs(turn) < 90) 1f else 0f
    }
    Box(modifier) {
        Box(Modifier.graphicsLayer { side(angle.value) }.then(if (isTurned) Modifier.clearAndSetSemantics {} else Modifier)) { front() }
        if ((isTurned || hasBack) && details != null) Box(Modifier.matchParentSize().graphicsLayer { side(angle.value - 180) }
            // Takes the touches, which would reach the eye on the front otherwise.
            .then(if (isTurned) Modifier.clickable(remember { MutableInteractionSource() }, null, onClickLabel = "Turn back") { sides.turned = null } else Modifier)) { CardBack(card.id, details, isTurned) }
    }
}

/** The QR on the other side of a card, with the fastest way to send it. */
@Composable
private fun CardBack(id: String, details: QrDetails, active: Boolean) {
    val ui = LocalUi.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val art = rememberArt(details)
    val book = LocalBook.current
    val ink = if (details.design.isLight) Color(0xFF17171C) else Color.White
    var copied by remember { mutableStateOf(false) }
    LaunchedEffect(copied) { if (copied) { delay(1500); copied = false } }
    Box(Modifier.fillMaxSize().clip(RoundedCornerShape(24.dp))) {
        Canvas(Modifier.fillMaxSize().semantics { contentDescription = listOfNotNull("QR code", details.bank, details.holder, details.number).joinToString(", "); role = Role.Image }) {
            art.card(this, density, details.design, false, 42.dp.toPx())
        }
        @Composable fun button(icon: Int, label: String, onClick: () -> Unit) = Box(Modifier.size(width = 40.dp, height = 46.dp).clip(CircleShape).clickable(active, role = Role.Button, onClick = onClick), Alignment.Center) {
            Box(Modifier.size(34.dp).clip(CircleShape).background(ink.copy(alpha = 0.1f)), Alignment.Center) { Icon(painterResource(icon), label, Modifier.size(18.dp), ink) }
        }
        Row(Modifier.align(Alignment.BottomStart).padding(start = 13.dp, bottom = 16.dp)) {
            button(R.drawable.ic_share, "Share QR") { scope.launch { share(context, ui, art, book.qrLook(id), book.qrPhoto(id)) } }
            if (details.number != null) button(if (copied) R.drawable.ic_check else R.drawable.ic_content_copy, if (copied) "Copied" else "Copy account number") {
                context.getSystemService(ClipboardManager::class.java).setPrimaryClip(ClipData.newPlainText("Account number", details.number))
                copied = true
            }
            button(R.drawable.ic_edit, "Edit QR") { ui.push { AccountQrPage(id) } }
        }
    }
}

// MARK: The page

/** An account's QR: choosing it, what it is sent with, and how that looks. */
@Composable
fun AccountQrPage(id: String) {
    val ui = LocalUi.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val book = LocalBook.current
    val account = lastKnown(book.account(id)) ?: return
    val saved by rememberUpdatedState(book.qrLook(id))
    /** What was changed here and isn't stored yet: a moving slider writes once it rests. */
    var chosen by remember { mutableStateOf<QrLookItem?>(null) }
    val look = chosen ?: saved
    fun choose(change: QrLookItem.() -> QrLookItem) { chosen = (chosen ?: saved).change() }
    val photoItem = book[Kinds.items][QrBackground.idOf(id)]
    val photo = remember(photoItem) { book.qrPhoto(id) }
    var holder by remember { mutableStateOf(account.extra.holder.orEmpty()) }
    var number by remember { mutableStateOf(account.extra.number.orEmpty()) }
    /** What is stored of both. Without a change nothing is written, as the other phone may have been used. */
    var stored by remember { mutableStateOf(listOf(holder, number)) }
    /** What is being done with a picked picture. */
    var working by remember { mutableStateOf<String?>(null) }
    var backdrop by remember { mutableStateOf<ImageBitmap?>(null) }
    LaunchedEffect(photo) { backdrop = withContext(Dispatchers.Default) { QrPhoto.decode(photo) } } // also when the other phone's arrives
    // Each layout's part of the photo. While the slider moves, each soft copy is finished and shown, then the newest amount is
    // taken: cancelled for every movement, none was shown until the finger rested.
    val soft = remember { mutableStateMapOf<QrLayout, ImageBitmap>() }
    for (layout in QrLayout.entries) {
        val crop = look.crop(layout)
        LaunchedEffect(backdrop, crop) {
            val photo = backdrop ?: return@LaunchedEffect
            val (framed, small) = withContext(Dispatchers.Default) { QrPhoto.framed(photo, crop, layout).let { it to shrunk(it) } }
            // The 16 steps that [blurred] tells apart. The sharp one is not shrunk.
            snapshotFlow { (((chosen ?: saved).blur ?: 0.0) * 16).toInt() }.collect { step ->
                soft[layout] = if (step < 1) framed else withContext(Dispatchers.Default) { blurred(small, step / 16f) }
            }
        }
    }
    var removing by remember { mutableStateOf(false) }
    fun typed(extra: AccountExtra) = extra.copy(holder = holder.trim().ifEmpty { null }, number = number.trim().ifEmpty { null })
    fun save(change: (AccountExtra) -> AccountExtra = { it }) {
        val now = listOf(holder, number)
        ui.write(then = { _: Unit -> stored = now }) { updateDetails(id) { change(typed(it)) } }
    }
    LaunchedEffect(holder, number) { if (stored != listOf(holder, number)) { delay(600); save() } }
    LaunchedEffect(chosen) {
        if (chosen == null) return@LaunchedEffect
        delay(600)
        val next = chosen ?: return@LaunchedEffect
        if (next != saved) ui.write { saveItem(QrLookType, next) } else chosen = null
    }
    LaunchedEffect(saved) { if (chosen == saved) chosen = null }
    // One write for both: a second one made while the first runs would be dropped.
    DisposableEffect(Unit) {
        onDispose {
            val text = stored != listOf(holder, number)
            val next = chosen?.takeIf { it != saved }
            if (text || next != null) ui.write {
                if (text) updateDetails(id) { typed(it) }
                if (next != null) saveItem(QrLookType, next)
            }
        }
    }

    val picker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri != null) scope.launch {
            working = "Reading QR"
            val image = withContext(Dispatchers.IO) { try { CropPicture.read(ImageDecoder.createSource(context.contentResolver, uri)).image } catch (_: IOException) { null } }
            val found = image?.let { readQr(it) }
            working = null
            if (found == null) { ui.problem = "No QR found" to "Try another picture."; return@launch }
            if (holder.isBlank()) PaymentQr.name(found.first)?.let { holder = it }
            save { it.copy(qr = found.first, qrColor = found.second) }
        }
    }
    fun pick() = picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
    /** The crop page frames [picture] as the layout on screen shows it. A new picture has no file yet. */
    fun frame(picture: CropPicture) {
        val layout = look.shape
        val shape = QrPhoto.shape(layout)
        ui.push(form = true) {
            ImageCropper(picture.framed(look.crop(layout)), CropUse.BACKDROP, shape) { cropped ->
                scope.launch {
                    var next = chosen ?: saved
                    var added: String? = null
                    if (cropped.file == null) { // a new photo, which the other layout frames in its middle
                        working = "Adding photo"
                        added = withContext(Dispatchers.Default) { QrPhoto.packed(cropped.image) }
                        working = null
                        next = next.copy(poster = null, card = null)
                    }
                    next = next.framing(layout, cropped.crop).copy(design = QrPhoto.ID)
                    chosen = next
                    ui.write("Couldn't add photo") {
                        added?.let { saveItem(QrBackgroundType, QrBackground(it, QrBackground.idOf(id))) }
                        saveItem(QrLookType, next)
                    }
                }
            }
        }
    }
    fun open(file: String?, source: () -> ImageDecoder.Source) = scope.launch {
        working = "Adding photo"
        val picture = withContext(Dispatchers.IO) { try { CropPicture.read(source(), file) } catch (_: IOException) { null } }
        working = null
        if (picture == null) ui.problem = "Couldn't add photo" to "Try another picture." else frame(picture)
    }
    val photoPicker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri != null) open(null) { ImageDecoder.createSource(context.contentResolver, uri) }
    }
    fun choosePhoto() = photoPicker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
    // A photo that is already chosen offers what to do with it.
    var photoMenu by remember { mutableStateOf(false) }
    fun pickPhoto() {
        if (backdrop == null) choosePhoto() else if (look.design == QrPhoto.ID) photoMenu = true else choose { copy(design = QrPhoto.ID) }
    }

    val details = qrDetails(account.name, account.style, typed(account.extra))
    val art = details?.let { rememberArt(it) }
    val busy = working
    val bottom: (@Composable () -> Unit)? = when {
        busy != null -> { { Box(Modifier.fillMaxWidth().height(54.dp), Alignment.Center) { LoadingRow(busy) } } }
        art == null -> { { BigButton("Choose QR image") { pick() } } }
        else -> null
    }
    Page("Bank QR", bottom = bottom, actions = {
        if (art != null) IconButton({ scope.launch { share(context, ui, art, look, photo) } }, enabled = busy == null) { Icon(painterResource(R.drawable.ic_share), "Share QR", tint = c.amber) }
    }, gap = 22.dp, moves = false, top = if (art == null) null else { { Segments(QrLayout.entries, look.shape, { it.title }) { choose { copy(layout = it.id) } } } }) {
        if (details == null || art == null) return@Page emptyPage("No QR yet", R.drawable.ic_qr_code_2)
        item("picture") {
            // The old layout fades away while the new one fades in, and the cards below glide to their places.
            AnimatedContent(look.shape, Modifier.fillMaxWidth(), { fadeIn(tween(240, 60)) togetherWith fadeOut(tween(100)) using SizeTransform(clip = false) { _, _ -> snappy() } }, Alignment.TopCenter, label = "layout") { layout ->
                val width = if (layout == QrLayout.POSTER) 252.dp else 324.dp
                Box(Modifier.fillMaxWidth(), Alignment.Center) {
                    Canvas(Modifier.width(width).aspectRatio(layout.width.toFloat() / layout.height).clip(RoundedCornerShape(21.dp)).semantics { contentDescription = "Preview"; role = Role.Image }) {
                        art.picture(this, layout, look.design(details), look.hidesNumber == true, (soft[layout] ?: backdrop).takeIf { look.design == QrPhoto.ID })
                    }
                }
            }
        }
        item("background") {
            Section("Background") {
                Box(Modifier.padding(vertical = 10.dp)) {
                    DesignChoices(look.design, details.design, leading = {
                        Box {
                            Choice("Photo", look.design == QrPhoto.ID, { pickPhoto() }, 104.dp) {
                                Box(Modifier.size(88.dp, 56.dp).clip(RoundedCornerShape(12.dp)).background(c.raised), Alignment.Center) {
                                    backdrop?.let { Image(it, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop) }
                                        ?: Icon(painterResource(R.drawable.ic_add), null, Modifier.size(22.dp), c.muted)
                                }
                            }
                            Menu(photoMenu, { photoMenu = false }, listOf(MenuItem("Choose Another", R.drawable.ic_image) { choosePhoto() },
                                MenuItem("Adjust", R.drawable.ic_crop) { photo?.let { open("") { QrPhoto.source(it) } } }))
                        }
                    }, elsewhere = look.design == QrPhoto.ID) { choose { copy(design = it) } }
                }
                Unfold(look.design == QrPhoto.ID && backdrop != null) {
                    FormRow {
                        Text("Blur", style = F.body, color = c.text)
                        Slider((look.blur ?: 0.0).toFloat(), { choose { copy(blur = it.toDouble()) } }, Modifier.weight(1f).semantics { contentDescription = "Blur" },
                            colors = SliderDefaults.colors(thumbColor = c.controlAccent, activeTrackColor = c.controlAccent, inactiveTrackColor = c.raised))
                    }
                }
            }
        }
        item("details") {
            Section {
                FormRow {
                    Text("Name", style = F.body, color = c.text)
                    Input(holder, "Optional", Modifier.weight(1f), style = F.body.copy(textAlign = TextAlign.End), label = "Name", caps = KeyboardCapitalization.Words) { holder = it }
                }
                FormRow {
                    Text("Account number", style = F.body, color = c.text)
                    Input(number, "Optional", Modifier.weight(1f), keyboard = KeyboardType.Phone, style = F.body.copy(textAlign = TextAlign.End), label = "Account number") { number = it }
                }
                SwitchRow("Show account number", look.hidesNumber != true) { choose { copy(hidesNumber = !it) } }
            }
        }
        item("buttons") {
            Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp)) {
                BigButton("Remove QR", Modifier.weight(1f), enabled = working == null, fill = c.card, color = c.error) { removing = true }
                BigButton("Change QR", Modifier.weight(1f), enabled = working == null, fill = c.amberWash, color = c.apricot) { pick() }
            }
        }
    }
    if (removing) Ask("Remove QR?", "", "Remove", close = { removing = false }) { save { it.copy(qr = null, qrColor = null) } }
}
