import Foundation

struct MonthTotals: Equatable, Sendable {
    /// Expenses minus refunds. Can be negative.
    var spendingSen: Int
    var incomeSen: Int
}

struct DayGroup: Identifiable, Equatable, Sendable {
    /// Start of the day in Asia/Kuala_Lumpur.
    var day: Date
    var transactions: [Transaction]
    var id: Date { day }
}

struct CategorySpend: Identifiable, Equatable, Sendable {
    var name: String
    var amountSen: Int
    var id: String { name }
}

/// One chart point. `day` is the start of the bucket: a KL day, or a KL month for `TrendRange.year`.
struct DailySpend: Identifiable, Equatable, Sendable {
    var day: Date
    var amountSen: Int
    var id: Date { day }
}

enum TrendRange: CaseIterable, Sendable {
    case week, month, year
}

enum Ledger {
    static let timeZone = TimeZone(identifier: "Asia/Kuala_Lumpur")!

    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        c.firstWeekday = 2  // weeks run Monday to Sunday, independent of device locale
        return c
    }()

    /// Totals for the calendar month (KL time) containing `date`. Only confirmed transactions count;
    /// transfers count as neither spending nor income.
    /// First instant of the Asia/Kuala_Lumpur month containing `date` (default start of the date filter).
    static func startOfMonth(containing date: Date) -> Date {
        calendar.dateInterval(of: .month, for: date)?.start ?? date
    }

    static func totals(for transactions: [Transaction], inMonthOf date: Date) -> MonthTotals {
        guard let month = calendar.dateInterval(of: .month, for: date) else {
            return MonthTotals(spendingSen: 0, incomeSen: 0)
        }
        var spending = 0
        var income = 0
        for t in transactions where t.status == .confirmed {
            // DateInterval.contains includes its end instant, which is the first moment of next month.
            guard let amount = t.amountSen, let when = t.occurredAt,
                  when >= month.start, when < month.end else { continue }
            switch t.type {
            case .expense: spending += amount
            case .refund: spending -= amount
            case .income: income += amount
            case .transfer, .balanceIncrease, .balanceDecrease, nil: break
            }
        }
        return MonthTotals(spendingSen: spending, incomeSen: income)
    }

    /// Net spending by KL calendar day for the month containing `date`. Days without spending are omitted.
    static func dailySpending(for transactions: [Transaction], inMonthOf date: Date) -> [DailySpend] {
        guard let month = calendar.dateInterval(of: .month, for: date) else { return [] }
        return dailyNet(transactions, in: month)
            .map { DailySpend(day: $0.key, amountSen: $0.value) }
            .sorted { $0.day < $1.day }
    }

    /// The KL week (Mon-Sun), month or year containing `date`.
    static func period(for range: TrendRange, containing date: Date) -> DateInterval? {
        switch range {
        case .week: calendar.dateInterval(of: .weekOfYear, for: date)
        case .month: calendar.dateInterval(of: .month, for: date)
        case .year: calendar.dateInterval(of: .year, for: date)
        }
    }

    /// Net spending per bucket (day for week and month, month for year) from the start of the period
    /// through the bucket containing `date`, or through the last bucket that has spending if that is later
    /// (a transaction may be dated in the future). Empty buckets are 0, so the line shows real dips.
    static func spendingTrend(for transactions: [Transaction], range: TrendRange, containing date: Date) -> [DailySpend] {
        let step: Calendar.Component = range == .year ? .month : .day
        guard let period = period(for: range, containing: date),
              let current = calendar.dateInterval(of: step, for: date)?.start else { return [] }
        let net = dailyNet(transactions, in: period)
        let latest = net.keys.max().flatMap { calendar.dateInterval(of: step, for: $0)?.start }
        let last = max(current, latest ?? current)
        var points: [DailySpend] = []
        var bucket = period.start
        while bucket <= last, let next = calendar.date(byAdding: step, value: 1, to: bucket) {
            let sum = net.reduce(0) { $1.key >= bucket && $1.key < next ? $0 + $1.value : $0 }
            points.append(DailySpend(day: bucket, amountSen: sum))
            bucket = next
        }
        return points
    }

    /// Net spending (expenses minus refunds) by KL day for confirmed transactions inside `interval`.
    private static func dailyNet(_ transactions: [Transaction], in interval: DateInterval) -> [Date: Int] {
        var totals: [Date: Int] = [:]
        for transaction in transactions where transaction.status == .confirmed {
            guard let amount = transaction.amountSen, let occurredAt = transaction.occurredAt,
                  occurredAt >= interval.start, occurredAt < interval.end else { continue }
            let delta: Int
            switch transaction.type {
            case .expense: delta = amount
            case .refund: delta = -amount
            case .income, .transfer, .balanceIncrease, .balanceDecrease, nil: continue
            }
            totals[calendar.startOfDay(for: occurredAt), default: 0] += delta
        }
        return totals
    }

    /// Current account balance, including incoming transfers and recorded balance adjustments.
    static func balanceSen(for account: Account, transactions: [Transaction]) -> Int {
        var balance = account.startingBalanceSen
        for t in transactions where t.status == .confirmed {
            guard let amount = t.amountSen else { continue }
            if let baseline = account.balanceBaselineAt {
                // Recorded before the balance was set (any date, even a future one), or the audit record of
                // an adjustment written with it: already part of the entered amount.
                if t.createdAt < baseline { continue }
                if t.createdAt == baseline, t.type?.isBalanceAdjustment == true { continue }
            }
            if t.accountID == account.id {
                switch t.type {
                case .expense, .transfer, .balanceDecrease: balance -= amount
                case .income, .refund, .balanceIncrease: balance += amount
                case nil: break
                }
            } else if t.destinationAccountID == account.id, t.type == .transfer {
                balance += amount
            }
        }
        return balance
    }

    /// Transactions with a date, grouped by KL day, newest day first, newest transaction first within a day.
    static func groupedByDay(_ transactions: [Transaction], newestFirst: Bool = true) -> [DayGroup] {
        let dated = transactions.compactMap { t in t.occurredAt.map { (t, $0) } }
        let byDay = Dictionary(grouping: dated) { calendar.startOfDay(for: $0.1) }
        return byDay
            .map { day, items in
                DayGroup(day: day, transactions: items.sorted { newestFirst ? $0.1 > $1.1 : $0.1 < $1.1 }.map(\.0))
            }
            .sorted { newestFirst ? $0.day > $1.day : $0.day < $1.day }
    }

    /// Filters confirmed transactions by optional KL date range (inclusive of both endpoints' days) and search query.
    static func filter(
        _ transactions: [Transaction],
        query: String,
        dateRange: ClosedRange<Date>?,
        accounts: [Account],
        categories: [Category]
    ) -> [Transaction] {
        var result = transactions.filter { $0.status == .confirmed }
        if let dateRange {
            let start = calendar.startOfDay(for: dateRange.lowerBound)
            let endDayStart = calendar.startOfDay(for: dateRange.upperBound)
            let end = calendar.date(byAdding: .day, value: 1, to: endDayStart) ?? dateRange.upperBound
            result = result.filter { t in
                guard let when = t.occurredAt else { return false }
                return when >= start && when < end
            }
        }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !q.isEmpty {
            let accountNames = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0.name.lowercased()) })
            let categoryNames = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0.name.lowercased()) })
            result = result.filter { t in
                (t.merchant?.lowercased().contains(q) ?? false) ||
                (t.note?.lowercased().contains(q) ?? false) ||
                (t.categoryID.flatMap { categoryNames[$0]?.contains(q) } ?? false) ||
                (t.accountID.flatMap { accountNames[$0]?.contains(q) } ?? false) ||
                (t.destinationAccountID.flatMap { accountNames[$0]?.contains(q) } ?? false) ||
                (t.type?.rawValue.lowercased().contains(q) ?? false) ||
                (t.amountSen.map { Money.plain($0).contains(q) } ?? false)
            }
        }
        return result
    }

    /// Categories shown on their own in the spending card; the rest fold into "Other".
    static let visibleCategoryCount = 4

    /// Net spending (expenses minus refunds) by category, ranked by what was actually spent in `transactions`
    /// (so the order follows the user's habits and the selected period). Only the top `visibleCategoryCount`
    /// stay separate; the rest merge into "Other" (one extra category is never hidden behind "Other").
    static func categorySpending(
        for transactions: [Transaction],
        categories: [Category],
        inMonthOf date: Date? = nil
    ) -> (slices: [CategorySpend], totalNetSen: Int) {
        let month = date.flatMap { calendar.dateInterval(of: .month, for: $0) }
        let categoryNames = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0.name) })
        var byCategory: [String: Int] = [:]
        var totalNet = 0

        for t in transactions where t.status == .confirmed {
            if let month {
                guard let date = t.occurredAt, date >= month.start, date < month.end else { continue }
            }
            guard let amount = t.amountSen else { continue }
            let delta: Int
            switch t.type {
            case .expense: delta = amount
            case .refund: delta = -amount
            case .income, .transfer, .balanceIncrease, .balanceDecrease, nil: continue
            }
            totalNet += delta
            let name = t.categoryID.flatMap { categoryNames[$0] } ?? "Uncategorised"
            byCategory[name, default: 0] += delta
        }

        let positive = byCategory
            .filter { $0.value > 0 }
            .sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
            .map { CategorySpend(name: $0.key, amountSen: $0.value) }

        guard positive.count > visibleCategoryCount + 1 else { return (positive, totalNet) }

        var top = Array(positive.prefix(visibleCategoryCount))
        let restSum = positive.dropFirst(visibleCategoryCount).reduce(0) { $0 + $1.amountSen }
        if let existingOtherIdx = top.firstIndex(where: { $0.name == "Other" }) {
            top[existingOtherIdx].amountSen += restSum
        } else {
            top.append(CategorySpend(name: "Other", amountSen: restSum))
        }
        return (top, totalNet)
    }
}
