package com.amiryzat.trekk.domain

import java.time.DateTimeException
import java.time.LocalDateTime

/**
 * The second reader, for payment alerts in a wording no bank's parser knows. It knows no bank's format: it reads one only
 * when it plainly says that a payment has gone through and has one amount and one name. Everything else stays in Review.
 * Port of AlertReader.swift; change both.
 */
object AlertReader {
    fun read(alert: String): ParseResult.Parsed? {
        val text = alert.replace('\u2019', '\'').replace('\u00A0', ' ')
        if (NotificationFilter.isOtp(text) || anyAmount.findAll(text).count() != 1 || !done.containsMatchIn(text) || AiReading.notMoved.containsMatchIn(text) ||
            unsure.containsMatchIn(text) || AlertNoise.offer.containsMatchIn(text)) return null
        val match = payment.find(text) ?: return null
        val sen = Money.parse(match.groupValues[1])?.takeIf { it > 0 } ?: return null
        // The sentence the payment stands in. What comes after it is often a warning about fraud.
        val start = sentenceEnd.findAll(text.substring(0, match.range.first)).lastOrNull()?.let { it.range.last + 1 } ?: 0
        val end = sentenceEnd.find(text.substring(match.range.last + 1))?.let { match.range.last + 1 + it.range.last + 1 } ?: text.length
        val sentence = text.substring(start, end).trim()
        val name = match.groupValues[3].trim()
        if (sentence.endsWith("?") || notYet.containsMatchIn(sentence) || name.length !in 2..60 || !letters.containsMatchIn(name) || noName.containsMatchIn(name)) return null

        val isIn = came.containsMatchIn(text)
        val isFrom = from.containsMatchIn(match.groupValues[2])
        if (isIn != isFrom || !(if (isFrom) came else left).containsMatchIn(text) || (isFrom && paid.containsMatchIn(text))) return null
        // Beside the sentence, the title often says how it was paid.
        val near = text.lineSequence().firstOrNull { it.isNotEmpty() }.orEmpty() + "\n" + sentence
        val method = when {
            fpx.containsMatchIn(text) -> PaymentMethod.WEB_PAYMENT
            card.containsMatchIn(near) -> PaymentMethod.CARD
            qr.containsMatchIn(near) -> PaymentMethod.QR
            isFrom || transfer.containsMatchIn(near) -> PaymentMethod.BANK_TRANSFER
            else -> null
        }
        return ParseResult.Parsed(if (isFrom) TransactionType.INCOME else TransactionType.EXPENSE, sen, name, method)
    }

    /**
     * When it was paid. An alert can arrive hours later, when the phone was offline; then the time in its text counts.
     * Banks write the time in Malaysia. A few minutes are nothing, and a date far away is something else.
     */
    fun time(text: String, arrived: Long): Long {
        val p = printed.find(text)?.groupValues ?: return arrived
        val (year, month, day) = if (p[1].isEmpty()) Triple(p[6], p[5], p[4]) else Triple(p[1], p[2], p[3])
        val hour = p[7].toInt().let { if (p[10].isEmpty()) it else it % 12 + if (p[10].equals("p", ignoreCase = true)) 12 else 0 }
        val paid = try {
            LocalDateTime.of(year.toInt(), month.toIntOrNull() ?: months[month.lowercase().take(3)] ?: return arrived, day.toInt(), hour, p[8].toInt(), p[9].toIntOrNull() ?: 0)
                .atZone(Ledger.zone).toInstant().toEpochMilli()
        } catch (_: DateTimeException) { return arrived }
        return if (arrived - paid in late..oldest) paid else arrived
    }

    private const val late = 5 * 60_000L
    /** As long as Apple and Google keep a notification for a phone that is offline. */
    private const val oldest = 30 * 86_400_000L
    private val months = mapOf("jan" to 1, "feb" to 2, "mar" to 3, "mac" to 3, "apr" to 4, "may" to 5, "mei" to 5, "jun" to 6, "jul" to 7, "aug" to 8, "ogo" to 8, "sep" to 9, "oct" to 10, "okt" to 10, "nov" to 11, "dec" to 12, "dis" to 12)

