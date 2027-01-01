import Foundation

/// One TikTok PayLater plan read from screenshots. Ported to Kotlin; change both.
///
/// Text recognition can be wrong and still be sure of itself, so figures count only when they add up.
struct TikTokPlan: Equatable, Sendable {
    var name: String?
    /// The screen or Trekk's own limit cut the name short.
    var nameIsCut = false
    var purchased: Date?
    var tenure: Int
    var totalSen: Int
    /// Empty when no due date was shown.
    var schedule: [PayLaterInstalment] = []
    /// All instalments were seen, without a total to compare them with, and they aren't even.
    var amountsAreUnproven = false
    /// What the on-device model calls the purchase, when it can. The form falls back on `ProductName.short`.
    var shortName: String?

    /// Equal amounts and monthly dates, which the form works out by itself.
    var isRegular: Bool {
        guard let first = schedule.first else { return true }
        return schedule == PayLaterMath.schedule(total: totalSen, count: tenure, firstDue: first.dueDate)
    }

    /// Whether these can be the screenshots of a saved plan whose figures may be wrong.
    func mayBe(_ saved: PayLaterPurchase) -> Bool {
        tenure == saved.schedule.count || totalSen == saved.agreedTotalSen
            || purchased.map { Ledger.calendar.isDate($0, inSameDayAs: saved.purchaseDate) } == true
    }
}

enum TikTokProblem: String, Error, CaseIterable {
    case code = "One image shows a verification code, so nothing was read."
    case statement = "This is a monthly statement. Open the plan's Installment details instead."
    case nothing = "No TikTok PayLater plan was found in these screenshots."
    case noTop = "Choose the screenshots again, with the top of the plan's page."
    case amounts = "The amounts don't add up. Add screenshots of every instalment."
    case dates = "The due dates don't fit together. Add screenshots of every instalment."
    case otherPlan = "These screenshots are of another plan."
    case twoPlans = "One screenshot could belong to two plans. Choose the screenshots of one plan."
}

enum TikTokParser {
    /// One plan for each one found, in the order they were bought. `pages`: the text of each image.
    static func read(_ pages: [String]) -> Result<[TikTokPlan], TikTokProblem> {
        guard !pages.contains(where: NotificationFilter.isOTP) else { return .failure(.code) }
        var found: [Page] = [], sawStatement = false
        do {
            for text in pages {
                switch try page(text) {
                case .plan(let page): found.append(page)
                case .statement: sawStatement = true
                case .other: break
                }
            }
            guard !found.isEmpty else { return .failure(sawStatement ? .statement : .nothing) }
            return .success(try joined(found).map(plan).sorted { ($0.purchased ?? .distantPast, $0.name ?? "") < ($1.purchased ?? .distantPast, $1.name ?? "") })
        } catch { return .failure(error as? TikTokProblem ?? .nothing) }
    }

    // MARK: One image

    private struct MonthDay: Equatable { var month: Int, day: Int }
    private struct Row: Equatable { var sen: Int, due: MonthDay? }
    private struct Moment: Equatable { var day: Date, minute: Int? }
    private struct Page {
        var count: Int
        var total: Int?
        var bought: Moment?
        var name: String?
        /// From Order details, where it is never cut.
        var nameIsFull = false
        var rows: [Int: Row] = [:]

        /// The same for the same content, so that the order of the images doesn't matter.
        var order: String {
            let rows = rows.sorted { $0.key < $1.key }.map { String(format: "%02d %09d %02d%02d", $0.key, $0.value.sen, $0.value.due?.month ?? 0, $0.value.due?.day ?? 0) }
            return "\(bought?.day.timeIntervalSince1970 ?? 0) \(bought?.minute ?? 0) \(total ?? 0) \(rows.joined(separator: ",")) \(name ?? "")"
        }
    }
    private enum Kind { case plan(Page), statement, other }

