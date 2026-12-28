import Foundation

// Budgets with a period, when to warn about them, and savings goals with a deadline or automatic saving.
// Ported to Kotlin (BudgetPlan.kt); change both.

extension BudgetExtra {
    static let periods: [RepeatCycle] = [.daily, .weekly, .fortnightly, .monthly, .yearly]

    init(period: RepeatCycle, days: [Int]? = nil) {
        self.init(cycle: period == .monthly || period == .daily ? nil : period.rawValue, perDay: period == .daily ? true : nil,
                  days: period == .daily && days?.count != 7 ? days : nil)
    }

    /// Daily when the limit is for one day. Anything this version doesn't offer is monthly.
    var period: RepeatCycle {
        if perDay == true { return .daily }
        return cycle.flatMap(RepeatCycle.init).flatMap { Self.periods.contains($0) ? $0 : nil } ?? .monthly
    }
}

/// How a budget is doing in the period around one date.
struct BudgetStatus: Equatable, Sendable {
    var period: RepeatCycle
    /// `end` is the first moment after it.
    var window: DateInterval
    var limitSen: Int
    /// Net of refunds. Can be negative.
    var spentSen: Int
    /// Without taking refunds off.
    var paidSen: Int
    /// Days left to spend on, with today.
    var daysLeft: Int
    /// Today isn't one of the chosen days of a daily budget, so nothing counts.
    var isRestDay = false
    /// When the newest payment in it was recorded or changed.
    var lastEdit: Date?

    var remainingSen: Int { limitSen - spentSen }
    /// What is safe to spend per remaining day.
    var perDaySen: Int { max(0, remainingSen) / max(1, daysLeft) }

    func contains(_ date: Date) -> Bool { date >= window.start && date < window.end }

    /// "this month"
    var when: String {
        switch period {
        case .daily: "today"
        case .weekly: "this week"
        case .fortnightly: "these 2 weeks"
        case .yearly: "this year"
        default: "this month"
        }
    }

    /// Near from the first warning on.
    enum Health: Sendable { case fine, near, over }
    var health: Health {
        remainingSen < 0 ? .over : !isRestDay && BudgetPlan.level(spentSen, of: limitSen) > 0 ? .near : .fine
    }

    /// What a budget's card says below the amount spent. The longer one, where there is room, adds the limit or the period.
    var line: String { isRestDay ? "No limit today" : "\(Money.format(abs(remainingSen))) \(remainingSen < 0 ? "over" : "left")" }
    var longLine: String {
        if isRestDay { return line }
        if period != .monthly { return "\(line) \(when)" }
        let limit = Money.format(limitSen)
        return "\(line)\(remainingSen < 0 ? "" : " of") \(limit.hasSuffix(".00") ? String(limit.dropLast(3)) : limit)"
    }

    /// The same in one sentence, for screen readers.
    var note: String {
        if isRestDay { return "No limit today" }
        let place = period == .monthly ? "" : when.prefix(1).uppercased() + when.dropFirst() + " · "
        if remainingSen < 0 { return "\(place)Over by \(Money.format(-remainingSen))" }
        if period == .daily { return "\(place)\(Money.format(remainingSen)) left" }
        if daysLeft == 1 { return "\(place)\(Money.format(remainingSen)) left for the last day" }
        return "\(place)\(Money.format(perDaySen)) a day for \(daysLeft) days"
    }
}

/// What was last seen of a budget, so each warning is given once.
struct BudgetMemory: Codable, Equatable, Sendable {
    /// The limit and period it was seen with. A changed budget starts again.
    var setup: String
    var start: Date
    var level: Int
}

struct BudgetOrder: SyncedItem {
    static let kind = "budgetOrder"
    static let onlyID = UUID(stable: kind)
    var id = Self.onlyID
    var ids: [UUID] = []

    func ordered(_ budgets: [Budget], categories: [Category]) -> [Budget] {
        let names = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, Array($0.name.lowercased().precomposedStringWithCanonicalMapping.utf16)) })
        var remaining = Dictionary(uniqueKeysWithValues: budgets.map { ($0.id, $0) })
        let placed = ids.compactMap { remaining.removeValue(forKey: $0) }
        return placed + remaining.values.sorted {
            if ($0.categoryID == nil) != ($1.categoryID == nil) { return $0.categoryID == nil }
            let a = $0.categoryID.flatMap { names[$0] } ?? []
            let b = $1.categoryID.flatMap { names[$0] } ?? []
            return a == b ? $0.id.uuidString < $1.id.uuidString : a.lexicographicallyPrecedes(b)
        }
    }
}

enum BudgetPlan {
    /// A payment counts as new this long after it was recorded. Older ones came with a sync, and the phone that recorded them warned.
    static let freshFor: TimeInterval = 10 * 60
    /// More budgets than this fold behind Show more.
    static let shownFirst = 3

    /// How many stand beside each other in each row, for this many budgets: three share one row, else two. A last single one is as wide as the card.
    static func rows(_ count: Int, atMost most: Int = 3) -> [Int] {
        let each = min(count == 3 ? 3 : 2, most)
        return stride(from: 0, to: count, by: each).map { min(each, count - $0) }
    }

