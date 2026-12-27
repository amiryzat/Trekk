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
    /// The categories in it: several for "Other". Nil is no category.
    var categoryIDs: Set<UUID?> = []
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
            guard let when = t.occurredAt, when >= month.start, when < month.end else { continue }
            spending += t.spendingSen
            income += t.incomeSen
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
            let delta = transaction.spendingSen
            guard delta != 0, let occurredAt = transaction.occurredAt,
                  occurredAt >= interval.start, occurredAt < interval.end else { continue }
            totals[calendar.startOfDay(for: occurredAt), default: 0] += delta
        }
        return totals
    }

    /// Current account balance, including incoming transfers and recorded balance adjustments.
    static func balanceSen(for account: Account, transactions: [Transaction]) -> Int {
        transactions.reduce(account.startingBalanceSen) { $0 + change(in: account, by: $1) }
    }

    /// What one transaction does to an account's balance.
    static func change(in account: Account, by t: Transaction) -> Int {
        guard t.status == .confirmed, let amount = t.amountSen else { return 0 }
        if let baseline = account.balanceBaselineAt {
            // Recorded before the balance was set (any date, even a future one), or the audit record of
            // an adjustment written with it: already part of the entered amount.
            if t.createdAt < baseline { return 0 }
            if t.createdAt == baseline, t.type?.isBalanceAdjustment == true { return 0 }
        }
        if t.accountID == account.id {
            return switch t.type {
            case .expense, .transfer, .balanceDecrease: -amount
            case .income, .refund, .balanceIncrease: amount
            case nil: 0
            }
        }
        return t.destinationAccountID == account.id && t.type == .transfer ? amount : 0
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
        let search = SearchText(query)
        guard !search.isEmpty else { return result }
        // Everything a row or its form shows about the payment. A subcategory under the name it has now, and the one it was stored with.
        let owners = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, SearchText.fold($0.provider == .other ? $0.name : "\($0.name)\n\($0.provider.displayName)")) })
        let known = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
        var picks: [CategoryPick: String] = [:]
        func kind(_ t: Transaction) -> String {
            guard let id = t.categoryID, let category = known[id] else {
                return t.type == .transfer || t.type?.isBalanceAdjustment == true ? "" : "uncategorised"
            }
            let pick = CategoryPick(id, t.extra)
            if let text = picks[pick] { return text }
            let text = SearchText.fold([category.name, category.label(of: pick), pick.detail ?? ""].joined(separator: "\n"))
            picks[pick] = text
            return text
        }
        return result.filter { t in
            let typed = [t.merchant, t.extra.detected, t.note, t.paymentMethod?.displayName,
                         t.type?.isBalanceAdjustment == true ? "Balance adjustment" : t.type?.rawValue].compactMap(\.self) + (t.extra.items ?? []).map(\.name)
            let amounts = [t.amountSen, t.extra.personalSen].compactMap(\.self).flatMap { [Money.plain($0), Money.format($0)] }
            let text = [SearchText.fold((typed + amounts).joined(separator: "\n")), kind(t),
                        t.accountID.flatMap { owners[$0] } ?? "", t.destinationAccountID.flatMap { owners[$0] } ?? ""].joined(separator: "\n")
            return search.finds(folded: text, date: t.occurredAt)
        }
    }

    /// Categories shown on their own in the spending card; the rest fold into "Other".
    static let visibleCategoryCount = 4

    /// Sorted by amount, whatever the kind of transaction. The newest comes first among equals.
    static func byAmount(_ transactions: [Transaction], highestFirst: Bool) -> [Transaction] {
        transactions.sorted {
            let a = $0.amountSen ?? 0, b = $1.amountSen ?? 0
            return a == b ? ($0.occurredAt ?? .distantPast) > ($1.occurredAt ?? .distantPast) : highestFirst ? a > b : a < b
        }
    }

    /// Net spending (expenses minus refunds), or income, by category, ranked by what was actually spent in `transactions`
    /// (so the order follows the user's habits and the selected period). Only the top `visibleCategoryCount`
    /// stay separate; the rest merge into "Other" (one extra category is never hidden behind "Other").
    static func categorySpending(
        for transactions: [Transaction],
        categories: [Category],
        inMonthOf date: Date? = nil,
        of breakdown: TransactionFilter.Breakdown = .spending
    ) -> (slices: [CategorySpend], totalNetSen: Int) {
        let month = date.flatMap { calendar.dateInterval(of: .month, for: $0) }
        let categoryNames = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0.name) })
        var byCategory: [String: CategorySpend] = [:]
        var totalNet = 0

        for t in transactions where t.status == .confirmed {
            if let month {
                guard let date = t.occurredAt, date >= month.start, date < month.end else { continue }
            }
            let delta = breakdown == .income ? t.incomeSen : t.spendingSen
            guard delta != 0 else { continue }
            totalNet += delta
            let known = t.categoryID.flatMap { categoryNames[$0] }
            let name = known ?? "Uncategorised"
            byCategory[name, default: CategorySpend(name: name, amountSen: 0)].amountSen += delta
            byCategory[name]?.categoryIDs.insert(known == nil ? nil : t.categoryID)
        }

        let positive = byCategory.values
            .filter { $0.amountSen > 0 }
            .sorted { $0.amountSen == $1.amountSen ? $0.name < $1.name : $0.amountSen > $1.amountSen }

        guard positive.count > visibleCategoryCount + 1 else { return (positive, totalNet) }

        var top = Array(positive.prefix(visibleCategoryCount))
        let rest = positive.dropFirst(visibleCategoryCount)
        let restSum = rest.reduce(0) { $0 + $1.amountSen }
        let restIDs = rest.reduce(into: Set<UUID?>()) { $0.formUnion($1.categoryIDs) }
        if let existingOtherIdx = top.firstIndex(where: { $0.name == "Other" }) {
            top[existingOtherIdx].amountSen += restSum
            top[existingOtherIdx].categoryIDs.formUnion(restIDs)
        } else {
            top.append(CategorySpend(name: "Other", amountSen: restSum, categoryIDs: restIDs))
        }
        return (top, totalNet)
    }
}