    private static func page(_ text: String) throws -> Kind {
        let lines = text.split(whereSeparator: \.isNewline).prefix(200)
            .map { labelled($0.prefix(300).split(whereSeparator: \.isWhitespace).map(String.init)) }.filter { !$0.isEmpty }
        var count: Int?, page = Page(count: 0), last: Int?
        for (index, line) in lines.enumerated() {
            let next = index + 1 < lines.count ? lines[index + 1] : ""
            if let row = line.firstMatch(of: /(?i)^\W*(\d{1,2}) ?\/ ?(\d{1,2}) instal+ments?\b(.*)$/), let k = Int(row.1), let n = Int(row.2) {
                guard (1...60).contains(n), (1...n).contains(k), count == nil || count == n else { throw TikTokProblem.amounts }
                count = n
                last = nil
                // A row cut off by the edge of the screen has no amount and says nothing.
                guard let sen = amount(row.3) else { continue }
                if let old = page.rows[k], old.sen != sen { throw TikTokProblem.amounts }
                page.rows[k] = Row(sen: sen, due: page.rows[k]?.due)
                last = k
            } else if let due = line.firstMatch(of: /(?i)^\W*due date:? ([a-z]{3,9})\.? (\d{1,2})\b/), let k = last, let date = monthDay(due.1, due.2) {
                page.rows[k]?.due = date
                last = nil
            } else if let time = line.firstMatch(of: /(?i)^\W*(?:instal+ment|transaction) time (.+)$/) {
                page.bought = moment(time.1)
            } else if line.contains(/(?i)^\W*total amount\b/) {
                page.total = amount(line.replacing(/(?i)^\W*total amount/, with: "")) ?? amount(next)
            } else if line.contains(/(?i)^\W*tiktok paylater\W*$/) {
                page.total = amount(next)
            } else if let name = line.firstMatch(of: /(?i)^\W*order details (.+)$/) {
                page.name = String(name.1)
            } else if let tenor = line.firstMatch(of: /(?i)^\W*instal+ment tenor (\d{1,2})\b/), let n = Int(tenor.1), (1...60).contains(n) {
                guard count == nil || count == n else { throw TikTokProblem.amounts }
                count = n
            } else if let name = line.firstMatch(of: /(?i)^\W*product name (.+)$/) {
                let more = lines[(index + 1)...].prefix { !$0.contains(/(?i)^\W*(?:instal+ment tenor|transaction time|order number)\b/) }
                page.name = ([String(name.1)] + more).joined(separator: " ")
                page.nameIsFull = true
            }
        }
        if let count {
            page.count = count
            return .plan(page)
        }
        // "[3/12]" opens a line of a statement whose title has scrolled away.
        let isStatement = lines.contains { $0.contains(/(?i)^\W*(?:(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]* statement\W*$|total statement\b|statement period\b|\[\d{1,2}\/\d{1,2}\])/) }
        return isStatement ? .statement : .other
    }

    private static let labels = ["total amount", "tiktok paylater", "installment time", "transaction time", "order details", "product name", "installment tenor", "order number", "due date"]
        .map { $0.components(separatedBy: " ") }

    /// The line with its label as the page writes it: text recognition turns "amount" into "amnount". Figures are never corrected.
    private static func labelled(_ words: [String]) -> String {
        func means(_ word: String, _ label: String) -> Bool { word.lowercased() == label || EmailAddress.isOneSlip(Array(word.lowercased()), Array(label)) }
        guard words.count > 1 else { return words.first ?? "" }
        if words[0].contains("/"), means(words[1], "installment") { return ([words[0], "installment"] + words.dropFirst(2)).joined(separator: " ") }
        let label = labels.first { means(words[0], $0[0]) && means(words[1], $0[1]) }
        return ((label ?? Array(words.prefix(2))) + words.dropFirst(2)).joined(separator: " ")
    }

    /// An amount that stands alone, or nil. Android reads a large bold "RM" as "RIM" at times.
    private static func amount(_ text: some StringProtocol) -> Int? {
        guard let match = String(text).wholeMatch(of: /(?i)\W*R[il1|]?M ?(\d{1,3}(?:,\d{3})+\.\d{2}|\d+\.\d{2})\W*/),
              case .success(let sen) = Money.parse(String(match.1)) else { return nil }
        return sen
    }

