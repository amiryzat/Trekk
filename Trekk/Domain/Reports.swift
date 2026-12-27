import Foundation

// Reports and the Monthly Report. Ported to Android in `domain/Reports.kt`; change both, words included.

/// A week, month, year or chosen days, in Kuala Lumpur time. `end` is the first moment after it.
struct ReportPeriod: Hashable, Sendable {
    enum Kind: String, CaseIterable, Sendable {
        case week = "Week", month = "Month", year = "Year", dates = "Dates"

        fileprivate var component: Calendar.Component {
            switch self { case .week: .weekOfYear; case .month: .month; case .year: .year; case .dates: .day }
        }
    }

    let kind: Kind
    let start: Date
    let end: Date

    init(_ kind: Kind, containing date: Date) {
        let interval = Ledger.calendar.dateInterval(of: kind.component, for: date)
        self.init(kind: kind, start: interval?.start ?? date, end: interval?.end ?? date)
    }

    /// Both days are included, in either order.
    init(from: Date, to: Date) {
        let calendar = Ledger.calendar
        let last = calendar.startOfDay(for: max(from, to))
        self.init(kind: .dates, start: calendar.startOfDay(for: min(from, to)), end: calendar.date(byAdding: .day, value: 1, to: last) ?? last)
    }

    private init(kind: Kind, start: Date, end: Date) { self.kind = kind; self.start = start; self.end = end }

    var days: Int { Ledger.calendar.dateComponents([.day], from: start, to: end).day ?? 0 }
    var lastDay: Date { Ledger.calendar.date(byAdding: .day, value: -1, to: end) ?? start }

    func contains(_ date: Date?) -> Bool { date.map { $0 >= start && $0 < end } ?? false }

    /// The period `count` later, or earlier when negative. Chosen days move by their own length.
    func moved(by count: Int) -> ReportPeriod {
        func add(_ value: Int, _ part: Calendar.Component, to date: Date) -> Date { Ledger.calendar.date(byAdding: part, value: value, to: date) ?? date }
        if kind == .dates { return ReportPeriod(kind: .dates, start: add(count * days, .day, to: start), end: add(count * days, .day, to: end)) }
        return ReportPeriod(kind, containing: add(count, kind.component, to: start))
    }

    /// What to compare: this period with the one before. While it is still running, only the days so far, with the same
    /// number of days from the start of the one before.
    func comparison(today: Date) -> (now: ReportPeriod, before: ReportPeriod) {
        let calendar = Ledger.calendar
        let before = moved(by: -1)
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: today)),
              start < tomorrow, tomorrow < end else { return (self, before) }
        let now = ReportPeriod(kind: .dates, start: start, end: tomorrow)
        let until = calendar.date(byAdding: .day, value: now.days, to: before.start) ?? before.end
        return (now, until < before.end ? ReportPeriod(kind: .dates, start: before.start, end: until) : before)
    }

    var title: String {
        switch kind {
        case .month: Self.text(start, "MMMM yyyy")
        case .year: Self.text(start, "yyyy")
        case .week, .dates: days == 1 ? Self.text(start, "d MMM yyyy") : Self.text(start, Self.text(start, "yyyy") == Self.text(lastDay, "yyyy") ? "d MMM" : "d MMM yyyy") + " – " + Self.text(lastDay, "d MMM yyyy")
        }
    }

    /// The same words on both apps, whatever language the phone is set to.
    static func text(_ date: Date, _ pattern: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = Ledger.timeZone
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }
}

/// What a line of a report stands for. The rows behind it are looked up again, so an edit shows at once.
enum ReportKey: Hashable, Sendable { case category(UUID?), account(UUID?), shop(String) }

struct ReportLine: Identifiable, Equatable, Sendable {
    let id: ReportKey
    let name: String
    /// Net spending: refunds taken off.
    let spendingSen: Int
    var incomeSen = 0
    let count: Int
}

struct ReportSection: Equatable, Sendable {
    let title: String
    let lines: [Line]
    struct Line: Equatable, Sendable { let label: String; let value: String }
}

