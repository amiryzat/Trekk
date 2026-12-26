import Foundation

/// In-memory review only. The split takes the corrected values, never the source rows.
struct SplitReceipt: Sendable {
    struct Item: Sendable, Equatable {
        var name: String
        var quantity: Int
        var unitSen: Int
        var discountSen = 0
        var amountSen: Int { quantity * unitSen - discountSen }
    }
    struct Change: Sendable, Equatable {
        var name: String
        var amountSen: Int
        var included: Bool
    }
    var merchant: String
    var date: Date?
    var receipt = ""
    var reference = ""
    var totalSen: Int?
    var subtotalSen: Int?
    var items: [Item] = []
    var changes: [Change] = []
    var warnings: [String] = []
    var foreign = false
    var sum: Int { items.reduce(0) { $0 + $1.amountSen } + changes.reduce(0) { $0 + ($1.included ? 0 : $1.amountSen) } }
    var reconciled: Bool { !items.isEmpty && sum == totalSen && !foreign }

    /// Only collapse contiguous overlap at a page boundary. Repeated products within a page are legitimate.
    static func joined(_ pages: [String]) -> (text: String, skipped: Int) {
        var rows: [String] = [], skipped = 0
        for page in pages {
            let lines = page.split(whereSeparator: \.isNewline).map(String.init)
            let n = stride(from: min(rows.count, lines.count), through: 1, by: -1)
                .first { rows.suffix($0).elementsEqual(lines.prefix($0)) } ?? 0
            rows.append(contentsOf: lines.dropFirst(n))
            skipped += n
        }
        return (rows.joined(separator: "\n"), skipped)
    }