    private val i = RegexOption.IGNORE_CASE
    private val anyAmount = Regex("""(?:RM|MYR)\s*\d|\d\s*MYR""", i)
    /** Amount, then to or from whom. The name ends where the sentence goes on. */
    private val payment = Regex("""(?:RM|MYR)\s*(\d[\d,]*(?:\.\d{1,2})?)\s+(?:[^\n.,;:?]{0,40}?\s)??(to|at|kepada|di|from|daripada|dari)\s+([^\n]+?)(?=\s+(?:on|at|pada|via|using|from|is|was|has|ref|through|melalui|menggunakan|berjaya|telah|successful|successfully|completed|with (?:your|duitnow|card)|by (?:card|duitnow|qr)|(?:to|in|into) your)\b|\s*[\n,;:(!]|\s*\.(?:\s|$)|\s*$)""", i)
    private val sentenceEnd = Regex("""\n|[.!?](?=\s|$)""", i)
    private val from = Regex("""^(?:from|daripada|dari)$""", i)
    private val letters = Regex("""\p{L}.*\p{L}""", i)
    private val noName = Regex("""^(?:your|you|my|me|us|anda|\d{1,2}\s*[ap]m)\b|\b(?:account|akaun|a/c|card|kad|e-?wallet)\b|\d{6}|[?%*]""", i)
    private val done = Regex("""\b(?:successful|successfully|completed|paid|spent|sent|transferred|debited|charged|received|credited|deposited|berjaya|dibayar|diterima|menerima|dikreditkan|didebitkan|dipindahkan|dihantar|memindahkan|menghantar)\b""", i)
    private val came = Regex("""\b(?:received|credited|deposited|incoming|diterima|menerima|dikreditkan|masuk)\b""", i)
    private val paid = Regex("""\b(?:paid|spent|sent|debited|charged|used|dibayar|didebitkan|dihantar|memindahkan|menghantar)\b""", i)
    private val left = Regex("""\b(?:paid|spent|sent|debited|charged|used|payment|purchase|transfer|transferred|transaction|dibayar|didebitkan|dihantar|memindahkan|menghantar|bayaran|pembayaran|pembelian|pindahan|pemindahan|dipindahkan|transaksi)\b""", i)
    /** Not a payment, not finished, or a total of several. */
    private val unsure = Regex("""\b(?:hold|held|revers(?:ed|al)|refund(?:ed)?|returned|voided|reload(?:ed)?|top[- ]?up|tambah nilai|bayaran balik|requests?|requested|processing|being processed|in progress|submitted|initiated|diproses|sedang|not (?:been )?(?:successful|completed|paid|received|processed|sent|go)|could(?:n't| not)|unable|cannot|can't|wasn't|tidak dapat|balance|baki|so far|this (?:week|month|year)|(?:minggu|bulan|tahun) ini|total|jumlah keseluruhan|limit)\b""", i)
    private val notYet = Regex("""\b(?:will|would|to be|once|when|if|until|before|every|akan|boleh|jika|apabila|sebelum|setiap)\b""", i)
    private val fpx = Regex("""\bfpx\b""", i)
    private val card = Regex("""\b(?:card|kad)\b""", i)
    private val qr = Regex("""\bqr\b""", i)
    private val transfer = Regex("""\b(?:transfer|transferred|sent|pindahan|pemindahan|dipindahkan|dihantar|memindahkan|menghantar)\b""", i)
    /** 2026-01-31T18:05:09, 31/01/2026, 6:05 PM and 31 Jan 2026 18:05:09. */
    private val printed = Regex("""\b(?:(\d{4})-(\d{2})-(\d{2})|(\d{1,2})[/ ](\d{1,2}|[a-z]{3,9})[/ ](\d{4}))(?:T|,?\s+)(\d{1,2}):(\d{2})(?::(\d{2}))?(?:[.]\d+)?(?:\s*([ap])m\b)?""", i)
}
