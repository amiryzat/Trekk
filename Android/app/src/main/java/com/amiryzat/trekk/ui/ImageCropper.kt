package com.amiryzat.trekk.ui

import android.animation.ValueAnimator
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.ColorSpace
import android.graphics.ImageDecoder
import android.graphics.Paint
import android.graphics.Rect
import android.util.Base64
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.core.AnimationVector3D
import androidx.compose.animation.core.TwoWayConverter
import androidx.compose.animation.core.animate
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.systemGestureExclusion
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.geometry.toRect
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChanged
import androidx.compose.ui.input.pointer.util.VelocityTracker
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.toSize
import com.amiryzat.trekk.R
import com.amiryzat.trekk.domain.ImageCrop
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.nio.ByteBuffer
import kotlin.math.abs
import kotlin.math.roundToInt

// Port of ImageCropper.swift.

/** Where a cropped picture ends up: the most pixels it is stored with (a smaller picture isn't enlarged), and its size and shape there. */
enum class CropUse(val side: Int, val size: Dp, val shape: Shape) { LOGO(512, 52.dp, RoundedCornerShape(30)), PROFILE(320, 96.dp, CircleShape),
    /** Behind a shared QR. The whole picture is kept, with where it is framed. */
    BACKDROP(0, 0.dp, RectangleShape) }

/** A picture that is being cropped, or was. [image] is upright and small enough to move smoothly, [file] what was made of it.
 *  [halves]: the same picture and ever smaller ones, because a big photo that is shown small would shimmer. */
class CropPicture private constructor(val image: Bitmap, val halves: List<ImageBitmap>, val crop: ImageCrop = ImageCrop(), val file: String? = null,
    /** The item alone on white, when one stands out. Never for the profile picture. */
    val cutout: CropPicture? = null,
    /** Whether [crop] and [file] are of the cut-out, and whether the user wants that one. */
    val isCutout: Boolean = false, val wantsCutout: Boolean = true) {
    fun shown(white: Boolean) = if (white) cutout ?: this else this
    fun framed(crop: ImageCrop) = CropPicture(image, halves, crop, file)
    fun with(cutout: Bitmap?) = CropPicture(image, halves, crop, file, cutout?.let { of(it) })
    /** The square as a small new file, so nothing from the original (such as its location) is kept. A see-through logo is a PNG and stays so; anything else is a JPEG, which is several times smaller. */
    fun cut(crop: ImageCrop, use: CropUse, white: Boolean = false): CropPicture {
        // Nothing is made of a background: only where it is framed changes.
        if (use == CropUse.BACKDROP) return CropPicture(this.image, halves, crop, file)
        val image = shown(white).image
        val part = crop.pixels(image.width, image.height)
        var square = Bitmap.createBitmap(image, part.x, part.y, part.side, part.side)
        // By halves, so that every pixel counts.
        while (square.width >= use.side * 2) square = Bitmap.createScaledBitmap(square, square.width / 2, square.height / 2, true)
        val side = minOf(use.side, square.width)
        val small = Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888)
        Canvas(small).apply {
            if (use == CropUse.PROFILE) drawColor(android.graphics.Color.WHITE)
            drawBitmap(square, null, Rect(0, 0, side, side), Paint(Paint.FILTER_BITMAP_FLAG))
        }
        val seeThrough = use == CropUse.LOGO && IntArray(side * side).also { small.getPixels(it, 0, side, 0, 0, side, side) }.any { it ushr 24 != 255 }
        val bytes = ByteArrayOutputStream().also { small.compress(if (seeThrough) Bitmap.CompressFormat.PNG else Bitmap.CompressFormat.JPEG, if (use == CropUse.LOGO) 85 else 80, it) }.toByteArray()
        return CropPicture(this.image, halves, crop, Base64.encodeToString(bytes, Base64.NO_WRAP), cutout, white, white)
    }

    companion object {
        /** A big photo is never decoded whole. A very long one may be longer, or its short side would be too coarse. */
        fun read(source: ImageDecoder.Source, file: String? = null): CropPicture {
            val image = ImageDecoder.decodeBitmap(source) { decoder, info, _ ->
                val long = maxOf(info.size.width, info.size.height)
                val short = minOf(info.size.width, info.size.height)
                val scale = minOf(1f, minOf(4096, maxOf(2048, (1024L * long / short).toInt())) / long.toFloat())
                decoder.setTargetSize(maxOf((info.size.width * scale).roundToInt(), 1), maxOf((info.size.height * scale).roundToInt(), 1))
                decoder.setTargetColorSpace(ColorSpace.get(ColorSpace.Named.SRGB))
                decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            }
            return of(image, file)
        }

        private fun of(image: Bitmap, file: String? = null): CropPicture {
            val halves = generateSequence(image) { if (minOf(it.width, it.height) < 512) null else Bitmap.createScaledBitmap(it, it.width / 2, it.height / 2, true) }
            return CropPicture(image, halves.map { it.asImageBitmap() }.toList(), file = file)
        }
    }
}