    static func read(_ raw: String) -> Self? {
        guard raw.utf8.count <= 200_000, !NotificationFilter.isOTP(raw) else { return nil }
        let rows = raw.split(whereSeparator: \.isNewline).map {
            $0.prefix(512).split(whereSeparator: \.isWhitespace).joined(separator: " ")
                .replacing("−", with: "-").replacing("×", with: "x")
                .replacing(/(?i)\b(?:MYR|RM)\s*(?=-?\d)/, with: "")
                .replacing(/\s*\.\s*(?=\d{2}\b)/, with: ".")
        }
        guard let info = ReceiptParser.draft(from: rows.prefix(12).joined(separator: "\n"), source: .receipt) else { return nil }
        var result = Self(merchant: info.merchant ?? "", date: info.occurredAt)
        if let day = result.date, let time = raw.firstMatch(of: /(?i)\b([01]?\d|2[0-3]):([0-5]\d)(?::[0-5]\d)?\s*(am|pm)?\b/) {
            let hour = Int(time.1) ?? 0, marker = time.3?.lowercased()
            result.date = Ledger.calendar.date(bySettingHour: marker == nil ? hour : hour % 12 + (marker == "pm" ? 12 : 0),
                                               minute: Int(time.2) ?? 0, second: 0, of: day)
        }
        let branch = rows.prefix(8).first { $0.contains(/(?i)^(?:outlet|branch|cawangan)\b/) }
        let method = raw.firstMatch(of: /(?i)\b(?:visa|mastercard|debit card|credit card|duitnow|cash|tunai|tng ewallet)\b/)
        result.receipt = [branch, method.map { String($0.0) }].compactMap { $0 }.joined(separator: " · ")
        let number = raw.firstMatch(of: /(?i)\b(?:receipt|resit|invoice)\s*(?:no\.?|#|number)\s*[:#]?\s*([\w\-]{1,24})/)
        let address = rows.prefix(8).first { $0.contains(/(?i)\b(?:jalan|jln|lorong|taman|persiaran)\b/) }
        result.reference = [number.map { String($0.0) }, address].compactMap { $0 }.joined(separator: " · ")
        if raw.contains(/(?i)\b(?:usd|sgd|idr|eur|thb|gbp|hkd|aud|jpy|cny|inr)\b|[$€£¥]/) {
            result.foreign = true
            result.warnings.append("Only MYR is supported. Check the currency before continuing.")
        }
        var candidates = Set<Int>(), finals = Set<Int>()
        var ended = false, pending = [String](), seen = Set<String>()
        for (index, line) in rows.enumerated() {
            let warning = "Check line \(index + 1)"
            let lower = line.lowercased()
            if lower.contains(/\b(?:cashback|rebate|rebat|voucher|baucar|cash back)\b/) && !lower.contains(/\b(?:discount|diskaun)\b/) {
                result.warnings.append("\(warning) · excluded voucher or rebate")
                continue
            }
            if lower.contains(/\b(?:cash|tunai|change|baki|visa|mastercard|payment|bayaran|paid|tendered|duitnow|balance|debit|credit|kad|points?|mata|ref|reference|member id|card|auth|receipt|resit|invoice|tel|phone|order no|saving[s]?)\b/)
                || lower.contains(/\d{1,4}[\/\-]\d{1,2}[\/\-]\d{2,4}|\d:\d{2}|\d{12,16}\s*$/) { continue }
            let subtotal = lower.contains(/^(?:sub[ -]?total|jumlah kecil|gross total|net subtotal)\b/)
            let tax = lower.contains(/\b(?:s\.?s\.?t|g\.?s\.?t|tax|cukai)\b/)
            let discount = lower.contains(/\b(?:discount|disc|diskaun|less|promo discount)\b/)
            let fee = lower.contains(/\b(?:service charge|svc chg|caj perkhidmatan|rounding|round off|pembundaran|pelarasan|packaging|bungkus fee|packing fee|delivery|penghantaran|tip[s]?|fee|surcharge)\b/)
            let total = lower.contains(/^(?:(?:grand|net[t]?|final|bill)\s*)?total\b|^(?:jumlah|amount due|amount payable|payable)\b/)
            let price = line.firstMatch(of: /(\d[\d,]*\.\d\d)\s*[\-)]?\s*(?:[A-Z]{1,2}|\*)?$/)
            guard let price, case .success(let value) = Money.parseBalance(String(price.1)) else {
                if line.contains(/(?i)\b(?:free|percuma)$/) && !ended {
                    result.items.append(Item(name: line, quantity: 1, unitSen: 0))
                } else if line.contains(/\d{2,}$|%$/) || subtotal || total || fee || tax || discount {
                    result.warnings.append("\(warning) · missing price or decimal")
                } else if !ended && !line.contains(/(?i)\b(?:qty|kuantiti|harga|description|seunit|unit price)\b/) { pending = [line] }
                continue
            }
            let label = String(line[..<price.range.lowerBound]).trimmingCharacters(in: CharacterSet(charactersIn: " :-+("))
            let negative = line.contains(/(?:[-(]\s*\d[\d,]*\.\d\d|\d\.\d\d\s*[-)])/)
            if tax || fee || discount || negative {
                let amount = (discount || negative) ? -value : value
                if discount && lower.contains(/\b(?:item|produk)\b/), !ended, let last = result.items.last, last.amountSen >= value {
                    result.items[result.items.count - 1].discountSen += value
                } else {
                    let included = tax && lower.contains(/\b(?:incl|included|inclusive|termasuk)\b/) && !lower.contains(/not incl/)
                    result.changes.append(Change(name: label.isEmpty ? "Discount" : label, amountSen: amount, included: included))
                    if negative && !discount && !fee { result.warnings.append("\(warning) · check adjustment") }
                }
                pending = []
            } else if subtotal {
                result.subtotalSen = value
                ended = true
            } else if total {
                if lower.contains(/\b(?:qty|kuantiti|items?)\b/) { continue }
                if lower.contains(/grand|payable|due|final|akhir/) { finals.insert(value) } else { candidates.insert(value) }
                ended = true
            } else if !ended {
                if !seen.insert(line).inserted { result.warnings.append("\(warning) · repeated item") }
                let parsed = ReceiptParser.items(in: pending + [line])
                pending = []
                guard let item = parsed.last, item.amountSen >= 0 else {
                    if let last = result.items.last, let qty = label.firstMatch(of: /(\d{1,3})\s*[xX@*]$/).flatMap({ Int($0.1) }),
                       qty > 1, value * qty == last.amountSen, last.quantity == 1 {
                        result.items[result.items.count - 1].quantity = qty
                        result.items[result.items.count - 1].unitSen = value
                    } else { result.warnings.append("\(warning) · missing item name") }
                    continue
                }
                var quantity = item.quantity ?? 1
                if let unit = label.firstMatch(of: /(\d[\d,]*\.\d\d)$/), let each = try? Money.parseBalance(String(unit.1)).get(),
                   each * quantity != value && !lower.contains(/\bkg\b/) { result.warnings.append("\(warning) · check unit price and quantity") }
                if item.amountSen % quantity != 0 {
                    result.warnings.append("\(warning) · indivisible line total, kept as one")
                    quantity = 1
                }
                result.items.append(Item(name: item.name, quantity: quantity, unitSen: item.amountSen / quantity))
            }
        }
        let amounts = finals.isEmpty ? candidates : finals
        if amounts.count == 1 { result.totalSen = amounts.first }
        else { result.warnings.append("Missing or conflicting totals. Enter the payable amount.") }
        let net = result.items.reduce(0) { $0 + $1.amountSen }
        if let subtotal = result.subtotalSen, subtotal != net, subtotal != result.items.reduce(0, { $0 + $1.quantity * $1.unitSen }) {
            result.warnings.append("Printed subtotal differs from items.")
        }
        if result.sum != result.totalSen, let total = result.totalSen {
            result.warnings.append("Items and charges differ from the total by \(Money.format(abs(result.sum - total))). Check included taxes and missing lines.")
        }
        return result
    }
}

extension SplitReceipt {
    /// Unknown people, tied matches and incomplete quantities stay untouched.
    static func propose(_ text: String, people: [String], items: [String], quantities: [Int]) -> [[Int]] {
        let empty = [Int](repeating: 0, count: people.count)
        var result = [[Int]](repeating: empty, count: items.count)
        let aliases = ["ais": "iced", "ice": "iced", "panas": "hot", "satu": "1", "one": "1", "dua": "2", "two": "2",
                       "tiga": "3", "three": "3", "empat": "4", "four": "4"]
        func words(_ value: String) -> [String] {
            value.lowercased().split { !$0.isLetter && !$0.isNumber }.map { aliases[String($0)] ?? String($0) }
        }
        let tokens = items.map { Set(words($0).filter { $0.count > 1 && Int($0) == nil }) }
        guard items.count == quantities.count else { return result }
        for sentence in text.lowercased().split(omittingEmptySubsequences: true, whereSeparator: { ".;\n".contains($0) }) {
            let all = Set(words(String(sentence)))
            let shared = !all.isDisjoint(with: ["shared", "share", "kongsi", "kongsikan"])
            var who = people.indices.filter { i in
                let name = words(people[i])
                return !name.isEmpty && all.isSuperset(of: name) || i == 0 && !all.isDisjoint(with: ["aku", "saya", "me", "i"])
            }
            if shared && !all.isDisjoint(with: ["everyone", "semua", "all"]) { who = Array(people.indices) }
            guard who.count == 1 || shared && Set(who.map { people[$0].lowercased() }).count == who.count else { continue }
            let phrases = String(sentence).replacing(/\b(?:and|dan|dengan)\b/, with: ",").split(separator: ",")
            for phrase in phrases {
                let keys = Set(words(String(phrase)))
                let scores = tokens.map { $0.intersection(keys).count }
                guard let best = scores.max(), best > 0, let line = scores.firstIndex(of: best), line == scores.lastIndex(of: best) else { continue }
                let count = keys.compactMap { Int($0) }.filter { (1...999).contains($0) }
                guard count.count <= 1 else { continue }
                for person in who { result[line][person] += count.first ?? 1 }
            }
        }
        for i in result.indices {
            let weights = result[i]
            if weights.reduce(0, +) != quantities[i] && !(quantities[i] == 1 && weights.max() == 1) { result[i] = empty }
        }
        return result
    }
}