struct Report: Sendable {
    let period: ReportPeriod
    /// Every confirmed row in the period, newest first, also transfers and rows left out of the totals.
    let rows: [Transaction]
    let totals: MonthTotals
    let compared: (now: ReportPeriod, before: ReportPeriod)
    let soFar: MonthTotals
    /// Nil when nothing was recorded then.
    let before: MonthTotals?
    /// Together they are exactly the spending total.
    let categories: [ReportLine]
    /// The same for what came in.
    let incomeCategories: [ReportLine]
    let accounts: [ReportLine]
    let shops: [ReportLine]
    let biggest: [Transaction]
    /// Net spending per day, or per month for a long period. Every day is there, also the empty ones.
    let bars: [DailySpend]
    /// Income for the same days or months.
    let incomeBars: [DailySpend]
    /// The categories in each bar, by name.
    let barParts: [[String: Int]]
    let incomeBarParts: [[String: Int]]
    let barsAreMonths: Bool
    let cashIn: [DailySpend]
    let cashOut: [DailySpend]
    var cashInSen: Int { cashIn.reduce(0) { $0 + $1.amountSen } }
    var cashOutSen: Int { cashOut.reduce(0) { $0 + $1.amountSen } }
    var cashFlowSen: Int { cashInSen - cashOutSen }

    var leftSen: Int { totals.incomeSen - totals.spendingSen }

    static let shopCount = 10
    static let biggestCount = 5
    static let uncategorised = "Uncategorised"

