package com.amiryzat.trekk.domain

import java.util.Locale
import java.util.concurrent.ConcurrentHashMap

// Port of SmartName.swift; change both.

/**
 * What Trekk calls a merchant or a person that a bank, Apple Pay or a file named: a known brand, a person's own names, else the same words in title case.
 * The name as it was detected is kept beside it ([TransactionExtra.detected]), so this can always be undone.
 */
object SmartName {
    /** Lists and reports ask for the same few hundred names again and again. */
    private val known = ConcurrentHashMap<String, String>()

    fun display(detected: String): String = known.getOrPut(detected) { make(detected) }

    /** Text as banks write it, which nobody types: only capitals, or with the kind of company. */
    fun looksDetected(text: String): Boolean {
        val words = CategoryRules.normalized(text).words()
        return words.size > 1 && (words.any { it in setOf("sdn", "bhd", "berhad") } || (text.any(Char::isUpperCase) && text.none(Char::isLowerCase)))
    }

    private fun make(detected: String): String {
        val text = cleaned(detected)
        val brand = CategoryRules.brand(text)
        val result = if (brand != null) listOf(brand.first, title(withoutCompany(brand.second, isBrand = true))).filter { it.isNotEmpty() }.joinToString(" ")
            else givenNames(text)?.let { title(it, isPerson = true) } ?: title(withoutCompany(text, isBrand = false))
        // Nothing left that says who it was: the name as it came.
        return if (result.any(Char::isLetter)) result else detected.trim()
    }

    /**
     * What a learned name belongs to. A shop's covers the ways banks write it, a person's needs the whole name with the father's:
     * two people called Amir Izzat stay two people. The iPhone makes the same record from it, so it must be the same text.
     */
    fun key(detected: String): String {
        val text = cleaned(detected)
        if (CategoryRules.brand(text) == null && isPerson(text)) {
            val words = plain(text).lowercase(Locale.ROOT).replace(sonOfA, "a/$1").replace(sonOfS, "$1/o").split(' ', '.').filter { it.isNotEmpty() }.toMutableList()
            if (words[0] in muhammad) words[0] = "muhammad"
            return "person " + words.joinToString(" ") { sameMarkers[it] ?: it }
        }
        val name = CategoryRules.normalized(plain(display(detected)))
        if (name.none { it.isLetter() || it.isNumber() }) return detected.trim()
        // Two companies, not two ways to write one.
        return listOfNotNull(name, CategoryRules.normalized(detected).words().find { it == "plt" || it == "llp" }).joinToString(" ")
    }
    private val sonOfA = Regex("""\ba\s*[/ ]\s*([lpk])\b""")
    private val sonOfS = Regex("""\b([sd])\s*/\s*o\b""")

    /** Only what the iPhone and Android spell alike: they fold ™, ½ or an emoji differently. */
    private fun plain(text: String) = buildString { for (char in text) if (char.code < 128 || char.isLetter()) append(char) else if (char.category != CharCategory.NON_SPACING_MARK) append(' ') }
    /** As in Swift: also ½ and the like. */
    private fun Char.isNumber() = category in setOf(CharCategory.DECIMAL_DIGIT_NUMBER, CharCategory.LETTER_NUMBER, CharCategory.OTHER_NUMBER)

    private fun String.words() = split(" ").filter { it.isNotEmpty() }
    private fun insensitive(pattern: String) = Regex(pattern, RegexOption.IGNORE_CASE)

    // MARK: Descriptors

    private val service = insensitive("""^(paypal|sq|google|ipay88|ipay|sp|stripe|revenue monster|billplz|toyyibpay|senangpay|molpay|razer|fiuu|eghl)\s*\*\s*""")

    /** Without the payment service in front, terminal and reference numbers, and the country at the end. */
    private fun cleaned(detected: String): String {
        var text = detected.split(Regex("""[\s\p{Z}]+""")).filter { it.isNotEmpty() }.joinToString(" ")
        text.replaceFirst(service, "").let { if (it.any(Char::isLetter)) text = it }
        var words = text.words().filter { !isCode(it) }
        if (words.size > 2 && words.last() in setOf("MY", "MYS")) words = words.dropLast(1)
        return if (words.any { it.any(Char::isLetter) }) words.joinToString(" ") else text
    }