    private static func monthDay(_ month: Substring, _ day: Substring) -> MonthDay? {
        let names = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        guard let index = names.firstIndex(of: month.prefix(3).lowercased()), let day = Int(day), (1...31).contains(day) else { return nil }
        return MonthDay(month: index + 1, day: day)
    }

    private static func date(_ year: Int, _ it: MonthDay) -> Date? {
        let parts = DateComponents(year: year, month: it.month, day: it.day)
        guard let date = Ledger.calendar.date(from: parts), Ledger.calendar.component(.day, from: date) == it.day else { return nil }
        return date
    }

    private static func moment(_ text: Substring) -> Moment? {
        guard let match = text.firstMatch(of: /(?i)^\W*([a-z]{3,9})\.? (\d{1,2}),? ?(\d{4})(?:,? ?(\d{1,2}):(\d{2}) ?([ap]m)?)?/),
              let it = monthDay(match.1, match.2), let year = Int(match.3), let day = date(year, it) else { return nil }
        guard let hour = match.4.flatMap({ Int($0) }), let minute = match.5.flatMap({ Int($0) }) else { return Moment(day: day, minute: nil) }
        let half = match.6?.lowercased()
        return Moment(day: day, minute: (half == nil ? hour : hour % 12 + (half == "pm" ? 12 : 0)) * 60 + minute)
    }

    // MARK: Images of one plan

    /// Pages that know when it was bought and the total come first, then those with a time; a scrolled page needs one it fits.
    private static func joined(_ pages: [Page]) throws -> [Page] {
        func tier(_ page: Page) -> Int { page.bought == nil ? 2 : page.total == nil ? 1 : 0 }
        var plans: [Page] = []
        for page in pages.sorted(by: { (tier($0), $0.order) < (tier($1), $1.order) }) {
            var fits = plans.indices.filter { agree(plans[$0], page) }
            // Nothing they share tells them apart: the sums may.
            if fits.count > 1 { fits = fits.filter { (try? amounts(merged(plans[$0], page))) != nil } }
            if fits.count > 1 { throw TikTokProblem.twoPlans }
            if let index = fits.first { plans[index] = merged(plans[index], page); continue }
            // Only the rows differ: one plan with a figure read wrongly, and not a second one.
            var heading = page
            heading.rows = [:]
            if plans.contains(where: { agree($0, heading) }) { throw TikTokProblem.amounts }
            plans.append(page)
        }
        return plans
    }

    private static func agree(_ a: Page, _ b: Page) -> Bool {
        func same<Value: Equatable>(_ x: Value?, _ y: Value?) -> Bool { x == nil || y == nil || x == y }
        return a.count == b.count && same(a.total, b.total) && same(a.bought?.day, b.bought?.day) && same(a.bought?.minute, b.bought?.minute)
            && a.rows.allSatisfy { k, row in b.rows[k].map { $0.sen == row.sen && same($0.due, row.due) } ?? true }
    }

    private static func merged(_ a: Page, _ b: Page) -> Page {
        var result = a
        result.total = a.total ?? b.total
        result.bought = a.bought?.minute == nil ? b.bought ?? a.bought : a.bought
        // The full name, else the longer of two cut ones.
        if let name = b.name, a.name == nil || (b.nameIsFull && !a.nameIsFull) || (a.nameIsFull == b.nameIsFull && name.count > a.name!.count) {
            result.name = name
            result.nameIsFull = b.nameIsFull
        }
        for (k, row) in b.rows { result.rows[k] = Row(sen: row.sen, due: a.rows[k]?.due ?? row.due) }
        return result
    }

    // MARK: The sums

