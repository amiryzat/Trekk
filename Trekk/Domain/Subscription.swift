import Foundation

enum BillingCycle: String, CaseIterable, Codable, Sendable {
    case weekly, monthly, quarterly, semiannual, yearly

    var title: String {
        switch self {
        case .weekly: "Weekly"
        case .monthly: "Monthly"
        case .quarterly: "3 Months"
        case .semiannual: "6 Months"
        case .yearly: "Yearly"
        }
    }

    var chargesPerYear: Int {
        switch self {
        case .weekly: 52
        case .monthly: 12
        case .quarterly: 4
        case .semiannual: 2
        case .yearly: 1
        }
    }

    func nextDate(after date: Date, billingDay: Int, calendar: Calendar = Ledger.calendar) -> Date? {
        if self == .weekly { return calendar.date(byAdding: .day, value: 7, to: date) }
        guard let month = calendar.dateInterval(of: .month, for: date),
              let next = calendar.date(byAdding: .month, value: 12 / chargesPerYear, to: month.start),
              let days = calendar.range(of: .day, in: .month, for: next) else { return nil }
        // A short month clamps the date without changing the chosen billing day.
        return calendar.date(byAdding: .day, value: min(billingDay, days.count) - 1, to: next)
    }
}

enum SubscriptionPayment: String, CaseIterable, Codable, Sendable {
    case automatic, onCheck, reminder

    var title: String {
        switch self {
        case .automatic: "Automatically"
        case .onCheck: "When I tick it"
        case .reminder: "Reminder only"
        }
    }

    /// The one line under the choice.
    func note(hasAccount: Bool) -> String {
        switch self {
        case .reminder: "No expense is recorded. Good when your bank alert logs it."
        case _ where !hasAccount: "Choose an account to record the expense."
        case .automatic: "Recorded on its due date, once Trekk is open."
        case .onCheck: "Recorded when you tick it in Bills."
        }
    }
}

struct SubscriptionPaymentLink: Equatable, Sendable {
    let subscriptionID: UUID
    let billingDate: Date
    let previousPaymentID: UUID?
    var automatic: Bool = false
}

struct Subscription: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var name = ""
    var amountSen = 0
    var logo: Data?
    var cycle: BillingCycle = .monthly
    var nextBillingDate = Date.now
    var showsInBills = false
    var payment: SubscriptionPayment = .reminder
    var accountID: UUID?
    var paymentMethod: PaymentMethod?
    var categoryID: UUID?
    var latestPaymentID: UUID? = nil
    var billingDay = 1
    var reminderDates: [Date] = []
    var reopenedDates: [Date] = []
    var scheduledBillingDate: Date? = nil
    var extra = SubscriptionExtra()

    /// Records its own payments. Never when the amount has to be asked for.
    var isAutomatic: Bool { showsInBills && payment == .automatic && accountID != nil && extra.varies != true }
    /// Ticking it needs an amount first.
    var asksAmount: Bool { extra.varies == true && payment != .reminder }

    func hasEnded(by now: Date = .now) -> Bool {
        guard let last = extra.endsOn else { return false }
        return last < Ledger.calendar.startOfDay(for: now) || nextBillingDate > last
    }

    func billingDates(through limit: Date) -> [Date] {
        let end = min(limit, extra.endsOn ?? limit)
        var dates = Set(reopenedDates.filter { $0 <= end })
        var date = scheduledBillingDate ?? nextBillingDate
        while date <= end {
            dates.insert(date)
            guard let next = cycle.nextDate(after: date, billingDay: billingDay), next > date else { break }
            date = next
        }
        return dates.sorted()
    }

    static func monthlyTotal(for subscriptions: [Self], now: Date = .now) -> Int {
        // Sum in yearly sen first, then round the monthly total once.
        (subscriptions.reduce(0) { $0 + ($1.hasEnded(by: now) ? 0 : $1.amountSen * $1.cycle.chargesPerYear) } + 6) / 12
    }
}

// MARK: - Recurring items

extension RecurringTransaction {
    /// Nil for one this version doesn't know.
    var cycle: RepeatCycle? { extra.cycle.map { RepeatCycle(rawValue: $0) } ?? .monthly }
    /// What every app version understands. Anything else is stored as not active, see `RecurringExtra.active`.
    var isPlainMonthly: Bool { cycle == .monthly && (type == .expense || type == .income) }
    /// Read this, never `isActive`.
    var isRunning: Bool { isPlainMonthly ? isActive : extra.active == true && cycle != nil }

    mutating func setRunning(_ on: Bool) {
        isActive = isPlainMonthly && on
        extra.active = isPlainMonthly ? nil : on
    }

    /// Whether a daily item leaves this day out.
    func skips(_ date: Date) -> Bool {
        guard cycle == .daily, let days = extra.skipDays, days.count < 7 else { return false }
        return days.contains((Ledger.calendar.component(.weekday, from: date) + 5) % 7 + 1)
    }

    func nextDate(after date: Date) -> Date {
        var next = date
        repeat { next = (cycle ?? .monthly).next(after: next, anchorDay: dayOfMonth) } while skips(next)
        return next
    }

    /// The average for one month, rounded once.
    var monthlySen: Int {
        let perYear = switch cycle {
        case .daily: 365
        case .weekly: 52
        case .fortnightly: 26
        case .quarterly: 4
        case .semiannual: 2
        case .yearly: 1
        case .monthly, nil: 12
        }
        let kept = cycle == .daily ? 7 - (extra.skipDays?.count ?? 0) : 7
        return (amountSen * perYear * kept + 42) / 84
    }
}
