package com.amiryzat.trekk.domain

import java.time.DateTimeException
import java.time.Instant
import java.time.LocalDate
import kotlin.math.abs

/** What a sentence said. Null is "not said" or "not sure". */
data class QuickDraft(val type: TransactionType? = null, val amountSen: Long? = null, val at: Long? = null, val accountId: String? = null,
    val destinationId: String? = null, val categoryId: String? = null, val merchant: String? = null, val note: String? = null) : java.io.Serializable

/**
 * Port of QuickEntry.swift; change both. Reads a typed sentence such as "lunch 15 at mamak" or "transfer 50 to tng". English and
 * everyday Malay, on the phone, no model. Suggestions only: whatever it isn't sure of stays null and the user fills it in.
 */
object QuickEntry {
    /** [suggest]: the category for a merchant, from the user's history and [CategoryRules]. */
    fun read(sentence: String, now: Long, accounts: List<Account>, categories: List<Category>, suggest: (String) -> String? = { null }): QuickDraft {
        val text = Text(" " + sentence.replace("@", " at ") + " ")
        var at = date(text, now)
        // Before the amount, or "8 am" would be one.
        val time = time(text)
        text.take(pukul) { true }
        val amount = amount(text)
        if (at == null) at = weekday(text, now)
        if (time != null) at = moment(at ?: now).with(java.time.LocalTime.of(time.first, time.second)).toInstant().toEpochMilli()
        text.take(topup, " topup ") { true }

        val words = text.value.split(spaces).map { it.trim { c -> c in ".,;:!?\"()-" } }.filter { it.isNotEmpty() }.toMutableList()
        fun has(list: Set<String>) = words.any { plain(it) in list }
        fun drop(list: Set<String>) = words.removeAll { plain(it) in list }

        val paying = has(setOf("paid", "pay", "bayar", "beli", "bought", "buy", "spent"))
        var type = if (has(setOf("refund", "refunded"))) TransactionType.REFUND else if (!paying && has(incomeWords)) TransactionType.INCOME else null
        val moving = type == null && !paying && has(moveWords)
        val reloading = type == null && !paying && has(reloadWords)
        drop(moveWords + setOf("refund", "refunded", "received", "receive", "terima", "dapat"))

        var account: String? = null
        var destination: String? = null
        if (moving || reloading) {
            destination = accountAfter(toward, words, accounts)
            account = accountAfter(source, words, accounts)
            if (destination != null && account == null) account = onlyAccount(words, accounts) else if (destination == null) destination = onlyAccount(words, accounts)
            // "transfer 50 to ali" pays somebody else, so whether it is a transfer is left to the user.
            if (destination != null || (moving && !has(toward))) type = TransactionType.TRANSFER
            if (account == destination) account = null
            if (type == TransactionType.TRANSFER) drop(reloadWords)
        } else account = accountAfter(if (type == null) source else source + toward, words, accounts) ?: onlyAccount(words, accounts)
        val transfer = type == TransactionType.TRANSFER

        val split = words.indexOfFirst { plain(it) in place || plain(it) in origin || plain(it) in toward }
        val before = trimmed(if (split < 0) words else words.take(split))
        var after = if (split < 0) emptyList() else words.drop(split + 1)
        var reason = emptyList<String>()
        after.indexOfFirst { plain(it) == "for" || plain(it) == "untuk" }.takeIf { it >= 0 }?.let { reason = trimmed(after.drop(it)); after = after.take(it) }
        after = trimmed(after)
        var shop = emptyList<String>()
        var note = before
        when {
            transfer -> note = before + after
            after.isEmpty() -> if (!before.all(::isPlain)) { shop = before; note = emptyList() }
            before.isNotEmpty() && (CategoryRules.chain(before.joinToString(" ")) != null || (plain(words[split]) in toward && !before.all(::isPlain))) -> {
                shop = before // "grab to klcc"
                note = listOf(words[split]) + after
            }
            else -> shop = after
        }
        val merchant = shop.takeIf { it.isNotEmpty() }?.let { shopName(it.joinToString(" ")) }
        val said = (note + reason).joinToString(" ")
        val income = type == TransactionType.INCOME
        val other = CategoryRules.categoryKey(CategoryRules.other)
        val usual = if (transfer) null else merchant?.let(suggest)
        // What the user said it was ("dinner") tells more than a guess from the shop's name.
        val category = if (transfer) null else category(said, income, categories)
            ?: usual?.takeIf { id -> categories.none { it.id == id && CategoryRules.categoryKey(it.name) == other } }
            ?: category(merchant.orEmpty(), income, categories) ?: usual
        return QuickDraft(type, amount, at, account, destination, category, merchant, said.takeIf { it.isNotEmpty() }?.let(::capitalized))
    }

