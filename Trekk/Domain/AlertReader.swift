import Foundation

/// The second reader, for payment alerts in a wording no bank's parser knows. It knows no bank's format: it reads one only
/// when it plainly says that a payment has gone through and has one amount and one name. Everything else stays in Review.
/// Ported to AlertReader.kt; change both.
enum AlertReader {
    static func read(_ text: String) -> ParsedNotification? {
        let text = text.replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "\u{00A0}", with: " ")
        let whole = text as NSString
        guard !NotificationFilter.isOTP(text), all(anyAmount, text).count == 1, OwnTransfers.has(done, text),
              !OwnTransfers.has(OwnTransfers.notMoved, text), !OwnTransfers.has(unsure, text), !OwnTransfers.has(AlertNoise.offer, text),
              let match = all(payment, text).first, case .success(let sen) = Money.parse(whole.substring(with: match.range(at: 1))), sen > 0 else { return nil }
        // The sentence the payment stands in. What comes after it is often a warning about fraud.
        let start = all(sentenceEnd, whole.substring(to: match.range.location)).last.map { $0.range.location + $0.range.length } ?? 0
        let rest = whole.substring(from: match.range.location + match.range.length)
        let end = all(sentenceEnd, rest).first.map { match.range.location + match.range.length + $0.range.location + $0.range.length } ?? whole.length
        let sentence = whole.substring(with: NSRange(location: start, length: end - start)).trimmingCharacters(in: .whitespacesAndNewlines)
        let name = whole.substring(with: match.range(at: 3)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sentence.hasSuffix("?"), !OwnTransfers.has(notYet, sentence), (2...60).contains(name.count),
              OwnTransfers.has(letters, name), !OwnTransfers.has(noName, name) else { return nil }

        let isIn = OwnTransfers.has(came, text), isFrom = OwnTransfers.has(from, whole.substring(with: match.range(at: 2)))
        guard isIn == isFrom, OwnTransfers.has(isFrom ? came : left, text), !(isFrom && OwnTransfers.has(paid, text)) else { return nil }
        // Beside the sentence, the title often says how it was paid.
        let near = (text.split(separator: "\n").first.map(String.init) ?? "") + "\n" + sentence
        let method: PaymentMethod? = OwnTransfers.has(fpx, text) ? .webPayment : OwnTransfers.has(card, near) ? .card : OwnTransfers.has(qr, near) ? .qr
            : isFrom || OwnTransfers.has(transfer, near) ? .bankTransfer : nil
        return .init(type: isFrom ? .income : .expense, amountSen: sen, merchant: name, paymentMethod: method)
    }

    /// When it was paid. An alert can arrive hours later, when the phone was offline; then the time in its text counts.
    /// Banks write the time in Malaysia. A few minutes are nothing, and a date far away is something else.
    static func time(_ text: String, arrived: Date) -> Date {
        guard let m = all(printed, text).first else { return arrived }
        func part(_ i: Int) -> String { Range(m.range(at: i), in: text).map { String(text[$0]) } ?? "" }
        var parts = DateComponents()
        if part(1).isEmpty { (parts.year, parts.month, parts.day) = (Int(part(6)), month(part(5)), Int(part(4))) }
        else { (parts.year, parts.month, parts.day) = (Int(part(1)), month(part(2)), Int(part(3))) }
        guard var hour = Int(part(7)), let minute = Int(part(8)), hour < 24, minute < 60 else { return arrived }
        let half = part(10).lowercased()
        if !half.isEmpty { hour = hour % 12 + (half == "p" ? 12 : 0) }
        (parts.hour, parts.minute, parts.second) = (hour, minute, Int(part(9)) ?? 0)
        guard parts.month != nil, parts.isValidDate(in: Ledger.calendar), let paid = Ledger.calendar.date(from: parts) else { return arrived }
        return (late...oldest).contains(arrived.timeIntervalSince(paid)) ? paid : arrived
    }

    private static let late: TimeInterval = 5 * 60
    /// As long as Apple and Google keep a notification for a phone that is offline.
    private static let oldest: TimeInterval = 30 * 86_400

    private static func month(_ word: String) -> Int? {
        Int(word) ?? months[String(word.lowercased().prefix(3))]
    }
    private static let months = ["jan": 1, "feb": 2, "mar": 3, "mac": 3, "apr": 4, "may": 5, "mei": 5, "jun": 6, "jul": 7, "aug": 8, "ogo": 8, "sep": 9, "oct": 10, "okt": 10, "nov": 11, "dec": 12, "dis": 12]

