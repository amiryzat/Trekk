import Foundation

enum ReceiptParser {
    /// Suggestions only: ambiguous totals stay empty for the user to enter.
    static func draft(from text: String, source: TransactionSource) -> TransactionDraft? {
        guard !NotificationFilter.isOTP(text) else { return nil }
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        var totals: [Int] = []
        for line in lines {
            let lower = line.lowercased()
            guard (lower.contains("total") || lower.contains("jumlah")),
                  !lower.contains("subtotal"), !lower.contains("sub total"), !lower.contains("tax"), !lower.contains("cukai") else { continue }
            if let match = line.firstMatch(of: /(?i)(?:RM\s*)?(\d[\d,]*\.\d{2})\s*$/),
               case .success(let sen) = Money.parse(String(match.1)) { totals.append(sen) }
        }
        let unique = Set(totals)
        let merchant = lines.prefix(5).first { line in
            line.rangeOfCharacter(from: .letters) != nil &&
            !["receipt", "resit", "invoice", "tax", "tel", "www", "http"].contains(where: { line.lowercased().contains($0) })
        }
        var date: Date?
        for line in lines {
            guard let match = line.firstMatch(of: /\b(\d{1,2}[\/\-]\d{1,2}[\/\-]\d{4}|\d{4}-\d{2}-\d{2})\b/) else { continue }
            for format in ["dd/MM/yyyy", "dd-MM-yyyy", "yyyy-MM-dd"] {
                let formatter = DateFormatter()
                formatter.locale = Locale(identifier: "en_US_POSIX")
                formatter.calendar = Ledger.calendar
                formatter.timeZone = Ledger.timeZone
                formatter.isLenient = false
                formatter.dateFormat = format
                if let parsed = formatter.date(from: String(match.1)) { date = parsed; break }
            }
            if date != nil { break }
        }
        var draft = TransactionDraft(type: .expense, amountSen: unique.count == 1 ? unique.first : nil,
                                     occurredAt: date, merchant: merchant, source: source)
        let items = items(in: lines)
        if !items.isEmpty { draft.extra = TransactionExtra(items: items) }
        return draft
    }

    // MARK: Items

    /// What was bought: lines above the total that end in a price. Left out when unsure; the user checks them in the form.
    static func items(in lines: [String]) -> [ReceiptLine] {
        var items: [ReceiptLine] = []
        /// The line just before, when it was only a name.
        var name: String?
        /// The line just before was an item, so "2 x 2.50" under it belongs to it.
        var followsItem = false
        for line in lines {
            // Everything from here on is totals, tax and payment.
            if line.firstMatch(of: /(?i)^\W*(?:(?:grand|nett?|sub)[\s\-]*)?total\b|^\W*(?:jumlah|amount due|balance due)\b/) != nil { break }
            defer { if !line.contains(where: \.isLetter) || line.firstMatch(of: /\d\.\d{2}/) != nil { name = nil } }
            if line.firstMatch(of: /(?i)\b(?:s\.?s\.?t|g\.?s\.?t|tax|cukai|service (?:charge|tax)|caj perkhidmatan|rounding|round(?:ed)? adj\w*|pembundaran|pelarasan|cash|tunai|change|baki|visa|mastercard|payment|bayaran|paid|tendered|duitnow)\b/) != nil
                || line.firstMatch(of: /\d{1,4}[\/\-]\d{1,2}[\/\-]\d{2,4}|\d:\d{2}/) != nil {
                followsItem = false
                name = nil
                continue
            }
            guard let match = line.firstMatch(of: /^(.*?)([\-\(]\s?)?(?:RM\s*)?(-)?(\d[\d,]*\.\d{2})([\-\)])?(?:\s*(?:[A-Z]{1,2}|\*))?$/),
                  case .success(let price) = Money.parseBalance(String(match.4)) else {
                let text = clean(line)
                // "2 x" on its own line, without a price, says nothing.
                name = text.count(where: \.isLetter) > 1 ? text : nil
                followsItem = false
                continue
            }
            var text = String(match.1).trimmingCharacters(in: .whitespaces)
            var each: Int?
            if let unit = text.firstMatch(of: /(?:^|\s)@?\s*(?:RM\s*)?(\d[\d,]*\.\d{2})$/), case .success(let sen) = Money.parse(String(unit.1)) {
                each = sen
                text = String(text[..<unit.range.lowerBound])
            }
            var count: Int?
            if let q = text.firstMatch(of: /(?i)(?:^|\s)(\d{1,3})\s*[x*@]$|(?:^|\s)x\s*(\d{1,3})$|^(\d{1,3})\s*x\s+/) {
                count = (q.1 ?? q.2 ?? q.3).flatMap { Int($0) }
                text.removeSubrange(q.range)
            } else if let q = text.firstMatch(of: /(?:^|\s)(\d{1,3})$|^(\d{1,3})\s+/), let n = (q.1 ?? q.2).flatMap({ Int($0) }),
                      n == 1 && q.2 != nil || each.map({ $0 * n == price }) == true {
                // A bare number is only a quantity when the sum proves it: "100 PLUS" is a drink.
                count = n
                text.removeSubrange(q.range)
            }
            text = clean(text)
            let quantity = count.flatMap { $0 > 1 ? $0 : nil }
            if text.replacing(/(?i)\b(?:kg|g|pcs?|unit|ea|x)\b/, with: "").count(where: \.isLetter) < 2 {
                if let name {
                    // "2 x 2.50" alone gives the price of one.
                    let total = each == nil && match.1.contains(/(?i)\d\s*[x@*]\s*$/) ? price * max(count ?? 1, 1) : price
                    items.append(ReceiptLine(name: name, amountSen: total, quantity: quantity))
                    followsItem = true
                } else if followsItem, let quantity, let last = items.last, last.quantity == nil, last.amountSen == quantity * (each ?? price) {
                    items[items.count - 1].quantity = quantity
                }
                continue
            }
            let isDiscount = match.2 != nil || match.3 != nil || match.5 != nil || text.firstMatch(of: /(?i)\b(?:disc(?:ount)?|diskaun|less|voucher|rebate)\b/) != nil
            items.append(ReceiptLine(name: text, amountSen: isDiscount ? -price : price, quantity: quantity))
            followsItem = true
        }
        return items
    }

    /// Without the shop's product code and stray marks.
    private static func clean(_ text: String) -> String {
        text.replacing(/^\W*\d{5,}\s+/, with: "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " -–:;,.*#|@"))
    }
}

/// A piece of text found on a photo or page. `y` is the middle of it, counted from the top.
struct TextPiece: Sendable {
    var x: Double, y: Double, height: Double
    var text: String

    /// A name and its price are found as separate pieces, so pieces at the same height become one line again.
    static func rows(_ pieces: [TextPiece]) -> String {
        var rows: [[TextPiece]] = []
        for piece in pieces.sorted(by: { $0.y < $1.y }) {
            if let last = rows.last?.last, piece.y - last.y < piece.height / 2 { rows[rows.count - 1].append(piece) } else { rows.append([piece]) }
        }
        return rows.map { $0.sorted { $0.x < $1.x }.map(\.text).joined(separator: " ") }.joined(separator: "\n")
    }
}
