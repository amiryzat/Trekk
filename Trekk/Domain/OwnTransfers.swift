import Foundation

/// Money moved between the user's own banks is a transfer, not spending. `TransferMatcher` and `CrossPhone` pair two
/// alerts they can read. This also pairs an alert in a wording Trekk doesn't know (Maybank, Bank Islam, AEON…) with the
/// other bank's alert: same amount, opposite direction, two of the user's accounts, within 10 minutes, and nothing else
/// it could belong to. The second bank is the proof, so nobody has to confirm it.
/// Ported to Android in `domain/OwnTransfers.kt`; change both, or two phones can reach different answers.
enum OwnTransfers {
    static let halfReason = "Other half of a transfer"
    /// Set by Android on a review item its on-device model filled in.
    static let aiReason = "Read by on-device AI. Check it."

    /// `keep` becomes the transfer. `remove` is always an unread alert, never a payment already recorded.
    struct Pair: Equatable {
        var keep: UUID
        var remove: UUID
        var outgoing: Transaction
        var incoming: Transaction
    }

    /// Who past moves between the user's own accounts were sent to: the user, as each bank spells them.
    static func ownNames(_ transactions: [Transaction]) -> Names {
        let rows = transactions.filter { $0.status == .confirmed }
        return Names(own: Set(rows.filter { $0.type == .transfer && $0.source == .notification }.compactMap { letters($0.detectedName) }),
                     others: Set(rows.filter(\.extra.isRepayment).compactMap { letters($0.extra.detected) }))
    }

    struct Names {
        var own: Set<String>
        /// People in Paybacks, as their banks' payments name them. Money to or from them is never a move between the user's accounts.
        var others: Set<String>
    }

    /// Whether a payment can be one half of a move between banks. A QR payment only when it went to the user by name:
    /// any other is a shop. One that says neither how nor to whom (AEON) might be; `fits` then looks at the other half.
    static func isMove(_ type: TransactionType?, _ method: PaymentMethod?, _ merchant: String?, _ ownNames: Names) -> Bool {
        if isOther(merchant, ownNames) { return false }
        switch method {
        case .bankTransfer: return true
        case .qr:
            if type == .income { return true }
            return type == .expense && isOwn(merchant, ownNames)
        case nil: return type == .expense && merchant == nil
        default: return false
        }
    }

    /// Whether two halves belong together. When the outgoing one names nobody, money that came from somebody else
    /// isn't its other half.
    static func fits(_ outMethod: PaymentMethod?, sender: String?, _ ownNames: Names) -> Bool {
        outMethod != nil || sender == nil || isOwn(sender, ownNames)
    }

    static func isOwn(_ name: String?, _ ownNames: Names) -> Bool {
        guard let who = letters(name) else { return false }
        return ownNames.own.contains { same($0, who) }
    }

    private static func isOther(_ name: String?, _ ownNames: Names) -> Bool {
        guard !ownNames.others.isEmpty, !isOwn(name, ownNames), let who = letters(name) else { return false }
        return ownNames.others.contains { same($0, who) }
    }

    /// Banks cut a long name off at different lengths, and some leave the spaces out.
    private static func same(_ a: String, _ b: String) -> Bool {
        a == b || (min(a.count, b.count) >= 12 && (a.hasPrefix(b) || b.hasPrefix(a)))
    }
    private static func letters(_ name: String?) -> String? {
        guard let name else { return nil }
        let key = CategoryRules.normalizedName(name).replacingOccurrences(of: " ", with: "")
        return key.isEmpty ? nil : key
    }

    static func find(_ transactions: [Transaction]) -> [Pair] {
        let names = ownNames(transactions)
        let legs = transactions.compactMap { leg($0, names) }
        func others(_ a: Transaction) -> [Transaction] {
            legs.filter {
                let (out, into) = a.type == .expense ? (a, $0) : ($0, a)
                return $0.type != a.type && fits(out.paymentMethod, sender: into.detectedName, names) && $0.amountSen == a.amountSen && $0.accountID != a.accountID
                    && abs($0.occurredAt!.timeIntervalSince(a.occurredAt!)) <= TransferMatcher.window
            }
        }
        return legs.filter { $0.type == .expense }.compactMap { out in
            let matches = others(out)
            guard matches.count == 1, let into = matches.first, others(into).count == 1 else { return nil }
            // Read alerts have their own rules.
            guard out.status == .needsReview || into.status == .needsReview else { return nil }
            // Every phone keeps the same one: the recorded payment, else the earlier alert.
            func order(_ t: Transaction) -> (Int, Date, String) { (t.status == .needsReview ? 1 : 0, t.createdAt, t.id.uuidString) }
            let outStays = order(out) < order(into)
            return Pair(keep: outStays ? out.id : into.id, remove: outStays ? into.id : out.id, outgoing: out, incoming: into)
        }
    }

