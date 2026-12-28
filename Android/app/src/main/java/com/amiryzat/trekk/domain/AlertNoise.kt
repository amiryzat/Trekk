package com.amiryzat.trekk.domain

/**
 * Tells what is worth a look in Review from everything else bank apps post: adverts, tips, notices and questions.
 * Only for alerts no parser knows. Words that say money moved always win, so a payment in a new wording still reaches
 * Review. What the user dismisses or brings back there teaches it. Port of AlertNoise.swift; change both.
 */
object AlertNoise {
    /** Starts the reason of an alert that was put away by itself. */
    const val prefix = "Filtered: "
    const val noAmount = prefix + "no amount"
    const val question = prefix + "asks you to approve"
    const val advert = prefix + "promotion"
    const val dismissed = prefix + "like one you dismissed"
    /** The reason of an alert the user brought back. It starts like the others, so it can still pair as a transfer. */
    const val kept = "Unrecognised alert, kept by you"

    fun isUnread(reason: String?) = reason?.startsWith("Unrecognised") == true || reason == AiReading.reason
    fun isFiltered(t: Transaction) = t.status == Status.DISCARDED && t.reviewReason?.startsWith(prefix) == true

    /** Why the alert isn't worth a look. Null when it may be a payment. */
    fun reason(text: String, past: Collection<Transaction>): String? {
        val mine = words(text)
        fun like(t: Transaction) = t.rawText?.let { isAlike(mine, words(it)) } == true
        if (past.any { (it.reviewReason == kept || it.status == Status.CONFIRMED) && like(it) }) return null
        if (!NotificationParser.mentionsMoney(text)) return noAmount
        // The bank sends another alert once it is approved and paid.
        if (asks.containsMatchIn(text)) return question
        if (moved.containsMatchIn(text) || OwnTransfers.direction(text) != null) return null
        if (offer.containsMatchIn(text)) return advert
        if (past.any { it.status == Status.DISCARDED && isUnread(it.reviewReason) && like(it) }) return dismissed
        return null
    }

    /** The user dismissed an alert like this, or deleted what was made of it, so one is never recorded again without asking. */
    fun isRejected(text: String, past: Collection<Transaction>): Boolean {
        val mine = words(text)
        return past.any { t -> t.status == Status.DISCARDED && (t.reviewReason == null || isUnread(t.reviewReason)) && t.rawText?.let { isAlike(mine, words(it)) } == true }
    }

    /** The same message with another amount, day or shop. */
    private fun isAlike(a: Set<String>, b: Set<String>) = minOf(a.size, b.size) >= 3 && a.intersect(b).size >= 0.6 * a.union(b).size
    private fun words(text: String) = text.lowercase().split(Regex("""[^\p{L}]+""")).filter { it.isNotEmpty() }.toSet()

    private val i = RegexOption.IGNORE_CASE
    private val asks = Regex("""(?:^|\n)\W*(?:please )?(?:confirm|approve|authori[sz]e|sahkan|luluskan)\b[^?\n]*\?""", i)
    private val moved = Regex("""\byou(?:['’]ve| have)? (?:just |successfully |been )*(?:paid|sent|received|transferred|spent|withdrawn|withdrew|performed|purchased|reloaded|charged)\b|""" +
        """\b(?:successful|successfully|unsuccessful|completed|received|credited|debited|deducted|withdrawn|refunded|charged|declined|failed|paid (?:at|to|with)|spent (?:at|on))\b|\b(?:paid|sent|spent|transferred|reloaded|(?<!min )(?<!min\. )(?<!minimum )(?:payment|purchase|bayaran|pembayaran|pembelian)) (?:RM|MYR)|(?:RM|MYR)\s*[\d.,]+ (?:payment|paid|was|has been)\b|""" +
        """(?<!min )(?<!min\. )(?<!minimum )\b(?:payment|transfer|purchase|transaction|withdrawal|reload|refund|bayaran|pembayaran|pemindahan|pindahan|pembelian|transaksi|pengeluaran) (?:of|amounting to|sebanyak|berjumlah) (?:RM|MYR)|""" +
        """\b(?:berjaya|gagal|diterima|menerima|dikreditkan|didebitkan|dipindahkan|ditolak|dibayar|dikeluarkan|telah)\b""", i)
    val offer = Regex("""\b(?:off|vouchers?|cash ?back|promo|promotion|win|prizes?|claim|redeem|earn|gifts?|rewards?|discounts?|deals?|offers?|free|bonus|lucky draw|""" +
        """up to|min(?:imum)? spend|spend min|tap to|tap here|learn more|find out more|apply now|limited time|p\.a|per annum|""" +
        """baucar|percuma|diskaun|hadiah|menang|tebus|ganjaran|tawaran|jimat|pulangan tunai|serendah|sehingga)(?!\w)|\b(?:get|just|only|from|save|dari) (?:RM|MYR)|\bcode:""", i)
}