    /**
     * Keeps a form field in step with the sentence while it is typed. A value the user changed by hand stays until the sentence
     * says something new; one the sentence no longer says goes back to [empty].
     */
    fun <T> follow(now: T, new: T?, old: T?, empty: T): T = if (new == old) now else new ?: if (now == old) empty else now

    // MARK: Words

    private val spaces = Regex("\\s+")
    private val toward = setOf("to", "ke", "kepada", "into", "masuk")
    private val source = setOf("from", "dari", "with", "using", "guna", "pakai", "via")
    private val place = setOf("at", "di", "dekat", "dkt", "kat")
    private val origin = setOf("from", "dari", "daripada")
    private val moveWords = setOf("transfer", "transferred", "trf", "pindah", "pindahkan")
    private val reloadWords = setOf("topup", "reload")
    private val incomeWords = setOf("gaji", "salary", "bonus", "elaun", "allowance", "dividend", "dividen", "cashback", "income", "received", "receive", "terima", "dapat")
    /** Dropped at either end of a name or note. */
    private val fillers = setOf("on", "for", "untuk", "the", "a", "an", "and", "with", "by", "to", "ke", "into", "from", "dari", "at", "di", "kat", "using",
        "guna", "pakai", "via", "my", "i", "rm", "paid", "pay", "bayar", "beli", "bought", "buy", "spent")

    /** Everyday words for what was bought, not names of shops. */
    private val things = listOf(
        "Food" to setOf("breakfast", "lunch", "dinner", "supper", "brunch", "snack", "snacks", "sarapan", "makan", "makanan", "minum", "minuman", "tengahari", "food",
            "drink", "drinks", "coffee", "kopi", "teh", "tea", "tarik", "nasi", "lemak", "goreng", "mee", "roti", "canai", "ayam", "kuih", "ais"),
        "Groceries" to setOf("groceries", "grocery", "sayur", "telur", "beras", "dapur"),
        "Transport" to setOf("petrol", "minyak", "fuel", "parking", "parkir", "toll", "tol", "taxi", "teksi", "bus", "bas", "train", "tren", "lrt", "mrt"),
        "Home" to setOf("rent", "sewa", "furniture", "perabot", "laundry", "dobi"),
        "Bills" to setOf("bill", "bills", "bil", "electricity", "elektrik", "letrik", "water", "internet", "wifi", "rent", "sewa", "topup", "reload", "prepaid"),
        "Shopping" to setOf("clothes", "shirt", "baju", "seluar", "shoes", "kasut", "tudung", "bag", "beg"),
        "Entertainment" to setOf("movie", "movies", "wayang", "game", "games"),
        "Health" to setOf("medicine", "ubat", "doctor", "doktor", "dentist"),
        "Personal Care" to setOf("haircut", "rambut", "salon", "barber", "spa", "massage", "urut", "skincare", "makeup"),
        "Gifts & Donations" to setOf("gift", "gifts", "hadiah", "donation", "derma", "sedekah"),
        "Travel" to setOf("hotel", "flight", "flights"),
        "Education" to setOf("book", "books", "buku", "tuition", "yuran"),
    )

    private fun plain(word: String) = CategoryRules.normalized(word)
    private fun isPlain(word: String) = plain(word).let { w -> w.all(Char::isDigit) || w in setOf("pagi", "petang", "malam", "duit") || w in incomeWords || things.any { w in it.second } }
    private fun trimmed(words: List<String>) = words.dropWhile { plain(it) in fillers }.dropLastWhile { plain(it) in fillers }
    private fun capitalized(text: String) = text.replaceFirstChar(Char::uppercase)

    /** "kfc" is "KFC", "mamak" is "Mamak". A branch the user typed stays. */
    private fun shopName(name: String) = CategoryRules.chain(name)?.takeIf { plain(it) == plain(name) } ?: capitalized(name)

    /** The user's own category said by name, then everyday words, then the shop list. */
    private fun category(text: String, income: Boolean, categories: List<Category>): String? {
        if (text.isEmpty()) return null
        fun named(name: String) = categories.filter { CategoryRules.categoryKey(it.name) == CategoryRules.categoryKey(name) }.minWithOrNull(CategoryRules.preferred)?.id
        val phrase = " ${plain(text)} "
        categories.filter { " ${plain(it.name)} " in phrase }.maxByOrNull { it.name.length }?.let { return it.id }
        if (income) return named("Salary") ?: named("Income") ?: named("Gaji")
        val words = phrase.trim().split(" ").toSet()
        // The first one the user has: rent goes to Bills when there is no Home.
        return things.firstNotNullOfOrNull { (name, list) -> if (list.any { it in words }) named(name) else null } ?: CategoryRules.categoryName(text)?.let(::named)
    }