    private static func plan(_ page: Page) throws -> TikTokPlan {
        if page.bought == nil && !page.rows.isEmpty { throw TikTokProblem.noTop }
        let sums = try amounts(page)
        let total = sums.reduce(0, +)
        let (name, isCut) = name(page.name)
        var plan = TikTokPlan(name: name, nameIsCut: isCut, purchased: page.bought?.day, tenure: page.count, totalSen: total,
                              amountsAreUnproven: page.total == nil && sums != PayLaterMath.split(total, into: page.count))
        if let bought = page.bought, let dates = try dates(page.rows.compactMapValues(\.due), count: page.count, after: bought.day) {
            plan.schedule = zip(sums, dates).enumerated().map { PayLaterInstalment(number: $0.offset + 1, dueDate: $0.element.1, amountSen: $0.element.0) }
        }
        return plan
    }

    /// Every instalment. Those that weren't seen are only worked out while the seen ones are what the total gives.
    private static func amounts(_ page: Page) throws -> [Int] {
        if page.rows.count == page.count {
            let all = (1...page.count).compactMap { page.rows[$0]?.sen }
            let sum = all.reduce(0, +)
            guard sum > 0, page.total == nil || page.total == sum else { throw TikTokProblem.amounts }
            return all
        }
        guard let total = page.total, total > 0 else { throw TikTokProblem.amounts }
        let parts = PayLaterMath.split(total, into: page.count)
        guard page.rows.allSatisfy({ parts[$0.key - 1] == $0.value.sen }) else { throw TikTokProblem.amounts }
        return parts
    }

    /// The screen shows no year. Nil when it showed no date at all.
    private static func dates(_ seen: [Int: MonthDay], count: Int, after bought: Date) throws -> [Date]? {
        guard let start = seen.keys.min(), let shown = seen[start], let day = seen.values.map(\.day).max() else { return nil }
        let calendar = Ledger.calendar
        // The first one, going back from the first that was seen: the next such date after the purchase.
        let month = (shown.month - start + 120) % 12 + 1
        let year = calendar.component(.year, from: bought)
        let first = (year...year + 1).compactMap { year -> Date? in
            guard start > 1 else { return date(year, shown) }
            guard let opening = date(year, MonthDay(month: month, day: 1)), let days = calendar.range(of: .day, in: .month, for: opening) else { return nil }
            return date(year, MonthDay(month: month, day: min(day, days.count)))
        }.first { $0 > bought }
        guard let first else { throw TikTokProblem.dates }
        func shows(_ date: Date, _ it: MonthDay) -> Bool { calendar.component(.month, from: date) == it.month && calendar.component(.day, from: date) == it.day }
        let monthly = PayLaterMath.monthlyDates(from: first, count: count)
        if seen.allSatisfy({ shows(monthly[$0.key - 1], $0.value) }) { return monthly }
        guard seen.count == count else { throw TikTokProblem.dates }
        // Not monthly: each one is the next such date after the one before it, and never most of a year later.
        var dates = [first]
        for k in 2...count {
            guard let it = seen[k], let before = dates.last, let limit = calendar.date(byAdding: .month, value: 6, to: before) else { throw TikTokProblem.dates }
            let year = calendar.component(.year, from: before)
            guard let next = (year...year + 1).compactMap({ date($0, it) }).first(where: { $0 > before }), next < limit else { throw TikTokProblem.dates }
            dates.append(next)
        }
        return dates
    }

    /// Without the arrow, "[Promo]" and the dots of a cut name, and short enough for Trekk.
    private static func name(_ text: String?) -> (String?, Bool) {
        guard let text else { return (nil, false) }
        var name = text.replacing(/[\s›>»]+$/, with: "").replacing(/(?i)^\W*promo\] ?/, with: "")
        var isCut = false
        if let dots = name.firstMatch(of: /\s*(?:\.{2,}|…).*$/) {
            name.removeSubrange(dots.range)
            isCut = true
        }
        if name.count > NameRules.maxLength {
            let short = name.prefix(NameRules.maxLength + 1)
            name = String(short.lastIndex(of: " ").map { short[..<$0] } ?? short.dropLast())
            isCut = true
        }
        name = name.trimmingCharacters(in: .whitespaces)
        return name.contains(where: \.isLetter) ? (name, isCut) : (nil, false)
    }
}
