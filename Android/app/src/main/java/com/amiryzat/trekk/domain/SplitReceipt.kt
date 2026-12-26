package com.amiryzat.trekk.domain

import java.time.LocalDateTime

/** In-memory review only. Keep in step with SplitReceipt.swift. */
data class SplitReceipt(
    val merchant: String, val date: LocalDateTime?, val receipt: String, val reference: String,
    val totalSen: Long?, val subtotalSen: Long?, val items: List<Item>, val changes: List<Change>,
    val warnings: List<String>, val foreign: Boolean
) {
    data class Item(val name: String, val quantity: Int, val unitSen: Long, val discountSen: Long = 0) {
        val amountSen get() = quantity * unitSen - discountSen
    }
    data class Change(val name: String, val amountSen: Long, val included: Boolean)
    val sum get() = items.sumOf { it.amountSen } + changes.sumOf { if (it.included) 0L else it.amountSen }
    val reconciled get() = items.isNotEmpty() && sum == totalSen && !foreign

    companion object {
        fun joined(pages: List<String>): Pair<String, Int> {
            val rows = mutableListOf<String>()
            var skipped = 0
            for (page in pages) {
                val lines = page.lines().filter { it.isNotEmpty() }
                val n = (minOf(rows.size, lines.size) downTo 1).firstOrNull { rows.takeLast(it) == lines.take(it) } ?: 0
                rows += lines.drop(n)
                skipped += n
            }
            return rows.joinToString("\n") to skipped
        }

        private val exclude = Regex("""\b(?:cash|tunai|change|baki|visa|mastercard|payment|bayaran|paid|tendered|duitnow|balance|debit|credit|kad|points?|mata|ref|reference|member id|card|auth|receipt|resit|invoice|tel|phone|order no|saving[s]?)\b|\d{1,4}[/\-]\d{1,2}[/\-]\d{2,4}|\d:\d{2}|\d{12,16}\s*$""")
        private val voucher = Regex("""\b(?:cashback|rebate|rebat|voucher|baucar|cash back)\b""")
        private val sub = Regex("""^(?:sub[ -]?total|jumlah kecil|gross total|net subtotal)\b""")
        private val taxes = Regex("""\b(?:s\.?s\.?t|g\.?s\.?t|tax|cukai)\b""")
        private val off = Regex("""\b(?:discount|disc|diskaun|less|promo discount)\b""")
        private val fees = Regex("""\b(?:service charge|svc chg|caj perkhidmatan|rounding|round off|pembundaran|pelarasan|packaging|bungkus fee|packing fee|delivery|penghantaran|tip[s]?|fee|surcharge)\b""")
        private val totals = Regex("""^(?:(?:grand|net[t]?|final|bill)\s*)?total\b|^(?:jumlah|amount due|amount payable|payable)\b""")
        private val price = Regex("""(\d[\d,]*\.\d\d)\s*[\-)]?\s*(?:[A-Z]{1,2}|\*)?$""")
        private val negative = Regex("""(?:[-(]\s*\d[\d,]*\.\d\d|\d\.\d\d\s*[-)])""")
        private val unit = Regex("""(\d[\d,]*\.\d\d)$""")
        private val times = Regex("""(\d{1,3})\s*[xX@*]$""")
        private val spaces = Regex("""\s+""")
        private val rm = Regex("""(?i)\b(?:MYR|RM)\s*(?=-?\d)""")
        private val decimal = Regex("""\s*\.\s*(?=\d{2}\b)""")

        fun read(raw: String): SplitReceipt? {
            if (raw.toByteArray().size > 200_000 || NotificationFilter.isOtp(raw)) return null
            val rows = raw.lines().filter { it.isNotBlank() }.map {
                it.take(512).trim().replace(spaces, " ").replace('−', '-').replace('×', 'x').replace(rm, "").replace(decimal, ".")
            }
            val info = ReceiptParser.read(rows.take(12).joinToString("\n")) ?: return null
            val time = Regex("""(?i)\b([01]?\d|2[0-3]):([0-5]\d)(?::[0-5]\d)?\s*(am|pm)?\b""").find(raw)?.groupValues
            val hour = time?.get(1)?.toIntOrNull() ?: 0
            val date = info.day?.atTime(when (time?.get(3)?.lowercase()) { "pm" -> hour % 12 + 12; "am" -> hour % 12; else -> hour }, time?.get(2)?.toIntOrNull() ?: 0)
            val branch = rows.take(8).firstOrNull { it.contains(Regex("""(?i)^(?:outlet|branch|cawangan)\b""")) }
            val method = Regex("""(?i)\b(?:visa|mastercard|debit card|credit card|duitnow|cash|tunai|tng ewallet)\b""").find(raw)?.value
            val number = Regex("""(?i)\b(?:receipt|resit|invoice)\s*(?:no\.?|#|number)\s*[:#]?\s*([\w\-]{1,24})""").find(raw)?.value
            val address = rows.take(8).firstOrNull { it.contains(Regex("""(?i)\b(?:jalan|jln|lorong|taman|persiaran)\b""")) }
            val foreign = raw.contains(Regex("""(?i)\b(?:usd|sgd|idr|eur|thb|gbp|hkd|aud|jpy|cny|inr)\b|[$€£¥]"""))
            val warnings = mutableListOf<String>()
            if (foreign) warnings += "Only MYR is supported. Check the currency before continuing."
            val candidates = mutableSetOf<Long>()
            val finals = mutableSetOf<Long>()
            val items = mutableListOf<Item>()
            val changes = mutableListOf<Change>()
            var subtotalSen: Long? = null
            var ended = false
            var pending = emptyList<String>()
            val seen = mutableSetOf<String>()
            for ((index, line) in rows.withIndex()) {
                val warning = "Check line " + (index + 1)
                val lower = line.lowercase()
                if (lower.contains(voucher) && !lower.contains(off)) {
                    warnings += "$warning · excluded voucher or rebate"
                    continue
                }
                if (lower.contains(exclude)) continue
                val subtotal = lower.contains(sub)
                val tax = lower.contains(taxes)
                val discount = lower.contains(off)
                val fee = lower.contains(fees)
                val total = lower.contains(totals)
                val match = price.find(line)
                val value = match?.groupValues?.get(1)?.let(Money::parseBalance)
                if (value == null) {
                    if (lower.contains(Regex("""\b(?:free|percuma)$""")) && !ended) {
                        items += Item(line, 1, 0)
                    } else if (line.contains(Regex("""\d{2,}$|%$""")) || subtotal || total || fee || tax || discount) {
                        warnings += "$warning · missing price or decimal"
                    } else if (!ended && !lower.contains(Regex("""\b(?:qty|kuantiti|harga|description|seunit|unit price)\b"""))) pending = listOf(line)
                    continue
                }
                val label = line.take(match.range.first).trim(' ', ':', '-', '+', '(')
                val minus = line.contains(negative)
                if (tax || fee || discount || minus) {
                    val amount = if (discount || minus) -value else value
                    if (discount && lower.contains(Regex("""\b(?:item|produk)\b""")) && !ended && items.isNotEmpty() && items.last().amountSen >= value) {
                        items[items.lastIndex] = items.last().copy(discountSen = items.last().discountSen + value)
                    } else {
                        val included = tax && lower.contains(Regex("""\b(?:incl|included|inclusive|termasuk)\b""")) && !lower.contains("not incl")
                        changes += Change(label.ifBlank { "Discount" }, amount, included)
                        if (minus && !discount && !fee) warnings += "$warning · check adjustment"
                    }
                    pending = emptyList()
                } else if (subtotal) {
                    subtotalSen = value
                    ended = true
                } else if (total) {
                    if (lower.contains(Regex("""\b(?:qty|kuantiti|items?)\b"""))) continue
                    if (lower.contains(Regex("grand|payable|due|final|akhir"))) finals += value else candidates += value
                    ended = true
                } else if (!ended) {
                    if (!seen.add(line)) warnings += "$warning · repeated item"
                    val item = ReceiptParser.items(pending + line).lastOrNull()
                    pending = emptyList()
                    if (item == null || item.amountSen < 0) {
                        val qty = times.find(label)?.groupValues?.get(1)?.toIntOrNull()
                        if (qty != null && qty > 1 && items.isNotEmpty() && value * qty == items.last().amountSen && items.last().quantity == 1) {
                            items[items.lastIndex] = items.last().copy(quantity = qty, unitSen = value)
                        } else warnings += "$warning · missing item name"
                        continue
                    }
                    var quantity = item.quantity ?: 1
                    val each = unit.find(label)?.value?.let(Money::parseBalance)
                    if (each != null && each * quantity != value && !lower.contains(Regex("""\bkg\b"""))) warnings += "$warning · check unit price and quantity"
                    if (item.amountSen % quantity != 0L) {
                        warnings += "$warning · indivisible line total, kept as one"
                        quantity = 1
                    }
                    items += Item(item.name, quantity, item.amountSen / quantity)
                }
            }
            val total = finals.ifEmpty { candidates }.singleOrNull()
            if (total == null) warnings += "Missing or conflicting totals. Enter the payable amount."
            val net = items.sumOf { it.amountSen }
            if (subtotalSen != null && subtotalSen != net && subtotalSen != items.sumOf { it.quantity * it.unitSen }) warnings += "Printed subtotal differs from items."
            val sum = net + changes.sumOf { if (it.included) 0L else it.amountSen }
            if (total != null && sum != total) warnings += "Items and charges differ from the total by " + Money.format(kotlin.math.abs(sum - total)) + ". Check included taxes and missing lines."
            return SplitReceipt(info.merchant.orEmpty(), date, listOfNotNull(branch, method).joinToString(" · "),
                listOfNotNull(number, address).joinToString(" · "), total, subtotalSen, items, changes, warnings, foreign)
        }
    }
}

