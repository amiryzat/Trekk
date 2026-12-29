package com.amiryzat.trekk.ui

import android.content.Context
import kotlin.math.*

// Same OKLCH tones as Accent.swift. Reduce chroma until all three channels fit sRGB.
class Accent(raw: String) {
    companion object {
        val presets = linkedMapOf("Trekk Orange" to -1, "Ocean Blue" to 250, "Sage Green" to 145,
            "Lavender" to 300, "Rose" to 10, "Teal" to 185, "Amber" to 85)
        const val key = "trekk.accent"
        fun read(context: Context): Accent {
            val prefs = context.getSharedPreferences("trekk", Context.MODE_PRIVATE)
            val raw = try { prefs.getString(key, null) } catch (_: ClassCastException) { null }
            return Accent(raw.orEmpty())
        }
    }
    val hue = presets[raw] ?: raw.substringAfter("hue:", "").toIntOrNull()?.takeIf { raw.startsWith("hue:") && it in 0..359 } ?: -1
    val choice = if (hue < 0) presets.keys.first() else if (raw in presets) raw else "hue:$hue"
    private val x = cos(hue * PI / 180)
    private val y = sin(hue * PI / 180)
    fun tone(light: Double, chroma: Double, fallback: Long): Long {
        if (hue < 0) return fallback
        fun cube(v: Double) = v * v * v
        fun byte(v: Double) = ((if (v <= 0.0031308) 12.92*v else 1.055*v.pow(1/2.4)-0.055) * 255).roundToLong()
        for (i in 24 downTo 0) {
            val c = chroma * i / 24
            val a = c*x
            val b = c*y
            val l = cube(light + 0.3963377774*a + 0.2158037573*b)
            val m = cube(light - 0.1055613458*a - 0.0638541728*b)
            val s = cube(light - 0.0894841775*a - 1.291485548*b)
            val r = 4.0767416621*l - 3.3077115913*m + 0.2309699292*s
            val g = -1.2684380046*l + 2.6097574011*m - 0.3413193965*s
            val blue = -0.0041960863*l - 0.7034186147*m + 1.707614701*s
            if (minOf(r,g,blue) >= 0 && maxOf(r,g,blue) <= 1)
                return (byte(r) shl 16) or (byte(g) shl 8) or byte(blue)
        }
        return fallback
    }
}