    private static func all(_ regex: NSRegularExpression, _ text: String) -> [NSTextCheckingResult] {
        regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
    }

    private static let anyAmount = OwnTransfers.regex(#"(?:RM|MYR)\s*\d|\d\s*MYR"#)
    /// Amount, then to or from whom. The name ends where the sentence goes on.
    private static let payment = OwnTransfers.regex(#"(?:RM|MYR)\s*(\d[\d,]*(?:\.\d{1,2})?)\s+(?:[^\n.,;:?]{0,40}?\s)??(to|at|kepada|di|from|daripada|dari)\s+([^\n]+?)"#
        + #"(?=\s+(?:on|at|pada|via|using|from|is|was|has|ref|through|melalui|menggunakan|berjaya|telah|successful|successfully|completed|with (?:your|duitnow|card)|by (?:card|duitnow|qr)|(?:to|in|into) your)\b|\s*[\n,;:(!]|\s*\.(?:\s|$)|\s*$)"#)
    private static let sentenceEnd = OwnTransfers.regex(#"\n|[.!?](?=\s|$)"#)
    private static let from = OwnTransfers.regex("^(?:from|daripada|dari)$")
    private static let letters = OwnTransfers.regex(#"\p{L}.*\p{L}"#)
    private static let noName = OwnTransfers.regex(#"^(?:your|you|my|me|us|anda|\d{1,2}\s*[ap]m)\b|\b(?:account|akaun|a/c|card|kad|e-?wallet)\b|\d{6}|[?%*]"#)

    private static let done = OwnTransfers.regex(#"\b(?:successful|successfully|completed|paid|spent|sent|transferred|debited|charged|received|credited|deposited|berjaya|dibayar|diterima|menerima|dikreditkan|didebitkan|dipindahkan|dihantar|memindahkan|menghantar)\b"#)
    private static let came = OwnTransfers.regex(#"\b(?:received|credited|deposited|incoming|diterima|menerima|dikreditkan|masuk)\b"#)
    private static let paid = OwnTransfers.regex(#"\b(?:paid|spent|sent|debited|charged|used|dibayar|didebitkan|dihantar|memindahkan|menghantar)\b"#)
    private static let left = OwnTransfers.regex(#"\b(?:paid|spent|sent|debited|charged|used|payment|purchase|transfer|transferred|transaction|dibayar|didebitkan|dihantar|memindahkan|menghantar|bayaran|pembayaran|pembelian|pindahan|pemindahan|dipindahkan|transaksi)\b"#)
    /// Not a payment, not finished, or a total of several.
    private static let unsure = OwnTransfers.regex(#"\b(?:hold|held|revers(?:ed|al)|refund(?:ed)?|returned|voided|reload(?:ed)?|top[- ]?up|tambah nilai|bayaran balik|requests?|requested|processing|being processed|in progress|submitted|initiated|diproses|sedang|"#
        + #"not (?:been )?(?:successful|completed|paid|received|processed|sent|go)|could(?:n't| not)|unable|cannot|can't|wasn't|tidak dapat|balance|baki|so far|this (?:week|month|year)|(?:minggu|bulan|tahun) ini|total|jumlah keseluruhan|limit)\b"#)
    private static let notYet = OwnTransfers.regex(#"\b(?:will|would|to be|once|when|if|until|before|every|akan|boleh|jika|apabila|sebelum|setiap)\b"#)
    private static let fpx = OwnTransfers.regex(#"\bfpx\b"#)
    private static let card = OwnTransfers.regex(#"\b(?:card|kad)\b"#)
    private static let qr = OwnTransfers.regex(#"\bqr\b"#)
    private static let transfer = OwnTransfers.regex(#"\b(?:transfer|transferred|sent|pindahan|pemindahan|dipindahkan|dihantar|memindahkan|menghantar)\b"#)
    /// 2026-01-31T18:05:09, 31/01/2026, 6:05 PM and 31 Jan 2026 18:05:09.
    private static let printed = OwnTransfers.regex(#"\b(?:(\d{4})-(\d{2})-(\d{2})|(\d{1,2})[/ ](\d{1,2}|[a-z]{3,9})[/ ](\d{4}))(?:T|,?\s+)(\d{1,2}):(\d{2})(?::(\d{2}))?(?:[.]\d+)?(?:\s*([ap])m\b)?"#)
}