    // MARK: Accounts

    private val banks = mapOf(
        Provider.MAYBANK to setOf("maybank", "maybank2u", "mae", "mbb"), Provider.GXBANK to setOf("gxbank", "gx bank", "gx"), Provider.RYT to setOf("ryt bank", "rytbank", "ryt"),
        Provider.TNG to setOf("touch n go", "touchngo", "tng ewallet", "tng"), Provider.BANK_ISLAM to setOf("bank islam", "bankislam", "bimb"),
        Provider.AEON to setOf("aeon bank"), Provider.CASH to setOf("cash", "tunai"), Provider.CREDIT_CARD to setOf("credit card", "kad kredit"),
    )

    /** Where the longest account or bank name is said, and which account it is. No id when it could be several. */
    private fun findAccount(words: List<String>, all: List<Account>, start: Int? = null): Pair<IntRange, String?>? {
        // PayLater accounts only change through Bills & Debt.
        val accounts = all.filter { it.provider != Provider.PAYLATER }
        for (length in minOf(6, words.size) downTo 1) for (from in 0..words.size - length) {
            if (start != null && start != from) continue
            val phrase = plain(words.subList(from, from + length).joinToString(" "))
            // An account called "Grab" in "grab 12.50" is the shop, unless "with" or "from" comes before it.
            val named = if (start == null && CategoryRules.chain(phrase) != null) emptyList() else accounts.filter { plain(it.name) == phrase }
            val found = named.ifEmpty { accounts.filter { phrase in banks[it.provider].orEmpty() } }
            if (found.isNotEmpty()) return (from until from + length) to found.singleOrNull()?.id
        }
        return null
    }

    private fun MutableList<String>.cut(range: IntRange) = subList(range.first, range.last + 1).clear()

    /** The account right after one of these words ("to tng"), taken out of the sentence with the word. */
    private fun accountAfter(list: Set<String>, words: MutableList<String>, accounts: List<Account>): String? {
        for (i in words.indices) if (plain(words[i]) in list) {
            val (range, id) = findAccount(words, accounts, i + 1) ?: continue
            if (id != null) { words.cut(i..range.last); return id }
        }
        return null
    }

    /** The one account in the sentence. Two of them say nothing about which is meant, and "paid 50 to maybank" isn't from there. */
    private fun onlyAccount(words: MutableList<String>, accounts: List<Account>): String? {
        val (range, id) = findAccount(words, accounts) ?: return null
        if (id == null || (range.first > 0 && plain(words[range.first - 1]) in toward)) return null
        val rest = words.toMutableList().apply { cut(range) }
        findAccount(rest, accounts)?.let { if (it.second != id) return null }
        words.cut(range)
        return id
    }

    // MARK: Amount and date

    /** The sentence, with parts taken out as they are understood. Groups that matched nothing are "". */
    private class Text(var value: String) {
        fun <T : Any> take(pattern: Regex, replacement: String = " ", read: (List<String>) -> T?): T? {
            for (match in pattern.findAll(value)) {
                val found = read(match.groupValues) ?: continue
                value = value.replaceRange(match.range, replacement)
                return found
            }
            return null
        }
    }
    private fun pattern(text: String) = Regex(text, RegexOption.IGNORE_CASE)

    private val pukul = pattern("""\bpukul \d{1,2}(?:[:.]\d{2})?\b(?: (?:pagi|petang|malam))?""")
    private val topup = pattern("""\b(?:top[ -]up|tambah nilai)\b""")
    private val number = pattern("""(?<![\w.,/:-])(?!7 eleven|99 speed ?mart)(rm\s*)?(\d+(?:,\d{3})*(?:\.\d{1,2})?)(?:\s*(rm|ringgit|sen|cents?)\b)?(?![\w%/:]|[.,-]\w)""")

    /**
     * One number, or the only one marked RM. Two numbers could be a price and a quantity, so neither is taken. Numbers inside a
     * word, "10%", "2x" and "1,2" aren't amounts, and neither are those in "7 eleven" and "99 speedmart".
     */
    private fun amount(text: Text): Long? {
        val found = mutableListOf<List<String>>()
        val all = Text(text.value)
        while (true) found += all.take(number) { it } ?: break
        val marked = found.filter { it[1].isNotEmpty() || it[3].isNotEmpty() }
        val one = marked.singleOrNull() ?: found.singleOrNull()?.takeIf { marked.isEmpty() } ?: return null
        val isSen = one[1].isEmpty() && one[3].lowercase() in setOf("sen", "cent", "cents")
        val sen = Money.parse(if (isSen) "0." + one[2].padStart(2, '0') else one[2]) ?: return null
        text.take(number) { if (it == one) true else null }
        return sen
    }

