package com.amiryzat.trekk.domain

// Port of ImageCrop.swift; change both.

/**
 * Which square of a picture is kept, as parts of the picture, so it means the same on every screen and at every size.
 * Widths and heights are the picture's own pixels.
 */
data class ImageCrop(
    /** 1 when the picture just fills the square. */
    val zoom: Double = 1.0,
    /** What is in the middle of the square: 0 is the picture's left or top edge, 1 its right or bottom one. */
    val x: Double = 0.5, val y: Double = 0.5,
) {
    /** The square in whole pixels. */
    data class Part(val x: Int, val y: Int, val side: Int)

    /** How much of the picture's width and height the square covers. */
    fun span(width: Int, height: Int): Pair<Double, Double> {
        val side = maxOf(1, minOf(width, height)) / zoom
        return side / maxOf(1, width) to side / maxOf(1, height)
    }

    /** The nearest one that leaves no part of the square empty. */
    fun clamped(width: Int, height: Int): ImageCrop {
        val crop = ImageCrop(minOf(maxOf(zoom, 1.0), maxZoom(width, height)))
        val (wide, tall) = crop.span(width, height)
        return crop.copy(x = minOf(maxOf(x, wide / 2), 1 - wide / 2), y = minOf(maxOf(y, tall / 2), 1 - tall / 2))
    }

    /** Zooms so that what is under the fingers stays there, unless an edge is in the way. [right] and [down] are where that is, from the middle of the square and in sides of it. */
    fun zoomed(by: Double, right: Double = 0.0, down: Double = 0.0, width: Int, height: Int): ImageCrop {
        val crop = ImageCrop(minOf(maxOf(zoom * by, 1.0), maxZoom(width, height)))
        val (oldWide, oldTall) = span(width, height)
        val (wide, tall) = crop.span(width, height)
        return crop.copy(x = x + right * (oldWide - wide), y = y + down * (oldTall - tall)).clamped(width, height)
    }

    /** Always inside the picture. */
    fun pixels(width: Int, height: Int): Part {
        val crop = clamped(width, height)
        val short = minOf(width, height)
        val side = minOf(maxOf(1, Math.round(short / crop.zoom).toInt()), short)
        fun start(middle: Double, length: Int) = minOf(maxOf(0, Math.round(middle * length - side / 2.0).toInt()), length - side)
        return Part(start(crop.x, width), start(crop.y, height), side)
    }

    companion object {
        /** How much of the white square a cut-out item's longer side takes. */
        const val ITEM_SHARE = 0.86

        /** Four times, and further in a big picture, until the square covers only the 256 pixels a logo has. */
        fun maxZoom(width: Int, height: Int): Double = maxOf(4.0, minOf(width, height) / 256.0)
    }
}