    private fun isCode(word: String): Boolean {
        val bare = word.filter { it.isLetter() || it.isNumber() }
        val digits = bare.count { it.isNumber() }
        return (digits >= 5 && digits * 2 > bare.length) || (bare.length >= 6 && digits >= 3 && digits < bare.length && bare.none(Char::isLowerCase)) || (word.startsWith("#") && digits > 0)
    }

    private val malaysian = insensitive("""\(?\b(m|malaysia)\b\)?\s*(?=\(?(sdn|bhd|berhad)\b)""")
    private val kind = insensitive("""\(?\b(sdn|bhd|berhad|plt|llp)\b\)?\.?""")
    private val brandCompany = insensitive("""\(m\)|\b(malaysia|malaysian|holdings?|restaurants?|stores?|retail|trading|marketing|enterprise|company|co|group|the)\b\.?""")
    private val picture = Regex("""[^\p{ASCII}\p{P}]""")
    private val loose = ",-–—_/:;*|".toCharArray()

    /** "ABC (M) SDN BHD - TAPAH" → "ABC TAPAH": the branch behind the kind of company stays. */
    private fun withoutCompany(name: String, isBrand: Boolean): String {
        var text = name.replace(malaysian, " ").replace(kind, " ")
        if (isBrand) text = text.replace(brandCompany, " ")
        val words = text.words().filter { word -> word.any { it.isLetter() || it.isNumber() } || picture.containsMatchIn(word) || word == "&" || word == "@" }.toMutableList()
        // Punctuation that belonged to what was taken out.
        if (words.isNotEmpty()) { words[0] = words[0].trim(*loose); words[words.lastIndex] = words.last().trim(*loose) }
        return words.filter { it.isNotEmpty() }.joinToString(" ")
    }

    // MARK: People

    private val muhammad = setOf("muhammad", "mohammad", "mohammed", "mohamad", "mohamed", "muhamad", "muhammed", "muhamed", "mohamet", "mohd", "muhd", "mohmad", "md", "mhd", "muh")
    private val sameMarkers = mapOf("b" to "bin", "ibni" to "bin", "ibn" to "bin", "bt" to "binti", "bte" to "binti", "binte" to "binti", "bti" to "binti")
    private val businessWords = setOf(
        "sdn", "bhd", "berhad", "plt", "llp", "enterprise", "enterprises", "ent", "trading", "holdings", "services", "service", "resources", "company", "co",
        "studio", "house", "centre", "center", "shop", "store", "stores", "kedai", "restoran", "restaurant", "cafe", "warung", "gerai", "kitchen", "catering",
        "group", "global", "agency", "klinik", "clinic", "farmasi", "pharmacy", "bakery", "station", "stesen", "mart", "bank", "masjid", "surau", "sekolah",
        "jalan", "jln", "taman", "tmn", "kampung", "kg", "motor", "auto", "workshop", "bengkel", "management", "solutions", "construction", "hardware", "corner",
    )

    private fun isPerson(text: String): Boolean {
        val words = CategoryRules.normalized(text).words()
        if (words.size < 2 || text.any { it.isNumber() } || words.any { it in businessWords } || CategoryRules.categoryName(text) != null) return false
        return CategoryRules.looksLikePersonName(text) || words[0] in muhammad || father(text) != null
    }

    private val fullMarker = insensitive("""\s(bin|binti|binte|ibni|anak|a\s*[/ ]\s*[lpk]|[sd]\s*/\s*o)\.?\s""")
    private val shortMarker = insensitive("""\s(b|bt|bte|bti|bin|binti|binte)\.?(\s|$)""")

    /** Where the father's name starts, with its bin, binti, a/l and the like. The short forms are also words of places (Bt Caves), so they need a known first name. */
    private fun father(text: String): Int? {
        fullMarker.find(text)?.let { return it.range.first }
        val first = CategoryRules.normalized(text).words().firstOrNull().orEmpty()
        if (first !in muhammad && !CategoryRules.looksLikePersonName("$first x")) return null
        return shortMarker.find(text)?.range?.first
    }