    static func window(_ period: RepeatCycle, containing date: Date) -> DateInterval {
        let calendar = Ledger.calendar
        let component: Calendar.Component = switch period { case .daily: .day; case .weekly, .fortnightly: .weekOfYear; case .yearly: .year; default: .month }
        guard var window = calendar.dateInterval(of: component, for: date) else { return DateInterval(start: date, duration: 0) }
        if period == .fortnightly {
            // Counted from Monday 1 January 2001, so every phone has the same two weeks.
            let first = calendar.date(from: DateComponents(year: 2001, month: 1, day: 1))!
            let weeks = (calendar.dateComponents([.day], from: first, to: window.start).day ?? 0) / 7
            let start = calendar.date(byAdding: .day, value: weeks.isMultiple(of: 2) ? 0 : -7, to: window.start)!
            window = DateInterval(start: start, end: calendar.date(byAdding: .day, value: 14, to: start)!)
        }
        return window
    }

    static func status(of budget: Budget, on date: Date, transactions: [Transaction]) -> BudgetStatus {
        let period = budget.extra.period
        let window = window(period, containing: date)
        let left = Ledger.calendar.dateComponents([.day], from: Ledger.calendar.startOfDay(for: date), to: window.end).day ?? 1
        var status = BudgetStatus(period: period, window: window, limitSen: budget.limitSen, spentSen: 0, paidSen: 0, daysLeft: left)
        if period == .daily, let days = budget.extra.days, !days.isEmpty {
            // The calendar counts from Sunday = 1.
            status.isRestDay = !days.contains((Ledger.calendar.component(.weekday, from: date) + 5) % 7 + 1)
        }
        for t in transactions where counts(t, budget, status) {
            let sen = t.spendingSen
            status.spentSen += sen
            if sen > 0 {
                status.paidSen += sen
                status.lastEdit = max(status.lastEdit ?? t.updatedAt, t.updatedAt)
            }
        }
        return status
    }

    private static func counts(_ t: Transaction, _ budget: Budget, _ status: BudgetStatus) -> Bool {
        !status.isRestDay && t.spendingSen != 0 && (budget.categoryID == nil || t.categoryID == budget.categoryID) && t.occurredAt.map(status.contains) == true
    }

    /// What is in `status`: together these are what was spent.
    static func payments(of budget: Budget, on date: Date, transactions: [Transaction]) -> [Transaction] {
        let status = status(of: budget, on: date, transactions: [])
        return transactions.filter { counts($0, budget, status) }
    }

    static func level(_ sen: Int, of limitSen: Int) -> Int { sen > limitSen ? 101 : sen == limitSen ? 100 : sen >= limitSen - limitSen / 5 ? 80 : 0 }

    /// What to remember, and whether to warn now. The first look at a budget, and at one that was changed, only remembers.
    static func check(_ budget: Budget, _ status: BudgetStatus, _ memory: BudgetMemory?, now: Date) -> (memory: BudgetMemory, warns: Bool) {
        let setup = "\(budget.categoryID?.uuidString ?? "")|\(budget.limitSen)|\(status.period.rawValue)|\((budget.extra.days ?? []).sorted())"
        let level = level(status.spentSen, of: status.limitSen)
        guard let memory, memory.setup == setup else { return (BudgetMemory(setup: setup, start: status.window.start, level: level), false) }
        // A refund doesn't bring an earlier warning back. A payment that was removed, or became a transfer, does.
        let given = memory.start == status.window.start ? min(memory.level == 95 ? 80 : memory.level, self.level(status.paidSen, of: status.limitSen)) : 0
        let isNew = status.lastEdit.map { $0 > now - freshFor } ?? false
        return (BudgetMemory(setup: setup, start: status.window.start, level: max(level, given)), level > given && isNew)
    }

    static func warning(_ name: String, _ status: BudgetStatus) -> (title: String, body: String) {
        let left = status.remainingSen
        if left < 0 { return ("Budget exceeded", "\(name) · \(Money.format(-left)) over") }
        if left == 0 { return ("Budget limit reached", "\(name) · \(Money.format(status.limitSen)) used") }
        let percent = status.spentSen * 100 / status.limitSen
        return ("Approaching budget limit", "\(name) · \(percent)% used, \(Money.format(left)) left")
    }
}

enum GoalPlan {
    /// Months to save in before the deadline, counting a part of a month as one. At least 1.
    static func monthsLeft(until deadline: Date, from date: Date) -> Int {
        let a = Ledger.calendar.dateComponents([.year, .month, .day], from: date)
        let b = Ledger.calendar.dateComponents([.year, .month, .day], from: deadline)
        return max(1, (b.year! - a.year!) * 12 + b.month! - a.month! + (b.day! > a.day! ? 1 : 0))
    }

    /// What to save each month to get there in time, rounded up.
    static func monthlySen(targetSen: Int, savedSen: Int, deadline: Date, from date: Date) -> Int {
        let months = monthsLeft(until: deadline, from: date)
        return (max(0, targetSen - savedSen) + months - 1) / months
    }

    /// The goal after every automatic saving that is due, or nil when none is. It stops at the target; the dates move on,
    /// so a target raised later doesn't bring the old ones back.
    static func saved(_ goal: SavingsGoal, through date: Date) -> SavingsGoal? {
        guard let amount = goal.extra.autoSen, amount > 0, let cycle = goal.extra.autoCycle.flatMap(RepeatCycle.init),
              var next = goal.extra.autoNext, next <= date else { return nil }
        var goal = goal
        let day = goal.extra.autoDay ?? Ledger.calendar.component(.day, from: next)
        while next <= date {
            goal.savedSen += min(amount, max(0, goal.targetSen - goal.savedSen))
            let following = cycle.next(after: next, anchorDay: day)
            guard following > next else { return nil }
            next = following
        }
        goal.extra.autoNext = next
        return goal
    }
}
