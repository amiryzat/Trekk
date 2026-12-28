import Foundation

/// Tells what is worth a look in Review from everything else bank apps post: adverts, tips, notices and questions.
/// Only for alerts no parser knows. Words that say money moved always win, so a payment in a new wording still reaches
/// Review. What the user dismisses or brings back there teaches it. Ported to AlertNoise.kt; change both.
enum AlertNoise {
    /// Starts the reason of an alert that was put away by itself.
    static let prefix = "Filtered: "
    static let noAmount = prefix + "no amount"
    static let question = prefix + "asks you to approve"
    static let advert = prefix + "promotion"
    static let dismissed = prefix + "like one you dismissed"
    /// The reason of an alert the user brought back. It starts like the others, so it can still pair as a transfer.
    static let kept = "Unrecognised alert, kept by you"

    static func isUnread(_ reason: String?) -> Bool { reason?.hasPrefix("Unrecognised") == true || reason == OwnTransfers.aiReason }

    /// Why the alert isn't worth a look. Nil when it may be a payment.
    static func reason(_ text: String, past: [Transaction]) -> String? {
        let mine = words(text)
        func like(_ t: Transaction) -> Bool { t.rawNotificationText.map { isAlike(mine, words($0)) } ?? false }
        if past.contains(where: { ($0.reviewReason == kept || $0.status == .confirmed) && like($0) }) { return nil }
        if !OwnTransfers.has(OwnTransfers.mentionsMoney, text) { return noAmount }
        // The bank sends another alert once it is approved and paid.
        if OwnTransfers.has(asks, text) { return question }
        if OwnTransfers.has(moved, text) || OwnTransfers.direction(text) != nil { return nil }
        if OwnTransfers.has(offer, text) { return advert }
        if past.contains(where: { $0.status == .discarded && isUnread($0.reviewReason) && like($0) }) { return dismissed }
        return nil
    }

    /// The user dismissed an alert like this, or deleted what was made of it, so one is never recorded again without asking.
    static func isRejected(_ text: String, past: [Transaction]) -> Bool {
        let mine = words(text)
        return past.contains { $0.status == .discarded && ($0.reviewReason == nil || isUnread($0.reviewReason)) && ($0.rawNotificationText.map { isAlike(mine, words($0)) } ?? false) }
    }

    /// The same message with another amount, day or shop.
    private static func isAlike(_ a: Set<Substring>, _ b: Set<Substring>) -> Bool {
        min(a.count, b.count) >= 3 && Double(a.intersection(b).count) >= 0.6 * Double(a.union(b).count)
    }
    private static func words(_ text: String) -> Set<Substring> { Set(text.lowercased().split { !$0.isLetter }) }

    private static let asks = OwnTransfers.regex(#"(?:^|\n)\W*(?:please )?(?:confirm|approve|authori[sz]e|sahkan|luluskan)\b[^?\n]*\?"#)
    private static let moved = OwnTransfers.regex(#"\byou(?:['’]ve| have)? (?:just |successfully |been )*(?:paid|sent|received|transferred|spent|withdrawn|withdrew|performed|purchased|reloaded|charged)\b|"#
        + #"\b(?:successful|successfully|unsuccessful|completed|received|credited|debited|deducted|withdrawn|refunded|charged|declined|failed|paid (?:at|to|with)|spent (?:at|on))\b|\b(?:paid|sent|spent|transferred|reloaded|(?<!min )(?<!min\. )(?<!minimum )(?:payment|purchase|bayaran|pembayaran|pembelian)) (?:RM|MYR)|(?:RM|MYR)\s*[\d.,]+ (?:payment|paid|was|has been)\b|"#
        + #"(?<!min )(?<!min\. )(?<!minimum )\b(?:payment|transfer|purchase|transaction|withdrawal|reload|refund|bayaran|pembayaran|pemindahan|pindahan|pembelian|transaksi|pengeluaran) (?:of|amounting to|sebanyak|berjumlah) (?:RM|MYR)|"#
        + #"\b(?:berjaya|gagal|diterima|menerima|dikreditkan|didebitkan|dipindahkan|ditolak|dibayar|dikeluarkan|telah)\b"#)
    static let offer = OwnTransfers.regex(#"\b(?:off|vouchers?|cash ?back|promo|promotion|win|prizes?|claim|redeem|earn|gifts?|rewards?|discounts?|deals?|offers?|free|bonus|lucky draw|"#
        + #"up to|min(?:imum)? spend|spend min|tap to|tap here|learn more|find out more|apply now|limited time|p\.a|per annum|"#
        + #"baucar|percuma|diskaun|hadiah|menang|tebus|ganjaran|tawaran|jimat|pulangan tunai|serendah|sehingga)(?!\w)|\b(?:get|just|only|from|save|dari) (?:RM|MYR)|\bcode:"#)
}