    private fun moment(ms: Long) = Instant.ofEpochMilli(ms).atZone(Ledger.zone)

    private val daysAgo = pattern("""\b(\d{1,2}) (?:days? ago|hari (?:lepas|lalu))\b""")
    private val yesterday = pattern("""\b(?:(?:malam )?semalam|smlm|malam tadi|last night|yesterday|ytd)\b""")
    private val today = pattern("""\b(?:today|hari ini|harini|tadi)\b""")
    private val tomorrow = pattern("""\b(?:tomorrow|esok)\b""")
    private val slashes = pattern("""(?<![\w/.])(?:on )?(\d{1,2})/(\d{1,2})(?:/(\d{4}|\d{2}))?(?![\w/])""")
    private val named = pattern("""(?<![\w.,/])(?<!rm )(?:on )?(\d{1,2})(?:st|nd|rd|th|hb)? (jan(?:uary|uari)?|feb(?:ruary|ruari)?|mar(?:ch)?|mac|apr(?:il)?|may|mei|june?|jun|july?|julai|aug(?:ust)?|ogos|sept?(?:ember)?|oct(?:ober)?|okt(?:ober)?|nov(?:ember)?|dec(?:ember)?|dis(?:ember)?)(?: (20[23]\d))?\b""")
    private val months = mapOf("jan" to 1, "feb" to 2, "mar" to 3, "mac" to 3, "apr" to 4, "may" to 5, "mei" to 5, "jun" to 6, "jul" to 7, "aug" to 8, "ogo" to 8,
        "sep" to 9, "oct" to 10, "okt" to 10, "nov" to 11, "dec" to 12, "dis" to 12)

    /** A day, at the present time of day. */
    private fun date(text: Text, now: Long): Long? {
        val here = moment(now)
        text.take(daysAgo) { it[1].toLong() }?.let { return here.minusDays(it).toInstant().toEpochMilli() }
        text.take(yesterday) { true }?.let { return here.minusDays(1).toInstant().toEpochMilli() }
        text.take(today) { true }?.let { return now }
        text.take(tomorrow) { true }?.let { return here.plusDays(1).toInstant().toEpochMilli() }
        val day = text.take(slashes) { day(it[1], it[2].toInt(), it[3], here.toLocalDate()) }
            ?: text.take(named) { day(it[1], months.getValue(it[2].lowercase().take(3)), it[3], here.toLocalDate()) }
        return day?.let { here.with(it).toInstant().toEpochMilli() }
    }

    /** Without a year, the one nearest to today: "28/12" typed in January was last month. */
    private fun day(day: String, month: Int, year: String, today: LocalDate): LocalDate? =
        (year.toIntOrNull()?.let { listOf(if (it < 100) it + 2000 else it) } ?: listOf(today.year - 1, today.year, today.year + 1))
            .mapNotNull { try { LocalDate.of(it, month, day.toInt()) } catch (_: DateTimeException) { null } }
            .minByOrNull { abs(it.toEpochDay() - today.toEpochDay()) }

    private val weekdays = listOf("monday", "isnin", "tuesday", "selasa", "wednesday", "rabu", "thursday", "khamis", "friday", "jumaat", "saturday", "sabtu", "sunday", "ahad")
    private val marked = pattern("""\b(on |last |hari )(${weekdays.joinToString("|")})\b(?: (?:lepas|lalu))?""")
    private val final = pattern("""\b()(${weekdays.joinToString("|")})(?: (?:lepas|lalu))?\s*$""")

    /** "last friday", "hari isnin", or a day at the end of the sentence. The latest one that has been. */
    private fun weekday(text: Text, now: Long): Long? {
        val found = text.take(marked) { it } ?: text.take(final) { it } ?: return null
        val back = Math.floorMod(moment(now).dayOfWeek.value - 1 - weekdays.indexOf(found[2].lowercase()) / 2, 7)
        return moment(now).minusDays(if (back == 0 && found[1].lowercase() == "last ") 7 else back.toLong()).toInstant().toEpochMilli()
    }

    private val twelve = pattern("""(?<![\w.,/])(?:at )?(\d{1,2})(?:[:.]([0-5]\d))? ?([ap])m\b""")
    private val twentyFour = pattern("""(?<![\w.,/:])(?:at )?([01]?\d|2[0-3]):([0-5]\d)(?![\w:])""")
    private fun time(text: Text): Pair<Int, Int>? = text.take(twelve) {
        val hour = it[1].toInt()
        if (hour in 1..12) (hour % 12 + if (it[3].lowercase() == "p") 12 else 0) to (it[2].toIntOrNull() ?: 0) else null
    } ?: text.take(twentyFour) { it[1].toInt() to it[2].toInt() }
}