    /** A person's own names, without the father's, and without Muhammad where at least two others remain. Null when it isn't clearly a person. */
    private fun givenNames(text: String): String? {
        if (!isPerson(text)) return null
        val own = father(text)?.let { text.substring(0, it) } ?: text
        val words = own.words()
        val first = words.firstOrNull() ?: return null
        return if (words.size > 2 && first.lowercase(Locale.ROOT).filter(Char::isLetter) in muhammad) words.drop(1).joinToString(" ") else own
    }

    // MARK: Capitals

    private val acronyms = setOf(
        "kfc", "aeon", "tnb", "tng", "kl", "klcc", "klia", "atm", "cimb", "rhb", "hsbc", "uob", "ocbc", "ptptn", "lhdn", "uitm", "uia", "ukm", "usm", "upm", "utm", "utp",
        "unimas", "epf", "ioi", "usj", "diy", "bbq", "tv", "it", "ev", "abc", "uk", "usa", "vip", "rfid", "ltat", "ikea", "oyo", "hq", "ii", "iii", "iv", "ss",
    )
    /** Short words without a vowel that aren't acronyms. */
    private val plainWords = setOf(
        "mr", "mrs", "ms", "dr", "st", "bt", "bkt", "jln", "kg", "kpg", "tmn", "sg", "lrg", "blk", "ltd", "ng", "sdn", "bhd", "tmng", "pkn", "sri", "shj", "hj", "hjh", "pvt", "rd", "ptg", "lg",
    )
    private val smallWords = setOf("of", "and", "the", "by", "at", "in", "for", "dan", "di")
    private val address = insensitive("""^www\.|\.(com|my|net|org|io|co)(/|$)""")
    private val inside = Regex("""\p{Ll}\p{Lu}""")
    private val ordinal = Regex("""\d+(st|nd|rd|th)""")

    private fun title(text: String, isPerson: Boolean = false): String {
        val isMixed = text.any(Char::isLowerCase) && text.any(Char::isUpperCase)
        return text.words().mapIndexed { index, word ->
            val lower = word.lowercase(Locale.ROOT)
            val upper = word.uppercase(Locale.ROOT)
            val bare = lower.filter { it.isLetter() || it.isNumber() }
            when {
                address.containsMatchIn(word) -> lower
                // Capitals inside a word, or a short word in capitals between others that aren't, are how it is written.
                isMixed && (inside.containsMatchIn(word) || (bare.length in 2..4 && word == upper && word.any(Char::isLetter))) -> word
                index > 0 && !isPerson && bare in smallWords -> lower
                !isPerson && bare in acronyms -> upper
                !isPerson && bare.any { it.isNumber() } -> if (ordinal.matches(bare)) lower else upper
                !isPerson && bare.length in 2..4 && bare.none { it in "aeiouy" || it.code > 127 } && bare !in plainWords -> upper
                else -> capitalised(lower)
            }
        }.joinToString(" ")
    }

    /** "AL-IKHSAN" → "Al-Ikhsan", "O'BRIEN" → "O'Brien", but "MA'ARUF" → "Ma'aruf". */
    private fun capitalised(lower: String): String {
        val result = StringBuilder()
        var letters = 0
        for (char in lower) {
            val quoted = result.isNotEmpty() && result.last() in "'’"
            result.append(if (char.isLetter() && (letters == 0 || (quoted && letters == 1))) char.uppercaseChar() else char)
            if (char.isLetter()) letters += 1 else if (char !in "'’") letters = 0
        }
        return result.toString()
    }
}

/** The user's own name for a merchant or a person. Its id comes from the key, so two phones that learn the same one make one record. [original] is the text it was learned from. */
data class LearnedName(override val id: String, val original: String, val name: String) : Record {
    companion object { fun id(detected: String) = stableId("name|" + SmartName.key(detected)) }
}

/** What the bank wrote, for everything that compares payments. The user can call a row anything. */
val Transaction.detectedName: String? get() = extra.detected ?: merchant

/** The shop it counts under in reports, as key and name: all branches of a chain are one, two people with the same short name are two. */
val Transaction.shop: Pair<String, String>? get() {
    val shown = merchant ?: return null
    val automatic = extra.detected?.takeIf { SmartName.display(it) == shown }
    return CategoryRules.merchantKey(automatic ?: shown)?.let { it to (CategoryRules.chain(shown) ?: shown) }
}
