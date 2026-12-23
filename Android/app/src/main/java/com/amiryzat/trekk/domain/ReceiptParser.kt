package com.amiryzat.trekk.domain

import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.format.DateTimeParseException
import java.time.format.ResolverStyle

/** Port of ReceiptParsing.swift; change both. Suggestions only: an ambiguous total stays empty for the user to enter. */
data class Receipt(val merchant: String?, val amountSen: Long?, val day: LocalDate?)

object ReceiptParser {
    private val total = Regex("""(?:RM\s*)?(\d[\d,]*\.\d{2})\s*$""", RegexOption.IGNORE_CASE)
    private val date = Regex("""\b(\d{1,2}[/\-]\d{1,2}[/\-]\d{4}|\d{4}-\d{2}-\d{2})\b""")
    private val formats = listOf("d/M/uuuu", "d-M-uuuu", "uuuu-MM-dd").map { DateTimeFormatter.ofPattern(it).withResolverStyle(ResolverStyle.STRICT) }
    private val notNames = listOf("receipt", "resit", "invoice", "tax", "tel", "www", "http")

    /** Null for a verification code, which is never kept. */
    fun read(text: String): Receipt? {
        if (NotificationFilter.isOtp(text)) return null
        val lines = text.lines().map { it.trim() }.filter { it.isNotEmpty() }
        val totals = lines.filter { line ->
            val lower = line.lowercase()
            ("total" in lower || "jumlah" in lower) && listOf("subtotal", "sub total", "tax", "cukai").none { it in lower }
        }.mapNotNull { total.find(it)?.groupValues?.get(1)?.let(Money::parse) }.toSet()
        val merchant = lines.take(5).firstOrNull { line -> line.any { it.isLetter() } && notNames.none { it in line.lowercase() } }
        val day = lines.firstNotNullOfOrNull { line -> date.find(line)?.value?.let { found ->
            formats.firstNotNullOfOrNull { try { LocalDate.parse(found, it) } catch (_: DateTimeParseException) { null } } } }
        return Receipt(merchant, totals.singleOrNull(), day)
    }
}