    /// One side of a bank transfer, or nil. For an unread alert, what its text says.
    private static func leg(_ t: Transaction, _ names: Names) -> Transaction? {
        guard !t.extra.isBetweenPeople, t.source == .notification, t.accountID != nil, t.occurredAt != nil, t.destinationAccountID == nil,
              !t.paysPlan, t.subscriptionPayment == nil else { return nil }
        if t.status == .confirmed {
            return isMove(t.type, t.paymentMethod, t.detectedName, names) && t.amountSen != nil && (t.type == .expense || t.type == .income) ? t : nil
        }
        guard t.status == .needsReview, let text = t.rawNotificationText,
              t.reviewReason?.hasPrefix("Unrecognised") == true || t.reviewReason == aiReason, mayHoldPayment(text) else { return nil }
        var leg = t
        // It may have been left there before Trekk knew this wording.
        for provider in Provider.allCases {
            guard case .parsed(let read) = NotificationParser.parse(provider: provider, text: text) else { continue }
            guard isMove(read.type, read.paymentMethod, read.merchant, names) else { return nil }
            (leg.type, leg.amountSen, leg.merchant, leg.paymentMethod) = (read.type, read.amountSen, read.merchant, read.paymentMethod)
            (leg.extra.detected, leg.extra.renamed) = (read.merchant, nil)
            return leg
        }
        guard let digits = first(money, in: text), case .success(let sen) = Money.parse(digits), sen > 0,
              let type = direction(text) else { return nil }
        leg.type = type
        leg.amountSen = sen
        leg.paymentMethod = .bankTransfer
        return leg
    }

    /// Whether money came in or went out, from everyday English and Malay words. Nil for shop payments and when it isn't clear.
    static func direction(_ text: String) -> TransactionType? {
        if has(purchase, text) { return nil }
        if has(youSent, text) { return .expense }
        let mine = (has(toMe, text), has(fromMe, text))
        let (inward, outward) = mine.0 != mine.1 ? mine : (has(came, text), has(left, text))
        return inward == outward ? nil : inward ? .income : .expense
    }

    /// Android's `AiReading.mayHoldPayment`.
    private static func mayHoldPayment(_ text: String) -> Bool {
        has(mentionsMoney, text) && !NotificationFilter.isOTP(text) && !has(notMoved, text)
    }

    // NSRegularExpression on purpose: it is the engine Android uses (ICU), so both apps read a pattern the same way.
    static func regex(_ pattern: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern, options: .caseInsensitive)
    }
    private static func match(_ regex: NSRegularExpression, _ text: String) -> NSTextCheckingResult? {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
    }
    static func has(_ regex: NSRegularExpression, _ text: String) -> Bool { match(regex, text) != nil }
    private static func first(_ regex: NSRegularExpression, in text: String) -> String? {
        match(regex, text).flatMap { Range($0.range(at: 1), in: text) }.map { String(text[$0]) }
    }

    static let mentionsMoney = regex(#"(?:RM|MYR)\s*[0-9]|[0-9]\s*MYR"#)
    static let notMoved = regex(#"\b(declined|unsuccessful|failed|failure|rejected|cancelled|canceled|pending|scheduled|due|overdue|minimum|statement|reminder|"#
        + #"gagal|tidak berjaya|ditolak|dibatalkan|belum|menunggu|perlu dibayar|tertunggak|peringatan|penyata)\b"#)
    private static let money = regex(#"(?:RM|MYR)\s*(\d[\d,]*(?:\.\d{1,2})?)"#)
    private static let purchase = regex(#"\b(purchase|purchased|spent|merchant|card|kad|cashback|reward|pembelian)\b|\bpaid at\b"#)
    private static let youSent = regex(#"\b(?:you(?:['’]ve| have)?|anda telah) (?:successfully |berjaya )?(?:sent|transferred|memindahkan|menghantar)\b"#)
    private static let toMe = regex(#"\bto you\b|\bto your (?:\w+ )?(?:account|a/c|wallet|e-?wallet)\b|\b(?:ke|ke dalam) akaun anda\b|\bkepada anda\b"#)
    private static let fromMe = regex(#"\bfrom your (?:\w+ )?(?:account|a/c|wallet|e-?wallet)\b|\bdari(?:pada)? akaun anda\b"#)
    private static let came = regex(#"\b(received|credited|deposited|incoming|menerima|diterima|dikreditkan)\b|\b(?:duit|wang|dana) masuk\b|\bmoney in\b"#)
    private static let left = regex(#"\b(sent|debited|transferred|transfer to|memindahkan|dipindahkan|dihantar|didebitkan|pemindahan|pindahan)\b"#)
}
