package com.amiryzat.trekk.domain

import java.text.Normalizer
import java.time.LocalDateTime

/**
 * Port of SearchText.swift; change both. What someone typed into a search field. Every word has to be found, in any order and in any
 * detail, so "ryt haircut" finds what "haircut" and "ryt" have in common. Capitals, accents, apostrophes, dashes and commas make no
 * difference.
 */
class SearchText(typed: String) {
    /** [isDate]: the day or year beside a month. "25 dec" isn't about RM125. */
    private class Word(val text: String, var isDate: Boolean = false)
    private val words: List<Word>

    init {
        val raw = fold(typed).split(spaces).filter { it.isNotEmpty() }
        words = raw.map { word -> word.trim { !it.isLetterOrDigit() } }.filter { it.isNotEmpty() }.ifEmpty { raw }.map { Word(it) } // only signs, such as "&"
        for (order in listOf(words, words.reversed())) {
            var beside = false
            for (word in order) {
                val number = number(word.text)
                if (beside && number != null && (number in 1..31 || number in 2000..2099)) word.isDate = true
                beside = word.isDate || index(word.text, months) != null
            }
        }
    }

    val isEmpty get() = words.isEmpty()

    /** [folded] went through [fold]. [date] is only asked for when a word could be about it. */
    fun findsFolded(folded: String, date: (() -> LocalDateTime)? = null): Boolean {
        val known by lazy(LazyThreadSafetyMode.NONE) { date!!() }
        return words.all { (!it.isDate && it.text in folded) || (date != null && (it.isDate || canBeDate(it.text)) && isPart(it.text, known)) }
    }

    fun finds(name: String) = findsFolded(fold(name))

    companion object {
        private val spaces = Regex("\\s+")
        private val marks = Regex("\\p{Mn}+")
        private val months = listOf("january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december")
        private val weekdays = listOf("monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday")

        fun fold(text: String): String {
            val plain = if (text.all { it.code < 128 }) text else Normalizer.normalize(text, Normalizer.Form.NFKD).replace(marks, "")
            return buildString(plain.length) {
                for (letter in plain.lowercase()) when (letter) {
                    '\'', '’', '‘', '`' -> {}
                    '-', '–', '—' -> append(' ')
                    else -> append(letter)
                }
            }
        }

        private fun number(word: String) = if (word.all { it in '0'..'9' }) word.toIntOrNull() else null

        /** The whole name or its first three letters, from 1. */
        private fun index(word: String, names: List<String>) = names.indexOfFirst { it == word || it.take(3) == word }.takeIf { it >= 0 }?.plus(1)

        private fun canBeDate(word: String) = '/' in word || ':' in word || word == "am" || word == "pm" || index(word, months) != null || index(word, weekdays) != null

        /** "dec", "friday", "25", "2026", "25/12", "25/12/2026", "2:11", "14:11" or "pm". */
        private fun isPart(word: String, date: LocalDateTime): Boolean {
            number(word)?.let { return it == date.dayOfMonth || it == date.year }
            if (word == "am" || word == "pm") return (word == "pm") == (date.hour >= 12)
            for (sign in listOf('/', ':')) if (sign in word) {
                val numbers = word.split(sign).map(::number)
                if (numbers.size < 2 || numbers[0] == null || numbers[1] == null) return false
                if (sign == ':') return numbers.size == 2 && numbers[1] == date.minute && (numbers[0] == date.hour || numbers[0] == (date.hour + 11) % 12 + 1)
                return numbers[0] == date.dayOfMonth && numbers[1] == date.monthValue && (numbers.size == 2 || numbers.size == 3 && (numbers[2] == date.year || numbers[2] == date.year % 100))
            }
            return index(word, months) == date.monthValue || index(word, weekdays) == date.dayOfWeek.value
        }
    }
}