    init(_ period: ReportPeriod, transactions: [Transaction], accounts: [Account], categories: [Category], today: Date) {
        let confirmed = transactions.filter { $0.status == .confirmed }
        let rows = confirmed.filter { period.contains($0.occurredAt) }.sorted { ($0.occurredAt!, $0.id.uuidString) > ($1.occurredAt!, $1.id.uuidString) }
        self.period = period
        self.rows = rows
        totals = Self.totals(rows)
        let compared = period.comparison(today: today)
        self.compared = compared
        soFar = Self.totals(confirmed.filter { compared.now.contains($0.occurredAt) })
        let earlier = confirmed.filter { compared.before.contains($0.occurredAt) }
        before = earlier.isEmpty ? nil : Self.totals(earlier)

        let categoryNames = Dictionary(categories.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        let accountNames = Dictionary(accounts.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        func category(_ t: Transaction) -> (ReportKey, String) {
            let id = t.categoryID.flatMap { categoryNames[$0] == nil ? nil : $0 }
            return (.category(id), id.flatMap { categoryNames[$0] } ?? Self.uncategorised)
        }
        self.categories = Self.lines(rows.filter { $0.spendingSen != 0 }, by: category)
        incomeCategories = Self.lines(rows.filter { $0.incomeSen != 0 }, by: category)
        self.accounts = Self.lines(rows.filter { $0.spendingSen != 0 || $0.incomeSen != 0 }) { t in
            let id = t.accountID.flatMap { accountNames[$0] == nil ? nil : $0 }
            return (.account(id), id.flatMap { accountNames[$0] } ?? "Unknown account")
        }
        shops = Array(Self.lines(rows.filter { $0.spendingSen != 0 }) { t in
            t.shop.map { (.shop($0.key), $0.name) }
        }.filter { $0.spendingSen > 0 }.prefix(Self.shopCount))
        biggest = Array(rows.filter { $0.spendingSen > 0 }
            .sorted { $0.spendingSen == $1.spendingSen ? $0.occurredAt! > $1.occurredAt! : $0.spendingSen > $1.spendingSen }.prefix(Self.biggestCount))

        let calendar = Ledger.calendar, step: Calendar.Component = period.days > 62 ? .month : .day
        barsAreMonths = step == .month
        var net: [Date: MonthTotals] = [:], spentOn: [Date: [String: Int]] = [:], earnedFrom: [Date: [String: Int]] = [:]
        for t in rows where t.spendingSen != 0 || t.incomeSen != 0 {
            let day = calendar.dateInterval(of: step, for: t.occurredAt!)!.start
            net[day, default: MonthTotals(spendingSen: 0, incomeSen: 0)].spendingSen += t.spendingSen
            net[day]!.incomeSen += t.incomeSen
            if t.spendingSen != 0 { spentOn[day, default: [:]][category(t).1, default: 0] += t.spendingSen }
            if t.incomeSen != 0 { earnedFrom[day, default: [:]][category(t).1, default: 0] += t.incomeSen }
        }
        var bars: [DailySpend] = [], incomeBars: [DailySpend] = [], day = calendar.dateInterval(of: step, for: period.start)?.start ?? period.start
        while day < period.end, let next = calendar.date(byAdding: step, value: 1, to: day) {
            bars.append(DailySpend(day: day, amountSen: net[day]?.spendingSen ?? 0))
            incomeBars.append(DailySpend(day: day, amountSen: net[day]?.incomeSen ?? 0))
            day = next
        }
        self.bars = bars
        self.incomeBars = incomeBars
        barParts = bars.map { spentOn[$0.day] ?? [:] }
        incomeBarParts = bars.map { earnedFrom[$0.day] ?? [:] }
        let grouped = Dictionary(grouping: rows) { calendar.dateInterval(of: step, for: $0.occurredAt!)!.start }
        cashIn = bars.map { DailySpend(day: $0.day, amountSen: grouped[$0.day]?.reduce(0) { $0 + $1.cashInSen } ?? 0) }
        cashOut = bars.map { DailySpend(day: $0.day, amountSen: grouped[$0.day]?.reduce(0) { $0 + $1.cashOutSen } ?? 0) }
    }

    static func totals(_ rows: [Transaction]) -> MonthTotals {
        MonthTotals(spendingSen: rows.reduce(0) { $0 + $1.spendingSen }, incomeSen: rows.reduce(0) { $0 + $1.incomeSen })
    }

    /// Most spent first. The name is the newest row's, because `rows` starts with the newest.
    private static func lines(_ rows: [Transaction], by key: (Transaction) -> (ReportKey, String)?) -> [ReportLine] {
        var groups: [ReportKey: (name: String, rows: [Transaction])] = [:]
        for t in rows { if let (id, name) = key(t) { groups[id, default: (name, [])].rows.append(t) } }
        return groups.map { id, group in
            let sum = totals(group.rows)
            return ReportLine(id: id, name: group.name, spendingSen: sum.spendingSen, incomeSen: sum.incomeSen, count: group.rows.count)
        }.sorted { ($1.spendingSen, $1.incomeSen, $0.name) < ($0.spendingSen, $0.incomeSen, $1.name) }
    }

    /// The rows a line adds up.
    func rows(for key: ReportKey, accounts: [Account], categories: [Category]) -> [Transaction] {
        rows.filter { t in
            switch key {
            case .category(let id?): t.spendingSen != 0 && t.categoryID == id
            case .category(nil): t.spendingSen != 0 && !categories.contains { $0.id == t.categoryID }
            case .account(let id?): (t.spendingSen != 0 || t.incomeSen != 0) && t.accountID == id
            case .account(nil): (t.spendingSen != 0 || t.incomeSen != 0) && !accounts.contains { $0.id == t.accountID }
            case .shop(let name): t.spendingSen != 0 && t.shop?.key == name
            }
        }
    }

    /// Spending under a category by its subcategories. Empty when no row has one.
    static func details(_ rows: [Transaction], in category: Category) -> [CategorySpend] {
        var totals: [String: Int] = [:], names: [CategoryPick: String] = [:]
        for t in rows {
            let pick = CategoryPick(category.id, t.extra)
            let name = names[pick] ?? category.subcategory(of: pick)?.name ?? ""
            names[pick] = name
            totals[name, default: 0] += t.spendingSen
        }
        guard totals.contains(where: { !$0.key.isEmpty }) else { return [] }
        return totals.filter { $0.value != 0 }.map { CategorySpend(name: $0.key.isEmpty ? "No subcategory" : $0.key, amountSen: $0.value) }
            .sorted { ($1.amountSen, $0.name) < ($0.amountSen, $1.name) }
    }

    /// "RM20.00 more than 1 Nov – 23 Nov 2026".
    func change(_ now: Int, _ earlier: Int) -> String {
        if now == earlier { return "The same as \(compared.before.title)" }
        return "\(Money.format(abs(now - earlier))) \(now > earlier ? "more" : "less") than \(compared.before.title)"
    }

    /// "+12%", or nil when there is nothing to compare with.
    static func percent(_ now: Int, _ earlier: Int?) -> String? {
        guard let earlier, earlier > 0 else { return nil }
        let change = (Double(now - earlier) / Double(earlier) * 100).rounded()
        return change > 999 ? "+999%" : change > 0 ? "+\(Int(change))%" : change < 0 ? "\(Int(max(change, -999)))%" : "0%"
    }

    /// The summary as plain lines, for the PDF. Long lists end in one line for the rest, so it fits on two pages.
    var summary: [ReportSection] {
        func section(_ title: String, _ lines: [ReportLine], limit: Int, _ value: (ReportLine) -> String) -> ReportSection {
            var out = lines.prefix(limit).map { ReportSection.Line(label: $0.name, value: value($0)) }
            let rest = lines.dropFirst(limit)
            if !rest.isEmpty { out.append(.init(label: "\(rest.count) more", value: Money.format(rest.reduce(0) { $0 + $1.spendingSen }))) }
            return ReportSection(title: title, lines: out)
        }
        var figures = [ReportSection.Line(label: "Spent", value: Money.format(totals.spendingSen)), .init(label: "Earned", value: Money.format(totals.incomeSen)),
                       .init(label: "Left", value: Money.format(leftSen))]
        if let before {
            figures.append(.init(label: "Spending", value: change(soFar.spendingSen, before.spendingSen)))
            figures.append(.init(label: "Income", value: change(soFar.incomeSen, before.incomeSen)))
        }
        return [ReportSection(title: "Overview", lines: figures),
                section("Spending by category", categories, limit: 12) { Money.format($0.spendingSen) },
                section("Spending by account", accounts, limit: 8) { Money.format($0.spendingSen) },
                section("Top shops", shops, limit: Self.shopCount) { Money.format($0.spendingSen) },
                ReportSection(title: "Biggest payments", lines: biggest.map {
                    .init(label: "\(ReportPeriod.text($0.occurredAt!, "d MMM"))  \($0.merchant ?? $0.note ?? "Expense")", value: Money.format($0.spendingSen))
                })].filter { !$0.lines.isEmpty }
    }

    /// "Trekk 2026-12-01 to 2026-12-31".
    var fileName: String { "Trekk \(ReportPeriod.text(period.start, "yyyy-MM-dd")) to \(ReportPeriod.text(period.lastDay, "yyyy-MM-dd"))" }
}

// MARK: - Monthly Report

/// One part of the health score. No points: there is nothing to measure it with, so it doesn't count.
struct HealthPart: Identifiable, Equatable, Sendable {
    let title: String
    let weight: Int
    let points: Int?
    /// The figures behind it, or what is missing.
    let figures: String
    let rule: String
    var id: String { title }
}

struct CategoryChange: Identifiable, Equatable, Sendable {
    let id: UUID?
    let name: String
    let nowSen: Int
    let beforeSen: Int
    var changeSen: Int { nowSen - beforeSen }
}

struct BudgetOutcome: Identifiable, Equatable, Sendable {
    let id: UUID
    let name: String
    let limitSen: Int
    let spentSen: Int
    var kept: Bool { spentSen <= limitSen }
}

/// How one finished month went. Everything comes from the records, so the same records always give the same report.
struct MonthlyReport: Sendable {
    let report: Report
    /// Biggest change first.
    let changes: [CategoryChange]
    let budgets: [BudgetOutcome]
    /// Weekly, daily and other budgets aren't checked here.
    let otherBudgets: Int
    let billCount: Int
    let billsPaid: Int
    let billsSen: Int
    let billsPaidSen: Int
    let parts: [HealthPart]
    /// 0 to 100. Nil with fewer than `partsNeeded` parts to go by.
    let score: Int?

    static let partsNeeded = 2

    /// The months that can be reported on: from the first record's to the last finished one. Oldest first.
    static func months(_ transactions: [Transaction], today: Date) -> [ReportPeriod] {
        guard let first = transactions.filter({ $0.status == .confirmed }).compactMap(\.occurredAt).min() else { return [] }
        var month = ReportPeriod(.month, containing: first), out: [ReportPeriod] = []
        while month.end <= today { out.append(month); month = month.moved(by: 1) }
        return out
    }

    init(_ month: ReportPeriod, transactions: [Transaction], accounts: [Account], categories: [Category], budgets: [Budget],
         subscriptions: [Subscription], ledger: PayLaterLedger, plansInBills: Set<UUID>, today: Date) {
        let report = Report(month, transactions: transactions, accounts: accounts, categories: categories, today: today)
        self.report = report
        let earlier = Report(month.moved(by: -1), transactions: transactions, accounts: accounts, categories: categories, today: today)
        let now = Dictionary(uniqueKeysWithValues: report.categories.map { ($0.id, $0) }), old = Dictionary(uniqueKeysWithValues: earlier.categories.map { ($0.id, $0) })
        changes = report.before == nil ? [] : Set(now.keys).union(old.keys).map { key in
            let line = (now[key] ?? old[key])!
            let id: UUID? = if case .category(let id) = key { id } else { nil }
            return CategoryChange(id: id, name: line.name, nowSen: now[key]?.spendingSen ?? 0, beforeSen: old[key]?.spendingSen ?? 0)
        }.filter { $0.changeSen != 0 }.sorted { (abs($1.changeSen), $0.name) < (abs($0.changeSen), $1.name) }

        // Only budgets that existed then. Their limits are the ones set now: older ones aren't kept.
        let existing = budgets.filter { $0.createdAt < month.end }
        let monthly = existing.filter { $0.extra.period == .monthly }
        otherBudgets = existing.count - monthly.count
        self.budgets = monthly.map { budget in
            let name = budget.categoryID.map { id in categories.first { $0.id == id }?.name ?? "Deleted category" } ?? "Overall budget"
            return BudgetOutcome(id: budget.id, name: name, limitSen: budget.limitSen,
                                 spentSen: BudgetPlan.status(of: budget, on: month.start, transactions: report.rows).spentSen)
        }.sorted { ($0.name, $0.id.uuidString) < ($1.name, $1.id.uuidString) }

        let bills = BillsMonth(containing: month.start, subscriptions: subscriptions, transactions: transactions)
        let due = ledger.lines.filter { month.contains($0.dueDate) }
        let plans = due.filter { plansInBills.contains($0.purchaseID) }
        billCount = bills.bills.count + plans.count
        billsPaid = bills.bills.filter(\.isPaid).count + plans.filter { $0.remainingSen == 0 }.count
        billsSen = bills.totalSen + plans.reduce(0) { $0 + $1.amountSen }
        billsPaidSen = bills.paidSen + plans.reduce(0) { $0 + $1.paidSen }

        parts = Self.parts(month, totals: report.totals, budgets: self.budgets, dueSen: due.reduce(0) { $0 + $1.amountSen },
                           transactions: transactions, accounts: accounts)
        score = Self.score(parts)
    }

    static func score(_ parts: [HealthPart]) -> Int? {
        let counted = parts.filter { $0.points != nil }
        guard counted.count >= partsNeeded else { return nil }
        let weight = counted.reduce(0) { $0 + $1.weight }
        return (counted.reduce(0) { $0 + $1.weight * $1.points! } * 2 + weight) / (weight * 2)
    }

    private static func parts(_ month: ReportPeriod, totals: MonthTotals, budgets: [BudgetOutcome], dueSen: Int,
                              transactions: [Transaction], accounts: [Account]) -> [HealthPart] {
        func points(_ value: Int) -> Int { min(max(value, 0), 100) }
        let income = totals.incomeSen, kept = income - totals.spendingSen
        let noIncome = "No income was recorded."

        // Money at the end of the month against the daily spending of up to three months.
        var cover: (points: Int?, text: String) = (nil, "Not enough days of spending yet: it needs four weeks.")
        let from = month.moved(by: -2).start
        if let first = transactions.filter({ $0.status == .confirmed }).compactMap(\.occurredAt).min() {
            let days = ReportPeriod(from: max(first, from), to: month.lastDay).days
            let spent = transactions.reduce(0) { sum, t in
                guard let at = t.occurredAt, at >= from, at < month.end else { return sum }
                return sum + t.spendingSen
            }
            let holding = accounts.filter { $0.provider != .paylater && $0.provider != .creditCard && $0.extra.leftOutOfNetWorth != true }
            let balances = holding.map { NetWorth.balanceSen($0, before: month.end, transactions: transactions) }
            if days >= 28, spent > 0 {
                if holding.isEmpty { cover.text = "There is no bank, cash or e-wallet account." }
                else if balances.contains(where: { $0 == nil }) { cover.text = "Your balance at the end of the month isn't known, because a balance was set after it." }
                else {
                    let cash = balances.reduce(0) { $0 + $1! }, covered = max(cash, 0) * days / spent
                    cover = (points(covered * 100 / 90), "\(Money.format(cash)) at the end of the month covered \(covered) day\(covered == 1 ? "" : "s") at \(Money.format(spent / days)) a day.")
                }
            }
        }

        let won = budgets.filter(\.kept).count
        return [
            HealthPart(title: "Spent less than earned", weight: 30, points: income > 0 ? points(kept * 500 / income) : nil,
                       figures: income <= 0 ? noIncome : kept < 0 ? "Spending was \(Money.format(-kept)) more than the \(Money.format(income)) earned."
                           : "\(Money.format(kept)) of \(Money.format(income)) was left (\(kept * 100 / income)%).",
                       rule: "Full points when 20% of income or more is left, none when nothing is."),
            HealthPart(title: "Days covered", weight: 25, points: cover.points, figures: cover.text,
                       rule: "Money in bank, cash and e-wallet accounts divided by average daily spending over up to three months. Full points at 90 days."),
            HealthPart(title: "Budgets kept", weight: 25, points: budgets.isEmpty ? nil : won * 100 / budgets.count,
                       figures: budgets.isEmpty ? "There was no monthly budget." : "\(won) of \(budgets.count) kept.",
                       rule: "The share of monthly budgets that weren't passed."),
            HealthPart(title: "Loan repayments", weight: 20, points: dueSen > 0 && income > 0 ? points(100 - dueSen * 250 / income) : nil,
                       figures: dueSen == 0 ? "No instalments were due." : income > 0 ? "\(Money.format(dueSen)) of instalments was \(dueSen * 100 / income)% of income." : noIncome,
                       rule: "Full points with nothing due, none when instalments take 40% of income or more."),
        ]
    }

    /// Plain sentences, for the optional on-device wording.
    var facts: [String] {
        var out = ["Month: \(report.period.title)", "Spent: \(Money.format(report.totals.spendingSen))", "Earned: \(Money.format(report.totals.incomeSen))",
                   "Left: \(Money.format(report.leftSen))"]
        if let before = report.before { out.append("Spending: " + report.change(report.totals.spendingSen, before.spendingSen)) }
        out += changes.prefix(3).map { "\($0.name): \(Money.format($0.nowSen)), \(Money.format($0.beforeSen)) the month before" }
        out += parts.map { "\($0.title): \($0.figures)" }
        out.append(score.map { "Health score: \($0) of 100" } ?? "Not enough data for a health score")
        return out
    }
}
