package com.amiryzat.trekk.domain

/** What the on-device model made of an alert no parser knows. Only ever a suggestion for the user to confirm. */
data class AiRead(val type: TransactionType, val amountSen: Long, val who: String?)

/**
 * The questions for the on-device model, and the checks on its answers. Plain code has the last word: an answer
 * that names a category the user doesn't have, or a figure that isn't in the text, counts as no answer.
 */
object AiReading {
    /** The reason shown on a review item the model filled in. */
    const val reason = "Read by on-device AI. Check it."

    /** [choices] are [CategoryRules.spendingChoices]. The model names the word that gives the shop away first, so that it can be checked. */
    fun categoryPrompt(merchant: String, choices: List<Category>): String {
        val names = choices.map { it.name }
        val examples = listOf("KLINIK GIGI SENYUM" to "KLINIK | Health", "ROSE HAIR STUDIO" to "HAIR | Personal Care", "NURUL BINTI HASSAN" to "- | Unknown",
            "MEGA JAYA HOLDINGS" to "- | Unknown", "RESTORAN SELERA" to "RESTORAN | Food")
        return """You sort Malaysian card payments into spending categories.
Categories and what belongs in them:
${choices.joinToString("\n", transform = CategoryRules::meaning)}
Unknown

Find the word in the name that says what is sold, then the category it belongs in. Reply on one line: WORD | Category
Studio, House, Centre, Enterprise, Resources, Trading and names of places never say what is sold.
Answer Unknown when the name is a person, or does not say what is sold and is not a brand you know. A wrong category is worse than Unknown.

${examples.filter { (_, answer) -> answer.substringAfter("| ").let { it == "Unknown" || it in names } }.joinToString("\n") { (shop, answer) -> "Merchant: $shop\nAnswer: $answer" }}
Merchant: ${merchant.oneLine}
Answer:"""
    }

    fun category(answer: String, merchant: String, names: List<String>): String? {
        val (clue, said) = answer.trim().lineSequence().first().split("|").takeIf { it.size == 2 } ?: return null
        if (!CategoryRules.isClue(clue, merchant)) return null
        return names.find { it.equals(said.substringBefore("(").trim(' ', '.', '*'), ignoreCase = true) }
    }

    fun itemPrompt(name: String, choices: List<Category>, shop: String = "") = """You sort things a person in Malaysia bought into spending categories.
Categories and what belongs in them:
${choices.joinToString("\n", transform = CategoryRules::meaning)}
Unknown

Food and drink are Food, wherever they were bought. A photo, if there is one, shows the item.${if (name.isBlank()) "" else " It is listed as: ${name.oneLine}"}${if (shop.isBlank()) "" else " It was paid to: ${shop.oneLine}. Names of people say nothing about it."}
Reply on one line: what the item is in one to four plain English words | Category. Answer Unknown when you can't tell.
Answer:"""

    /** What the item is, and one of [names] unless the model couldn't tell. */
    fun item(answer: String, names: List<String>): Pair<String, String?>? {
        val (what, said) = answer.trim().lineSequence().first().split("|").takeIf { it.size == 2 } ?: return null
        return what.trim() to names.find { it.equals(said.substringBefore("(").trim(' ', '.', '*'), ignoreCase = true) }
    }

    // The model takes a declined payment for a real one and a bill reminder for income, so alerts with these words never reach it.
    val notMoved = Regex("""\b(declined|unsuccessful|failed|failure|rejected|cancelled|canceled|pending|scheduled|due|overdue|minimum|statement|reminder|""" +
        """gagal|tidak berjaya|ditolak|dibatalkan|belum|menunggu|perlu dibayar|tertunggak|peringatan|penyata)\b""", RegexOption.IGNORE_CASE)

    fun mayHoldPayment(text: String) = NotificationParser.mentionsMoney(text) && !NotificationFilter.isOtp(text) && !notMoved.containsMatchIn(text)

    fun alertPrompt(text: String) = """Read one phone notification from a bank or e-wallet in Malaysia. It may be in English or Malay.
Decide what already happened to the user's money:
OUT = money was paid, spent, sent or transferred out
IN = money was received or credited
REFUND = a refund was returned
NONE = anything else: adverts, offers, reminders, bills due, failed or declined payments, balance notices
Reply on one line: KIND | amount | name of the shop or person
The amount is the payment, never the balance. Use - when something is missing.

Notification: Bayaran RM12.00 kepada GERAI MAK TEH berjaya.
Answer: OUT | 12.00 | GERAI MAK TEH
Notification: Get RM5 off your next order!
Answer: NONE | - | -
Notification: ${text.oneLine.take(1000)}
Answer:"""

    fun alert(answer: String, text: String): AiRead? {
        val parts = answer.trim().lineSequence().first().split("|").map { it.trim() }
        val type = when (parts[0].uppercase()) {
            "OUT" -> TransactionType.EXPENSE
            "IN" -> TransactionType.INCOME
            "REFUND" -> TransactionType.REFUND
            else -> return null
        }
        val sen = parts.getOrNull(1)?.let(Money::parse) ?: return null
        if (numbers(text).none { Money.parse(it) == sen }) return null
        val who = parts.getOrNull(2)?.takeIf { it.length in 2..60 && text.oneLine.contains(it, ignoreCase = true) }
        return AiRead(type, sen, who)
    }

    fun explainPrompt(facts: List<String>) = """You explain personal finance figures in plain, friendly English for someone in Malaysia.
Use only the facts given. Do not add, change, round or estimate any number, date, rate, fee or transaction.
Do not add amounts together or say whether something is affordable. Do not give investment or credit advice. If the facts say there is not enough data, say so.
Answer in at most five short sentences.

Facts:
${facts.joinToString("\n")}

Explanation:"""

    /** Null when it holds a number the facts don't. */
    fun explanation(answer: String, facts: List<String>): String? {
        val known = numbers(facts.joinToString("\n")).toSet()
        return answer.trim().takeIf { it.isNotEmpty() && numbers(it).all(known::contains) }
    }

    private val String.oneLine get() = split(Regex("\\s+")).filter { it.isNotEmpty() }.joinToString(" ")
    private val number = Regex("""\d[\d,]*(?:\.\d+)?""")
    private fun numbers(text: String) = number.findAll(text).map { it.value.trimEnd(',') }.toList()
}
