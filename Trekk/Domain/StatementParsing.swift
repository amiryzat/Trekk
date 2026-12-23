import Foundation

/// One payment read from a statement. A suggestion: the user checks each one before it is saved.
struct StatementRow: Identifiable, Equatable, Sendable {
    var id: Int
    /// Start of the day in Kuala Lumpur.
    var date: Date
    var text: String
    var amountSen: Int
    var isIncoming = false
    /// Nothing on the statement said which way the money went.
    var isGuess = false
}

/// Reads any statement the same way: a line with a date, a description and an amount. It knows no bank's own format.
/// Ported to StatementParsing.kt; change both.
enum StatementParser {
    struct Result: Equatable, Sendable {
        var rows: [StatementRow] = []
        /// Lines with a description and an amount that no date belongs to.
        var undated = 0
    }

    private struct Amount { var sen: Int; var isIncoming: Bool? }
    private struct Line { var date: Date; var text: String; var amounts: [Amount]; var isBalance = false }

    // MARK: Patterns

    private struct Pattern: Sendable {
        let regex: NSRegularExpression
        init(_ pattern: String) { regex = try! NSRegularExpression(pattern: pattern, options: .caseInsensitive) }

        private func groups(_ match: NSTextCheckingResult, _ text: String) -> [String] {
            (0..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
        }
        func all(_ text: String) -> [[String]] {
            regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { groups($0, text) }
        }
        func start(_ text: String) -> [String]? {
            regex.firstMatch(in: text, options: .anchored, range: NSRange(text.startIndex..., in: text)).map { groups($0, text) }
        }
        func removed(from text: String) -> String {
            regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: " ")
        }
    }

    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    private static let malay = ["mac": 3, "mei": 5, "ogo": 8, "okt": 10, "dis": 12]
    private static let month = "(jan(?:uary|uari)?|feb(?:ruary|ruari)?|mac|mar(?:ch)?|apr(?:il)?|mei|may|june?|julai|july?|ogos?|aug(?:ust)?|sept?(?:ember)?|o[kc]t(?:ober)?|nov(?:ember)?|dis(?:ember)?|dec(?:ember)?)(?![a-z])"
    private static let numeric = Pattern(#"(?<![\d.])(\d{1,2})([/\-.])(\d{1,2})\2(\d{4}|\d{2})(?!\d)"#)
    private static let iso = Pattern(#"(?<!\d)(\d{4})([/\-])(\d{1,2})\2(\d{1,2})(?!\d)"#)
    // A two-digit year must not be the start of an amount or of a second date.
    private static let named = Pattern(#"(?<!\d)(\d{1,2})[\s\-/.]*"# + month + #"\.?(?:[\s\-/,.']*(\d{4}(?!\d)|\d{2}(?![\d.,:])(?!\s*[\-/]?\s*"# + month + ")))?")
    private static let monthFirst = Pattern("(?<![a-z])" + month + #"\.?\s+(\d{1,2}),?\s+(\d{4})(?!\d)"#)
    private static let dayMonth = Pattern(#"(\d{2})/(\d{2})(?=\s|$)"#)
    private static let monthYear = Pattern("(?<![a-z])" + month + #"\.?[\s\-/,']*(\d{4})(?!\d)"#)
    private static let weekday = Pattern(#"(?:mon|tues?|wed(?:nes)?|thu(?:rs)?|fri|sat(?:ur)?|sun)(?:day)?(?![a-z])[,.]?\s*"#)
    private static let time = Pattern(#"(?<![\d.])\d{1,2}(?::\d{2}(?::\d{2})?(?:\s*[ap]m\b)?|\.\d{2}\s*[ap]m\b)"#)
    private static let foreign = Pattern(#"\b(?:USD|SGD|EUR|GBP|AUD|NZD|JPY|CNY|HKD|TWD|KRW|THB|IDR|VND|PHP|INR|SAR|AED|CHF|CAD)\s?[\d,]+(?:\.\d+)?|(?<![\d.,])[\d,]+\.\d{2}\s?(?:USD|SGD|EUR|GBP|AUD|NZD|JPY|CNY|HKD|TWD|KRW|THB|IDR|VND|PHP|INR|SAR|AED|CHF|CAD)\b"#)
    private static let amount = Pattern(#"(?<![\w.,])(?:([+\-−–(])\s?)?(?:(RM|MYR)\s?)?([+\-−])?(\d{1,3}(?:,\d{3})+|\d+)(?:\.(\d{2}))?(?![\d%]|[.,]\d)(?:\s?(CR|DR)\b|([+\-−)]))?"#)
    private static let period = Pattern(#"statement|period|penyata|tempoh"#)
    private static let balance = Pattern(#"\b(?:opening|closing|beginning|ending|previous|available|ledger|current)\s+balance|balance\s*(?:b/?f|c/?f|brought|carried)|\bbaki\s+(?:awal|akhir|permulaan|penutup)"#)
    private static let summary = Pattern(#"\b(?:sub\s?-?total|grand total|total (?:debit|credit|deposit|withdrawal)s?|jumlah (?:debit|kredit))\b"#)
    /// Words that make a line without its own date part of the page, not a payment.
    private static let page = Pattern(#"\b(?:total|jumlah|balance|baki|statement|penyata|period|tempoh|due|limit|page|muka)\b"#)

    // MARK: Reading

    /// `text` has one row of the page per line and a form feed between pages.
    static func read(_ text: String, today: Date = .now) -> Result {
        let pages = text.components(separatedBy: "\u{0C}").map { page in
            page.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        let reference = yearReference(pages.flatMap { $0 }, today: today)
        var result = Result(), lines: [Line] = []

        // A date alone on its line belongs to the payments under it, or above it when the page starts with a payment.
        let cut = pages.map { $0.map { cutDates($0, reference: reference) } }
        let isBelow = datesAreBelow(cut.flatMap { $0 })

        for page in cut {
            var header: Date?, waiting: (date: Date, text: String)?, more = 0
            for (index, line) in page.enumerated() {
                let amounts = self.amounts(line.rest), text = description(line.rest)
                let hasLetters = text.contains(where: \.isLetter)
                if amounts.isEmpty {
                    if let date = line.date {
                        header = hasLetters ? header : date
                        waiting = text.count(where: \.isLetter) > 2 ? (date, text) : nil
                        more = 0
                    } else if hasLetters, text.count <= 40, !isPageText(text) {
                        // The rest of a description often runs on under its first line.
                        if let first = waiting { waiting = (first.date, first.text + " " + text) }
                        else if more > 0 { lines[lines.count - 1].text += (lines[lines.count - 1].text.isEmpty ? "" : " ") + text; more -= 1 }
                    } else { more = 0 }
                    continue
                }
                defer { waiting = nil }
                more = 0
                if !balance.all(line.rest).isEmpty {
                    lines.append(Line(date: line.date ?? .distantPast, text: text, amounts: amounts, isBalance: true))
                    continue
                }
                if !summary.all(line.rest).isEmpty || NotificationFilter.isOTP(line.rest) { continue }
                if let date = line.date, line.startsWithDate || !isPageText(line.rest) {
                    lines.append(Line(date: date, text: text, amounts: amounts))
                    more = 2
                } else if line.date == nil, !isPageText(line.rest) {
                    let below = isBelow && index + 1 < page.count && page[index + 1].isDateOnly ? page[index + 1].date : nil
                    if let waiting { lines.append(Line(date: waiting.date, text: (waiting.text + " " + text).trimmingCharacters(in: .whitespaces), amounts: amounts)); more = 2 }
                    else if hasLetters {
                        if let date = isBelow ? below : header { lines.append(Line(date: date, text: text, amounts: amounts)) } else { result.undated += 1 }
                    }
                }
            }
        }
        result.rows = rows(lines)
        return result
    }

    private static func isPageText(_ text: String) -> Bool { !page.all(text).isEmpty }

    private static func description(_ text: String) -> String {
        amount.regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed().reduce(into: text) { result, match in
            guard let range = Range(match.range, in: result), isAmount(match, in: text) else { return }
            result.replaceSubrange(range, with: " ")
        }
        .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        .trimmingCharacters(in: CharacterSet(charactersIn: " -–−|:;,.*/()").union(.whitespaces))
    }

    /// Plain whole numbers are references, not amounts.
    private static func isAmount(_ match: NSTextCheckingResult, in text: String) -> Bool {
        match.range(at: 2).location != NSNotFound || match.range(at: 5).location != NSNotFound
    }

    private static func amounts(_ text: String) -> [Amount] {
        amount.all(text).compactMap { g in
            guard !g[2].isEmpty || !g[5].isEmpty else { return nil }
            let digits = g[4].filter { $0 != "," }
            guard digits.count <= 10, let ringgit = Int(digits), let sen = Int(g[5].isEmpty ? "0" : g[5]) else { return nil }
            let signs = [g[1], g[3], g[6].uppercased(), g[7]].filter { !$0.isEmpty }
            let incoming: Bool? = signs.isEmpty ? nil : signs.allSatisfy { $0 == "+" || $0 == "CR" }
            return Amount(sen: ringgit * 100 + sen, isIncoming: incoming)
        }
    }

    /// Which number is the payment, and which way it went. A running balance proves both.
    private static func rows(_ lines: [Line]) -> [StatementRow] {
        func signed(_ a: Amount) -> Int { a.isIncoming == false ? -a.sen : a.sen }
        func balanceAfter(_ i: Int) -> Int? {
            guard lines.indices.contains(i), lines[i].isBalance || lines[i].amounts.count > 1 else { return nil }
            return lines[i].amounts.last.map(signed)
        }
        /// `step` -1: the oldest payment is first. 1: the newest is.
        func proven(_ i: Int, _ step: Int) -> (amount: Amount, isIncoming: Bool)? {
            guard !lines[i].isBalance, let after = balanceAfter(i), let before = balanceAfter(i + step) else { return nil }
            for a in lines[i].amounts.dropLast().reversed() where a.sen > 0 && abs(after - before) == a.sen { return (a, after > before) }
            return nil
        }
        let payments = lines.indices.filter { !lines[$0].isBalance }
        let oldestFirst = payments.count { proven($0, -1) != nil }, newestFirst = payments.count { proven($0, 1) != nil }
        let step = oldestFirst >= newestFirst ? -1 : 1
        let hasBalance = max(oldestFirst, newestFirst) > 0 || payments.allSatisfy { lines[$0].amounts.count > 1 }
        // Card statements only mark what comes in.
        let marksIncoming = payments.contains { i in lines[i].amounts.contains { $0.isIncoming == true } }

        var rows: [StatementRow] = []
        for i in payments {
            let line = lines[i], proof = proven(i, step)
            let candidates = hasBalance && line.amounts.count > 1 ? line.amounts.dropLast() : line.amounts[...]
            guard let amount = proof?.amount ?? candidates.last(where: { $0.sen > 0 }), amount.sen <= Money.maxSen else { continue }
            let known = amount.isIncoming ?? proof?.isIncoming
            rows.append(StatementRow(id: rows.count, date: line.date, text: line.text, amountSen: amount.sen,
                                     isIncoming: known ?? false, isGuess: known == nil && !marksIncoming))
        }
        return rows
    }

    // MARK: Dates

    private struct Cut { var date: Date?; var startsWithDate: Bool; var rest: String
        var isDateOnly: Bool { date != nil && !rest.contains { $0.isLetter || $0.isNumber } }
    }

    private static func datesAreBelow(_ lines: [Cut]) -> Bool {
        guard let first = lines.firstIndex(where: { $0.date == nil && !amounts($0.rest).isEmpty && !isPageText($0.rest) && description($0.rest).contains(where: \.isLetter) }),
              lines.indices.contains(first + 1), !lines[...first].contains(where: { $0.date != nil }) else { return false }
        return lines[first + 1].isDateOnly
    }

    /// Takes the dates and times out of a line. Of a posting and a transaction date, the earlier one is kept.
    private static func cutDates(_ line: String, reference: Date) -> Cut {
        var rest = line, dates: [Date] = []
        if let day = weekday.start(rest) { rest.removeFirst(day[0].count) }
        while dates.count < 2, let (date, length) = leadingDate(rest, reference: reference) {
            dates.append(date)
            rest = String(rest.dropFirst(length)).trimmingCharacters(in: CharacterSet(charactersIn: " ,|").union(.whitespaces))
        }
        let starts = !dates.isEmpty
        if !starts, let date = fullDates(rest).first { dates.append(date) }
        for pattern in [numeric, iso, monthFirst] { rest = pattern.removed(from: rest) }
        for found in named.all(rest) where !found[3].isEmpty { rest = rest.replacingOccurrences(of: found[0], with: " ") }
        rest = foreign.removed(from: time.removed(from: rest)).trimmingCharacters(in: .whitespaces)
        return Cut(date: dates.min(), startsWithDate: starts, rest: rest)
    }

    private static func leadingDate(_ text: String, reference: Date) -> (Date, Int)? {
        if let g = numeric.start(text), let d = date(g[4], g[3], g[1]) { return (d, g[0].count) }
        if let g = iso.start(text), let d = date(g[1], g[3], g[4]) { return (d, g[0].count) }
        if let g = monthFirst.start(text), let d = date(g[3], g[1], g[2]) { return (d, g[0].count) }
        if let g = named.start(text) {
            if !g[3].isEmpty, isYear(g[3], reference), let d = date(g[3], g[2], g[1]) { return (d, g[0].count) }
            // "12 Dec 99 SPEED": the number belongs to the name.
            let short = g[3].isEmpty ? g[0].count : g[0].count - g[3].count
            if let d = latest(g[2], g[1], before: reference) { return (d, short) }
        }
        if let g = dayMonth.start(text), let d = latest(g[2], g[1], before: reference) { return (d, g[0].count) }
        return nil
    }

    private static func isYear(_ text: String, _ reference: Date) -> Bool {
        guard text.count == 2, let year = Int(text) else { return true }
        let now = Ledger.calendar.component(.year, from: reference) - 2000
        return (now - 10...now + 1).contains(year)
    }

    private static func fullDates(_ text: String) -> [Date] {
        numeric.all(text).compactMap { date($0[4], $0[3], $0[1]) } + iso.all(text).compactMap { date($0[1], $0[3], $0[4]) }
            + named.all(text).filter { $0[3].count == 4 }.compactMap { date($0[3], $0[2], $0[1]) }
            + monthFirst.all(text).compactMap { date($0[3], $0[1], $0[2]) }
    }

    private static func date(_ year: String, _ month: String, _ day: String) -> Date? {
        let key = String(month.lowercased().prefix(3))
        guard var y = Int(year), let d = Int(day), let m = Int(month) ?? malay[key] ?? months.firstIndex(of: key).map({ $0 + 1 }) else { return nil }
        if year.count == 2 { y += 2000 }
        guard (2000...2100).contains(y), (1...12).contains(m), d >= 1 else { return nil }
        guard let date = Ledger.calendar.date(from: DateComponents(year: y, month: m, day: d)),
              Ledger.calendar.component(.day, from: date) == d else { return nil }
        return date
    }

    /// The last time this day and month came round.
    private static func latest(_ month: String, _ day: String, before reference: Date) -> Date? {
        let year = Ledger.calendar.component(.year, from: reference)
        return (0..<9).lazy.compactMap { date(String(year - $0), month, day) }.first { $0 <= reference }
    }

    /// The end of the period a statement says it covers, else the latest date on it, else today.
    private static func yearReference(_ lines: [String], today: Date) -> Date {
        func dates(_ line: String) -> [Date] {
            let full = fullDates(line)
            if !full.isEmpty { return full }
            return monthYear.all(line).compactMap { g in
                date(g[2], g[1], "1").flatMap { Ledger.calendar.dateInterval(of: .month, for: $0)?.end.addingTimeInterval(-1) }
            }
        }
        let past = lines.filter { !period.all($0).isEmpty }.flatMap(dates).filter { $0 <= today }.max()
        return past ?? lines.flatMap(dates).filter { $0 <= today }.max() ?? today
    }

    // MARK: Already in Trekk

    /// Rows that look like something already recorded: the same account and amount, at most a day apart. Each record
    /// explains one row, so two equal payments on a statement aren't both taken for the one in Trekk.
    static func known(_ rows: [StatementRow], in transactions: [Transaction], accountID: UUID) -> Set<Int> {
        var left = transactions.filter { $0.status != .discarded && ($0.accountID == accountID || $0.destinationAccountID == accountID) && $0.amountSen != nil && $0.occurredAt != nil }
        var known = Set<Int>()
        for distance in 0...1 {
            for row in rows where !known.contains(row.id) {
                guard let match = left.firstIndex(where: { t in
                    guard t.amountSen == row.amountSen, let at = t.occurredAt else { return false }
                    let incoming: Bool? = switch t.type {
                    case .income, .refund, .balanceIncrease: true
                    case .expense, .balanceDecrease: false
                    case .transfer: t.accountID != accountID
                    case nil: nil
                    }
                    guard row.isGuess || incoming == nil || incoming == row.isIncoming else { return false }
                    let days = Ledger.calendar.dateComponents([.day], from: row.date, to: Ledger.calendar.startOfDay(for: at)).day ?? 9
                    return abs(days) == distance
                }) else { continue }
                left.remove(at: match)
                known.insert(row.id)
            }
        }
        return known
    }
}
