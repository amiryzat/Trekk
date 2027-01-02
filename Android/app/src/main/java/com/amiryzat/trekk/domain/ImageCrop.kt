package com.amiryzat.trekk.domain

// Port of ImageCrop.swift; change both.

/**
 * Which part of a picture is kept (a square, unless [aspect] says otherwise), as parts of the picture, so it means the same on every screen and at every size.
 * Widths and heights are the picture's own pixels.
 */
data class ImageCrop(
    /** 1 when the picture just fills the square. */
    val zoom: Double = 1.0,
    /** What is in the middle of the square: 0 is the picture's left or top edge, 1 its right or bottom one. */
    val x: Double = 0.5, val y: Double = 0.5,
    /** The kept part's width over its height. */
    val aspect: Double = 1.0,
) {
    /** The square in whole pixels. */
    data class Part(val x: Int, val y: Int, val side: Int)

    /** The height of the largest such part of a picture. */
    private fun tallest(width: Int, height: Int): Double = minOf(maxOf(1, height).toDouble(), maxOf(1, width) / aspect)

    /** How much of the picture's width and height the part covers. */
    fun span(width: Int, height: Int): Pair<Double, Double> {
        val tall = tallest(width, height) / zoom
        return tall * aspect / maxOf(1, width) to tall / maxOf(1, height)
    }

    /** The nearest one that leaves no part of the square empty. */
    fun clamped(width: Int, height: Int): ImageCrop {
        val crop = ImageCrop(minOf(maxOf(zoom, 1.0), maxZoom(width, height)), aspect = aspect)
        val (wide, tall) = crop.span(width, height)
        return crop.copy(x = minOf(maxOf(x, wide / 2), 1 - wide / 2), y = minOf(maxOf(y, tall / 2), 1 - tall / 2))
    }

    /** Zooms so that what is under the fingers stays there, unless an edge is in the way. [right] and [down] are where that is, from the middle of the square and in sides of it. */
    fun zoomed(by: Double, right: Double = 0.0, down: Double = 0.0, width: Int, height: Int): ImageCrop {
        val crop = ImageCrop(minOf(maxOf(zoom * by, 1.0), maxZoom(width, height)), aspect = aspect)
        val (oldWide, oldTall) = span(width, height)
        val (wide, tall) = crop.span(width, height)
        return crop.copy(x = x + right * (oldWide - wide), y = y + down * (oldTall - tall)).clamped(width, height)
    }

    /** A part of any shape, in whole pixels. */
    data class Box(val x: Int, val y: Int, val width: Int, val height: Int)

    /** Always inside the picture. */
    fun pixels(width: Int, height: Int): Part = part(width, height).let { Part(it.x, it.y, it.height) }

    fun part(width: Int, height: Int): Box {
        val crop = clamped(width, height)
        val most = tallest(width, height)
        val tall = minOf(maxOf(1, Math.round(most / crop.zoom).toInt()), maxOf(1, most.toInt()))
        val wide = minOf(maxOf(1, Math.round(tall * aspect).toInt()), width)
        fun start(middle: Double, length: Int, side: Int) = minOf(maxOf(0, Math.round(middle * length - side / 2.0).toInt()), length - side)
        return Box(start(crop.x, width, wide), start(crop.y, height, tall), wide, tall)
    }

    companion object {
        /** How much of the white square a cut-out item's longer side takes. */
        const val ITEM_SHARE = 0.86

        /** Four times, and further in a big picture, until the square covers only 256 pixels. */
        fun maxZoom(width: Int, height: Int): Double = maxOf(4.0, minOf(width, height) / 256.0)
    }
}
