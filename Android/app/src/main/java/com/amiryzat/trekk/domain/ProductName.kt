package com.amiryzat.trekk.domain

/** A shop listing's title cut down to what was bought. Ported from ProductName.swift; change both. */
object ProductName {
    private val salesWords = setOf("original", "official", "authentic", "genuine", "100%")
    private val salesPhrases = setOf("ready stock", "free gift", "free gifts", "free shipping", "hot sale")
    private val units = setOf("ml", "l", "g", "kg", "mg", "oz", "pcs", "gb", "tb")
    private val dangling = setOf("for", "with", "and", "&", "+", "-", "x", "/", "|")
    private val tags = Regex("""\[[^\]]*]|\([^)]*\)|【[^】]*】""")
    private val separator = Regex("""\||\s-\s|,\s""")
    // "5G" is a network, not a weight.
    private val size = Regex("""x\d+|\d+(\.\d+)?(ml|l|kg|mg|oz|pcs|gb|tb|mah|cm|mm)|\d{2,}g""")
    private val spaces = Regex("""\s+""")

    // Written only one way: abbreviations that would pass for words, and names with capitals of their own.
    private val spellings = listOf("EDP", "EDT", "EDC", "USB", "LED", "OLED", "AMOLED", "UHD", "UV", "PU", "ABS", "AC", "AI", "AHA", "BHA", "PHA", "PA", "TXA", "SE", "FE",
        "ASUS", "IKEA", "COSRX", "iPhone", "iPad", "iMac", "MacBook", "AirPods", "eSIM").associateBy { it.lowercase() }
    private val smallWords = setOf("of", "and", "the", "by", "at", "in", "on", "to", "for", "with", "or", "dan", "untuk")
    private val side = Regex("""[^-/]+""")

    private fun words(text: String) = text.split(spaces).filter { it.isNotEmpty() }

    /** Without tags, sizes and sales words, at most 5 words, in even capitals. Never adds a word. */
    fun short(title: String): String {
        var text = title.replace(tags, " ")
        separator.find(text)?.let { if (words(text.substring(0, it.range.first)).size > 1) text = text.substring(0, it.range.first) }
        val words = words(text)
        val kept = mutableListOf<String>()
        var index = 0
        while (index < words.size) {
            val word = words[index].lowercase()
            val next = words.getOrNull(index + 1)?.lowercase().orEmpty()
            if ("$word $next" in salesPhrases || word.toDoubleOrNull() != null && next in units) { index += 2; continue }
            if (word !in salesWords && !size.matches(word)) kept += words[index]
            index++
        }
        val result = kept.take(5).dropLastWhile { it.lowercase() in dangling }.joinToString(" ").trim(' ', ',', '-')
        return cased(result.ifEmpty { title.trim() })
    }

    /** "DUBAI CHEWY cookie" → "Dubai Chewy Cookie". Abbreviations, model numbers and words like "McDonald" stay. */
    private fun cased(name: String) = words(name).mapIndexed { index, word ->
        // Each side of a hyphen or slash is a word of its own: "T-SHIRT".
        word.replace(side) { casedPart(it.value, index == 0) }
    }.joinToString(" ")

    private fun casedPart(word: String, opens: Boolean): String {
        val key = word.lowercase().filter { it.isLetterOrDigit() }
        spellings[key]?.let { return word.lowercase().replace(key, it) }
        if (word.any { it.isDigit() } || word.any { it.isLowerCase() } && word.drop(1).any { it.isUpperCase() }) return word
        if (!opens && key in smallWords) return word.lowercase()
        if (key.length == 1) return if (key == "x") word else word.uppercase()
        // A short word without a vowel is an abbreviation: SPF, XL, TV.
        if (key.length <= 4 && key.all { it.code < 128 && it !in "aeiouy" }) return word.uppercase()
        val lower = word.lowercase()
        val first = lower.indexOfFirst { it.isLetter() }
        return if (first < 0) lower else lower.replaceRange(first, first + 1, lower[first].uppercase())
    }

    /** The on-device model's answer, only when it is 2 to 4 words of the title in their order, so it can't invent any. */
    fun accepted(answer: String, title: String): String? {
        fun key(word: String) = word.lowercase().filter { it.isLetterOrDigit() }
        var rest = words(title)
        val picked = mutableListOf<String>()
        for (word in words(answer).map(::key).filter { it.isNotEmpty() }) {
            val at = rest.indexOfFirst { key(it) == word }
            if (at < 0) return null
            picked += rest[at]
            rest = rest.drop(at + 1)
        }
        val name = short(picked.joinToString(" "))
        return name.takeIf { picked.size <= 4 && words(it).size >= 2 }
    }

    fun prompt(title: String) =
        "Name what was bought in 2 to 4 words: the brand and what the thing is. Copy words from the title, in their order. Leave out places, sizes and selling words. Answer with the name only.\nTitle: $title"
}
