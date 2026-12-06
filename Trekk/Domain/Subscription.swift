import Foundation

enum BillingCycle: String, CaseIterable, Sendable {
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

enum SubscriptionPayment: String, CaseIterable, Sendable {
    case automatic, onCheck, reminder

    var title: String {
        switch self {
        case .automatic: "Automatically"
        case .onCheck: "When I tick it"
        case .reminder: "Reminder only"
        }
    }
}

struct SubscriptionPaymentLink: Equatable, Sendable {
    let subscriptionID: UUID
    let billingDate: Date
    let previousPaymentID: UUID?
    var automatic: Bool = false
}

struct Subscription: Identifiable, Equatable, Sendable {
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

    func billingDates(through end: Date) -> [Date] {
        var dates = Set(reopenedDates.filter { $0 <= end })
        var date = scheduledBillingDate ?? nextBillingDate
        while date <= end {
            dates.insert(date)
            guard let next = cycle.nextDate(after: date, billingDay: billingDay), next > date else { break }
            date = next
        }
        return dates.sorted()
    }

    static func monthlyTotal(for subscriptions: [Self]) -> Int {
        // Sum in yearly sen first, then round the monthly total once.
        (subscriptions.reduce(0) { $0 + $1.amountSen * $1.cycle.chargesPerYear } + 6) / 12
    }
}