/** Chooses, crops and readjusts the one picture of a page. */
class PictureChooser(private val scope: CoroutineScope, private val open: (CropPicture) -> Unit, private val failed: () -> Unit,
    /** Finds the item of a picture, for pictures that are shown on white. */
    private val extract: (suspend (Bitmap) -> Bitmap?)? = null) {
    /** Opens Android's photo picker, which needs no permission. */
    lateinit var pick: () -> Unit
    var isLoading by mutableStateOf(false)
        private set
    /** The picture that was cropped last, whole, until the page closes. It is never stored. */
    var last: CropPicture? = null

    /** Opens the crop page again: with the whole picture if it was chosen on this page, else with what was stored of it. */
    fun adjust(stored: String) {
        last?.let { if (it.file == stored) return open(it) }
        load(stored) { ImageDecoder.createSource(ByteBuffer.wrap(Base64.decode(stored, Base64.DEFAULT))) }
    }

    fun load(stored: String? = null, source: () -> ImageDecoder.Source) {
        if (isLoading) return
        isLoading = true
        scope.launch {
            val read = withContext(Dispatchers.IO) { try { CropPicture.read(source(), stored) } catch (_: IOException) { null } catch (_: IllegalArgumentException) { null } }
            val picture = if (read != null && extract != null) { val item = extract.invoke(read.image); withContext(Dispatchers.Default) { read.with(item) } } else read
            isLoading = false
            if (picture != null) open(picture) else failed()
        }
    }
}

/** The crop page lies over the form, which stays as it is below, with its draft. */
@Composable
fun rememberPictureChooser(use: CropUse, onDone: (String) -> Unit): PictureChooser {
    val ui = LocalUi.current
    val context = LocalContext.current
    val resolver = context.contentResolver
    val scope = rememberCoroutineScope()
    val latest by rememberUpdatedState(onDone)
    val chooser = remember {
        lateinit var chooser: PictureChooser
        chooser = PictureChooser(scope, { picture -> ui.push(form = true) { ImageCropper(picture, use) { chooser.last = it; latest(it.file!!) } } }, { ui.problem = "Couldn't load image" to "Try another photo." },
            if (use == CropUse.LOGO) { image -> ItemCutout.onWhite(context, image) } else null)
        chooser
    }
    val launcher = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri -> if (uri != null) chooser.load { ImageDecoder.createSource(resolver, uri) } }
    if (use == CropUse.LOGO) LaunchedEffect(Unit) { ItemCutout.prepare(context) }
    chooser.pick = { launcher.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }
    return chooser
}

/** What a picture is changed with: a tap chooses one, or opens a menu when there is one. [content] gets what the tap does. */
@Composable
fun PictureMenu(chooser: PictureChooser, picture: String?, remove: () -> Unit, content: @Composable (() -> Unit) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box {
        content { if (picture == null) chooser.pick() else open = true }
        if (picture != null) Menu(open, { open = false }, listOf(MenuItem("Choose Another", R.drawable.ic_image) { chooser.pick() }, MenuItem("Adjust", R.drawable.ic_crop) { chooser.adjust(picture) },
            MenuItem("Remove", R.drawable.ic_delete, color = c.error, action = remove)))
    }
}