object OrderSuggestions {
    private val aliases = mapOf("ais" to "iced", "ice" to "iced", "panas" to "hot", "satu" to "1", "one" to "1",
        "dua" to "2", "two" to "2", "tiga" to "3", "three" to "3", "empat" to "4", "four" to "4")
    private fun words(value: String) = value.lowercase().split(Regex("""[^\p{L}\p{N}]+""")).filter { it.isNotEmpty() }.map { aliases[it] ?: it }.toSet()

    fun propose(text: String, people: List<String>, items: List<String>, quantities: List<Int>): List<List<Int>> {
        val result = List(items.size) { MutableList(people.size) { 0 } }
        if (items.size != quantities.size) return result
        val tokens = items.map { name -> words(name).filter { it.length > 1 && it.toIntOrNull() == null } }
        for (sentence in text.lowercase().split('.', ';', '\n')) {
            val all = words(sentence)
            val shared = all.any { it in setOf("shared", "share", "kongsi", "kongsikan") }
            val who = people.indices.filter { i ->
                val name = words(people[i])
                shared && all.any { it in setOf("everyone", "semua", "all") } ||
                    name.isNotEmpty() && all.containsAll(name) || i == 0 && all.any { it in setOf("aku", "saya", "me", "i") }
            }
            if (who.size != 1 && !(shared && who.distinctBy { people[it].lowercase() }.size == who.size)) continue
            for (phrase in sentence.split(Regex("""\b(?:and|dan|dengan)\b|,"""))) {
                val keys = words(phrase)
                val scores = tokens.map { it.intersect(keys).size }
                val best = scores.maxOrNull() ?: continue
                if (best == 0 || scores.indexOf(best) != scores.lastIndexOf(best)) continue
                val count = keys.mapNotNull { it.toIntOrNull() }.filter { it in 1..999 }
                if (count.size > 1) continue
                for (p in who) result[scores.indexOf(best)][p] += count.firstOrNull() ?: 1
            }
        }
        return checked(result, quantities)
    }

    private fun checked(rows: List<List<Int>>, quantities: List<Int>) = rows.mapIndexed { i, row ->
        if (row.sum() == quantities[i] || quantities[i] == 1 && row.maxOrNull() == 1) row else List(row.size) { 0 }
    }

    /** AI can only propose existing indices and small counts. Names and prices are never taken from its output. */
    fun fromModel(reply: String, people: List<String>, quantities: List<Int>): List<List<Int>>? {
        val result = List(quantities.size) { MutableList(people.size) { 0 } }
        if (reply.isBlank() || reply.length > 4096 || people.map { it.lowercase() }.toSet().size != people.size) return null
        for (line in reply.trim().lines()) {
            val triple = Regex("""\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})\s*""").matchEntire(line) ?: return null
            val (item, person, count) = triple.groupValues.drop(1).map { it.toInt() }
            if (item !in result.indices || person !in people.indices || count < 1 || result[item][person] != 0) return null
            result[item][person] = count
        }
        return checked(result, quantities).takeIf { rows -> rows.any { it.sum() > 0 } }
    }
}
