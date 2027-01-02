package com.amiryzat.trekk.domain

import kotlin.math.abs

/**
 * Setel holds a round amount on the card before fuelling, and the bank reports that hold as the payment. Setel's own
 * alert afterwards has what was really charged, so it corrects the bank's row. Either alert can arrive first, so
 * Setel's waits in Review until the payment is there. Port of FuelHold.swift; change both.
 */
object FuelHold {
    const val waitingReason = "Setel payment. Waiting for your bank's alert."
    const val doneReason = "Final amount of a Setel payment"
    const val windowMs = 30 * 60_000L

    /** [payment] is the bank's row, which gets [amountSen]. [alert] is Setel's waiting alert. */
    data class Match(val payment: String, val alert: String, val amountSen: Long)

    fun isSetel(appLabel: String) = appLabel.contains("setel", ignoreCase = true)

    private val paid = Regex("""You've paid RM\s*(\d[\d,]*(?:\.\d{1,2})?) using your bank card""", RegexOption.IGNORE_CASE)

    /** What was charged, or null for holds, offers and other news. From a real alert. */
    fun charged(text: String): Long? = paid.find(text.replace('\u2019', '\''))?.groupValues?.get(1)?.let(Money::parse)

    fun isFuel(t: Transaction) = t.type == TransactionType.EXPENSE && CategoryRules.normalized(t.detectedName.orEmpty()).startsWith("setel")

    fun find(transactions: List<Transaction>): List<Match> {
        val used = mutableSetOf<String>()
        return transactions.filter { it.status == Status.NEEDS_REVIEW && it.reviewReason == waitingReason }
            .sortedWith(compareBy({ it.occurredAt }, { it.id }))
            .mapNotNull { alert ->
                val sen = alert.rawText?.let(::charged) ?: return@mapNotNull null
                fun gap(t: Transaction) = abs(t.occurredAt - alert.occurredAt)
                val payment = transactions.filter {
                    it.status == Status.CONFIRMED && !it.extra.isBetweenPeople && isFuel(it) && (it.source == Source.NOTIFICATION || it.source == Source.WALLET) &&
                        // One that is already corrected only matches the same alert from another phone.
                        (if (it.reviewReason == doneReason) it.amountSen == sen else (it.amountSen ?: 0) >= sen) && gap(it) <= windowMs && it.id !in used
                }.minWithOrNull(compareBy({ gap(it) }, { it.id })) ?: return@mapNotNull null
                used += payment.id
                Match(payment.id, alert.id, sen)
            }
    }
}