/** The logo beside a name in a form, to tap. */
@Composable
fun LogoButton(chooser: PictureChooser, logo: String?, onChange: (String?) -> Unit) = PictureMenu(chooser, logo, { onChange(null) }) { tap ->
    Box(Modifier.clip(RoundedCornerShape(11.dp)).clickable(!chooser.isLoading, role = Role.Button, onClick = tap).semantics { contentDescription = if (logo == null) "Add logo" else "Edit logo" }.padding(end = 5.dp, bottom = 5.dp)) {
        Logo(logo, CropUse.LOGO.size, R.drawable.ic_image)
        if (chooser.isLoading) Box(Modifier.align(Alignment.Center)) { LoadingDots() }
        Box(Modifier.align(Alignment.BottomEnd).offset(5.dp, 5.dp).size(22.dp).clip(CircleShape).background(c.card).padding(2.dp).clip(CircleShape).background(c.actionFill), Alignment.Center) {
            Icon(painterResource(if (logo == null) R.drawable.ic_add else R.drawable.ic_edit), null, Modifier.size(12.dp), c.onAction)
        }
    }
}

// MARK: The page

private val itself = TwoWayConverter<AnimationVector3D, AnimationVector3D>({ it }, { it })
private val settling = springy(0.4f, threshold = AnimationVector3D(0.0002f, 0.0002f, 0.0002f))
/** Zoom, and where the picture lies on the screen: these change evenly, so whatever is under the fingers stays there while it zooms. */
private val ImageCrop.vector get() = AnimationVector3D(zoom.toFloat(), (x * zoom).toFloat(), (y * zoom).toFloat())

/** The crop as it moves. It is read only while drawing, so nothing is built again for a frame. */
private class CropMotion(start: ImageCrop, private val width: Int, private val height: Int, private val scope: CoroutineScope) {
    /** Where the fingers would have it: it can lie past an edge, and [shown] then only gives a little. */
    private var free by mutableStateOf(start)
    /** Where it comes to rest. This is what is kept. */
    var rest by mutableStateOf(start)
        private set
    private val moves = ValueAnimator.areAnimatorsEnabled()
    private var spring: Job? = null
    val most = ImageCrop.maxZoom(width, height)

    /** What the square would keep now. */
    val inside get() = free.clamped(width, height)
    val shown: ImageCrop get() {
        val zoom = if (free.zoom < 1) 1 - give(1 - free.zoom) else if (free.zoom > most) most * (1 + give(free.zoom / most - 1)) else free.zoom
        val (wide, tall) = free.copy(zoom = zoom).span(width, height)
        fun soft(middle: Double, span: Double): Double {
            val edge = minOf(span / 2, 0.5)
            return if (middle < edge) edge - give((edge - middle) / span) * span else if (middle > 1 - edge) 1 - edge + give((middle - 1 + edge) / span) * span else middle
        }
        return free.copy(zoom = zoom, x = soft(free.x, wide), y = soft(free.y, tall))
    }
    /** How far something gives that was pulled [past] its end, as in iOS's scroll views. */
    private fun give(past: Double) = 1 - 1 / (past * 0.55 + 1)

    fun hold() { spring?.cancel() }

    /** [pan] and [at], from the middle, are in sides of the square. */
    fun drag(pan: Offset, zoom: Float, at: Offset) {
        val old = free
        val next = old.copy(zoom = (old.zoom * zoom).coerceIn(0.2, most * 4))
        val (oldWide, oldTall) = old.span(width, height)
        val (wide, tall) = next.span(width, height)
        // What was under the fingers before is under them now.
        free = next.copy(x = old.x + (at.x - pan.x) * oldWide - at.x * wide, y = old.y + (at.y - pan.y) * oldTall - at.y * tall)
        if (!moves) free = inside
    }

    /** Lets go: it glides on a little and stops inside the edges. [speed] is in sides of the square per second. */
    fun release(speed: Offset) {
        if (!moves) { rest = free; return }
        val (wide, tall) = inside.span(width, height)
        val far = inside.zoom == free.zoom
        val dx = if (far) -speed.x * wide else 0.0
        val dy = if (far) -speed.y * tall else 0.0
        glide(free.copy(x = free.x + dx * 0.1, y = free.y + dy * 0.1).clamped(width, height), AnimationVector3D(0f, (dx * free.zoom).toFloat(), (dy * free.zoom).toFloat()))
    }

    fun zoom(by: Double, at: Offset = Offset.Zero) = glide(rest.zoomed(by, at.x.toDouble(), at.y.toDouble(), width, height))

    private fun glide(end: ImageCrop, speed: AnimationVector3D = AnimationVector3D(0f, 0f, 0f)) {
        rest = end
        spring?.cancel()
        if (!moves) { free = end; return }
        if (free == end) return
        spring = scope.launch {
            animate(itself, free.vector, end.vector, speed, settling) { now, _ -> free = end.copy(zoom = now.v1.toDouble(), x = now.v2.toDouble() / now.v1, y = now.v3.toDouble() / now.v1) }
            free = end
        }
    }
}

/** The square of a picture that is kept: moved and zoomed with the fingers, with a preview of what it becomes. */
@Composable
fun ImageCropper(picture: CropPicture, use: CropUse, aspect: Double = 1.0, onDone: (CropPicture) -> Unit) {
    val ui = LocalUi.current
    val screen = LocalScreen.current
    val scope = rememberCoroutineScope()
    var white by remember { mutableStateOf(picture.wantsCutout && picture.cutout != null) }
    val shown = picture.shown(white)
    // The two pictures are framed differently.
    val motion = remember(white) { CropMotion((if (white == picture.isCutout) picture.crop else ImageCrop()).copy(aspect = aspect), shown.image.width, shown.image.height, scope) }
    var saving by remember { mutableStateOf(false) }
    val done: () -> Unit = {
        val crop = motion.rest
        // An untouched picture keeps its file, instead of being compressed once more.
        if (picture.file != null && white == picture.isCutout && crop == picture.crop) ui.close(screen)
        else {
            saving = true
            scope.launch { onDone(withContext(Dispatchers.Default) { picture.cut(crop, use, white) }); ui.close(screen) }
        }
    }
    val backdrop = if (use == CropUse.LOGO) c.badge else Color.White
    val dimmed = c.background.copy(alpha = 0.75f)
    val line = c.text
    val area = Modifier.fillMaxSize().clipToBounds().systemGestureExclusion()
        .semantics {
            contentDescription = "Picture"
            stateDescription = "${(motion.rest.zoom * 100).roundToInt()} percent"
            progressBarRangeInfo = ProgressBarRangeInfo(motion.rest.zoom.toFloat(), 1f..motion.most.toFloat())
            setProgress { motion.zoom(it.coerceIn(1f, motion.most.toFloat()) / motion.rest.zoom); true }
        }
        .pointerInput(motion) {
            detectTapGestures(onDoubleTap = { at -> if (motion.rest.zoom < 1.01) motion.zoom(2.5, (at - size.toSize().toRect().center).per(kept(size.toSize(), aspect))) else motion.zoom(1 / motion.rest.zoom) })
        }
        .pointerInput(motion) { fingers(motion) }
        .drawWithCache {
            val frame = kept(size, aspect)
            val corner = Offset((size.width - frame.width) / 2, (size.height - frame.height) / 2)
            val outside = Path().apply { fillType = PathFillType.EvenOdd; addRect(size.toRect()); addRect(androidx.compose.ui.geometry.Rect(corner, frame)) }
            val thick = 1.5.dp.toPx()
            onDrawBehind {
                drawRect(backdrop, corner, frame)
                draw(shown, motion.shown, frame.height)
                drawPath(outside, dimmed)
                drawRect(line, corner - Offset(thick / 2, thick / 2), Size(frame.width + thick, frame.height + thick), style = Stroke(thick))
            }
        }
    // The frame itself shows what a background keeps.
    val preview = if (use == CropUse.BACKDROP) Modifier else Modifier.padding(28.dp).size(use.size).clip(use.shape).background(backdrop).drawBehind { draw(shown, motion.inside, size.height) }
    Column(Modifier.fillMaxSize().background(c.background).displaySides().navigationBarsPadding()) {
        Bar("Crop", true, null) { TextButton(done, enabled = !saving) { Text("Done", style = F.headline, color = if (saving) c.muted else c.amber) } }
        // Beside each other when the phone lies on its side.
        val choice: @Composable () -> Unit = { if (picture.cutout != null) Box(Modifier.width(280.dp).padding(bottom = 16.dp)) { SwitchRow("White background", white) { white = it } } }
        if (LocalConfiguration.current.orientation == Configuration.ORIENTATION_LANDSCAPE) Row(Modifier.weight(1f), verticalAlignment = Alignment.CenterVertically) { Box(Modifier.weight(1f)) { Spacer(area) }; Column(horizontalAlignment = Alignment.CenterHorizontally) { Spacer(preview); choice() } }
        else { Box(Modifier.weight(1f)) { Spacer(area) }; Spacer(preview.align(Alignment.CenterHorizontally)); Box(Modifier.align(Alignment.CenterHorizontally)) { choice() } }
    }
}

/** The part of the page that is kept. */
private fun androidx.compose.ui.unit.Density.kept(size: Size, aspect: Double): Size {
    val width = maxOf(1f, minOf(size.width - 40.dp.toPx(), (size.height - 40.dp.toPx()) * aspect.toFloat()))
    return Size(width, width / aspect.toFloat())
}

/** In widths and heights of [size]. */
private fun Offset.per(size: Size) = Offset(x / size.width, y / size.height)

/** The whole picture, with [crop] in the middle, where the kept part is [tall] high. */
private fun DrawScope.draw(picture: CropPicture, crop: ImageCrop, tall: Float) {
    val scale = (tall * crop.zoom / minOf(picture.image.height.toDouble(), picture.image.width / crop.aspect)).toFloat()
    val wide = picture.image.width * scale
    val high = picture.image.height * scale
    // The smallest one that still has a pixel for each on the screen.
    val image = picture.halves.last { it === picture.halves[0] || it.width >= wide }
    withTransform({
        translate(center.x - crop.x.toFloat() * wide, center.y - crop.y.toFloat() * high)
        scale(wide / image.width, high / image.height, Offset.Zero)
    }) { drawImage(image) }
}

/** Pinches and drags at once. It follows from where the picture is, also while that still moves. */
private suspend fun androidx.compose.ui.input.pointer.PointerInputScope.fingers(motion: CropMotion) = awaitEachGesture {
    awaitFirstDown(requireUnconsumed = false)
    motion.hold()
    val speed = VelocityTracker()
    var way = Offset.Zero
    var stretch = 1f
    var moving = false
    do {
        val event = awaitPointerEvent()
        val pan = event.calculatePan()
        val zoom = event.calculateZoom()
        way += pan
        speed.addPosition(event.changes[0].uptimeMillis, way)
        val frame = kept(size.toSize(), motion.rest.aspect)
        // A tap trembles a little.
        if (!moving) { stretch *= zoom; moving = way.getDistance() > viewConfiguration.touchSlop || abs(1 - stretch) * frame.width / 2 > viewConfiguration.touchSlop }
        else if (pan != Offset.Zero || zoom != 1f) motion.drag(pan.per(frame), zoom, (event.calculateCentroid() - size.toSize().toRect().center).per(frame))
        if (moving) for (change in event.changes) if (change.positionChanged()) change.consume()
    } while (event.changes.any { it.pressed })
    motion.release(if (moving) speed.calculateVelocity().let { Offset(it.x, it.y) }.per(kept(size.toSize(), motion.rest.aspect)) else Offset.Zero)
}
