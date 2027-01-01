import Foundation

// PayLater (buy now, pay later) debt. Plain Swift; money is integer sen.
//
// Each ringgit counts as spending once, when it is paid:
// - Adding a plan writes no transaction, except its down payment.
// - A repayment is an expense from the paying account that carries the plan's id.
// - Which instalment a payment cleared is worked out here every time and never stored.
// - Refunds, cancellations and fee corrections only change the schedule.

enum PayLaterProvider: String, CaseIterable, Codable, Sendable {
    case spaylater, tiktok, atome, grab, lazada, boost, custom

    var title: String {
        switch self {
        case .spaylater: "SPayLater"
        case .tiktok: "TikTok PayLater"
        case .atome: "Atome"
        case .grab: "Grab PayLater"
        case .lazada: "Lazada PayLater"
        case .boost: "Boost PayFlex"
        case .custom: "Other lender"
        }
    }

    /// Its app's icon, in the asset catalog under this name in both apps. Nil for a lender Trekk doesn't know.
    var imageName: String? {
        switch self {
        case .spaylater: "logo_shopee"
        case .tiktok: "logo_tiktok"
        case .atome: "logo_atome"
        case .grab: "logo_grab"
        case .lazada: "logo_lazada"
        case .boost: "logo_boost"
        case .custom: nil
        }
    }

    /// Plans offered, or common lengths for any other lender.
    var tenures: [Int] { PayLaterRule.latest(for: self)?.tenures ?? [1, 3, 6, 9, 12, 18, 24, 36] }

    /// The length closest to `tenure` that it offers.
    func offered(_ tenure: Int) -> Int { self == .custom ? tenure : tenures.min { abs($0 - tenure) < abs($1 - tenure) } ?? tenure }

    /// It only pays for what is bought in its own shop, so nobody has to say where.
    var isOwnShop: Bool { self == .spaylater || self == .tiktok || self == .lazada }

    /// Days from one instalment to the next. Nil is the same day of every month.
    var daysApart: Int? { self == .atome ? 30 : nil }

    /// What Trekk knows about the provider's charges.
    var summary: String {
        switch self {
        case .spaylater: "1 and 3 months free · 1.5% a month for longer plans"
        case .tiktok: "1.5% processing fee per month of tenure + 8% SST on the fee"
        case .atome: "3 payments free · 1.5% a month for longer plans"
        case .grab: "Pay next month free · 1.5% for each instalment on 4, 8 or 12"
        case .lazada: "1.5% a month, also on 1 month"
        case .boost: "2.5% a month, plus RM5 below RM100 or RM10 from RM100"
        case .custom: "The charges are the ones you entered."
        }
    }

    /// What a missed payment costs.
    var lateCharge: String? {
        switch self {
        case .spaylater: "Miss a payment and SPayLater charges RM10, or the bill principal if that's lower. The account is frozen until it's paid."
        case .tiktok: "Miss a payment and TikTok PayLater charges RM10 for each missed bill or instalment."
        case .atome: "Miss a payment and Atome charges up to RM23 for it."
        case .grab: "Miss a payment and Grab charges RM10 for each overdue bill, at most RM30 for an instalment plan."
        case .lazada: "Miss a payment and Lazada PayLater charges RM30."
        case .boost: "Miss a payment and Boost charges 1% a year on what is overdue."
        case .custom: nil
        }
    }

    /// The provider's published billing cycles as (bill day, due day). Empty = user-chosen.
    var publishedCycles: [(billDay: Int, dueDay: Int)] {
        switch self {
        case .tiktok: [(1, 10), (21, 1)]
        case .spaylater, .atome, .grab, .lazada, .boost, .custom: []
        }
    }
}

/// A provider's published default charges, as read on `sourceDate`. Not a guarantee for any user or purchase:
/// checkout and statement figures always override it. Purchases copy the numbers they used, so editing a rule
/// here never rewrites an existing schedule.
struct PayLaterRule: Identifiable, Equatable, Sendable {
    let id: String
    let provider: PayLaterProvider
    /// Charge per month of tenure on the financed amount. 150 = 1.5%.
    let monthlyRateBasisPoints: Int
    /// Tax charged on the fee (8% SST = 800). 0 when the source states none.
    let taxBasisPoints: Int
    /// Tenures with no charge.
    let freeTenures: Set<Int>
    let tenures: [Int]
    let sourceURL: String
    let sourceDate: String
    let notes: [String]

    /// A fixed fee on top of the rate, by the amount.
    func flatFeeSen(financedSen: Int) -> Int { provider == .boost ? (financedSen < 10_000 ? 500 : 1_000) : 0 }

    static let spaylater2026 = PayLaterRule(
        id: "spaylater-2026-12-28", provider: .spaylater, monthlyRateBasisPoints: 150, taxBasisPoints: 0,
        freeTenures: [1, 3], tenures: [1, 3, 6, 12, 18, 24, 36, 48],
        sourceURL: "https://shopeepay.com.my/en/spaylater",
        sourceDate: "shopeepay.com.my, read 28 Dec 2026",
        notes: [
            "3 months is free on Shopee only, not for ShopeeFood, insurance, prepaid, bills or tickets.",
            "The profit rate is on the original purchase amount. The effective rate is the same cost shown another way.",
        ])

    static let tiktok2026 = PayLaterRule(
        id: "tiktok-2026-11-11", provider: .tiktok, monthlyRateBasisPoints: 150, taxBasisPoints: 800,
        freeTenures: [], tenures: [1, 3, 6, 9, 12],
        sourceURL: "https://seller-my.tiktok.com/university/essay?knowledge_id=1243424507447056&lang=en",
        sourceDate: "seller-my.tiktok.com, page updated 11 Nov 2026",
        notes: [
            "No down payment. Some offers are free: choose 0% then.",
            "Bills on the 1st (due the 10th) or the 21st (due the 1st).",
            "Paying early does not waive the processing fee.",
        ])

    static let atome2026 = PayLaterRule(
        id: "atome-2026-12-28", provider: .atome, monthlyRateBasisPoints: 150, taxBasisPoints: 0,
        freeTenures: [3], tenures: [3, 6, 9, 12, 18, 24],
        sourceURL: "https://help.atome.my/hc/en-gb/articles/8269403505049-What-are-the-Flexible-Payment-Options-available",
        sourceDate: "help.atome.my, and stashaway.my for the rate, read 28 Dec 2026",
        notes: ["The first payment is taken one day after the purchase, the others 30 days apart."])

    static let grab2026 = PayLaterRule(
        id: "grab-2026-12-28", provider: .grab, monthlyRateBasisPoints: 150, taxBasisPoints: 0,
        freeTenures: [1], tenures: [1, 4, 8, 12],
        sourceURL: "https://www.grab.com/my/finance/pay-later/",
        sourceDate: "grab.com, and ringgitplus.com for the rate, read 28 Dec 2026",
        notes: ["The first instalment is taken at once. 4 instalments are free at some shops: choose 0% then."])

    static let lazada2026 = PayLaterRule(
        id: "lazada-2026-12-28", provider: .lazada, monthlyRateBasisPoints: 150, taxBasisPoints: 0,
        freeTenures: [], tenures: [1, 3, 6, 9, 12],
        sourceURL: "https://ringgitplus.com/en/blog/online-shopping/lazada-imposes-1-5-service-fee-on-lazpaylater-one-month-bnpl-payment-plan.html",
        sourceDate: "ringgitplus.com, read 28 Dec 2026. Lazada's own page couldn't be read.",
        notes: [])

    static let boost2026 = PayLaterRule(
        id: "boost-2026-12-28", provider: .boost, monthlyRateBasisPoints: 250, taxBasisPoints: 0,
        freeTenures: [], tenures: [3, 6, 9, 12, 18, 24],
        sourceURL: "https://myboost.co/feature/boost-payflex",
        sourceDate: "myboost.co, and stashaway.my for the fees, read 28 Dec 2026",
        notes: ["Nothing is paid upfront. The first instalment is due a month later."])

    static func latest(for provider: PayLaterProvider) -> PayLaterRule? {
        all.first { $0.provider == provider }
    }

    static let all = [spaylater2026, tiktok2026, atome2026, grab2026, lazada2026, boost2026]
}

/// How a purchase's repayment amount was entered. Checkout or statement figures beat estimates.
enum PayLaterAmountMethod: String, CaseIterable, Codable, Sendable {
    case exactSchedule, confirmedTotal, estimate

    var title: String {
        switch self {
        case .exactSchedule: "Exact instalments"
        case .confirmedTotal: "Confirmed total"
        case .estimate: "Estimate"
        }
    }

    var isEstimate: Bool { self == .estimate }
}

/// Where a plan's charges come from: a mode, and the rate for it.
struct PayLaterChargeChoice: Equatable, Sendable {
    var mode: PayLaterChargeMode
    var rateBasisPoints: Int?

    /// What the provider usually asks for a plan of this length.
    static func usual(_ provider: PayLaterProvider, tenure: Int) -> Self {
        guard let rule = PayLaterRule.latest(for: provider) else { return Self(mode: .none) }
        return Self(mode: rule.freeTenures.contains(tenure) ? .none : .perMonth, rateBasisPoints: rule.monthlyRateBasisPoints)
    }

    /// What was chosen for a saved plan, whichever way its amounts were entered. Before build 154 the rate was only kept with an estimate.
    static func saved(_ plan: PayLaterPurchase, _ provider: PayLaterProvider) -> Self {
        Self(mode: plan.chargeMode, rateBasisPoints: plan.monthlyRateBasisPoints ?? PayLaterRule.latest(for: provider)?.monthlyRateBasisPoints)
    }

    /// Fee and tax on an amount. A provider's fixed fee comes with its monthly rate.
    func charges(financedSen: Int, tenure: Int, taxBasisPoints: Int, provider: PayLaterProvider) -> (feeSen: Int, taxSen: Int) {
        var charges = PayLaterMath.charges(financedSen: financedSen, tenure: tenure, mode: mode, rateBasisPoints: rateBasisPoints ?? 0, taxBasisPoints: taxBasisPoints)
        if mode == .perMonth, financedSen > 0 { charges.feeSen += PayLaterRule.latest(for: provider)?.flatFeeSen(financedSen: financedSen) ?? 0 }
        return charges
    }
}

/// How charges are worked out when Trekk estimates them.
enum PayLaterChargeMode: String, CaseIterable, Codable, Sendable {
    /// No charge.
    case none
    /// Flat rate per month of tenure on the financed amount.
    case perMonth
    /// Flat yearly rate, charged pro rata on the financed amount.
    case perYear
    /// Yearly rate on the reducing balance (equal monthly payments).
    case reducing

    var title: String {
        switch self {
        case .none: "0%"
        case .perMonth: "%/mo"
        case .perYear: "%/yr"
        case .reducing: "Reducing"
        }
    }
}

struct PayLaterInstalment: Codable, Equatable, Sendable, Identifiable {
    var number: Int
    var dueDate: Date
    var amountSen: Int
    var id: Int { number }
}

enum PayLaterAdjustmentKind: String, CaseIterable, Codable, Sendable {
    case refund, cancellation, feeCorrection

    var title: String {
        switch self {
        case .refund: "Refund"
        case .cancellation: "Cancellation"
        case .feeCorrection: "Fee correction"
        }
    }
}

/// A change after purchase. Negative deltas reduce what is owed, positive ones add to it.
struct PayLaterAdjustment: Codable, Equatable, Sendable, Identifiable {
    var id = UUID()
    var kind: PayLaterAdjustmentKind
    var date: Date
    var principalDeltaSen: Int
    var feeDeltaSen: Int
    var note: String?
    /// The refund or expense on the PayLater account that keeps its balance in step.
    var transactionID: UUID?

    var totalDeltaSen: Int { principalDeltaSen + feeDeltaSen }
}

struct PayLaterAccount: Identifiable, Equatable, Sendable {
    /// Same id as the Trekk `Account` it describes.
    var id: UUID
    var provider: PayLaterProvider
    var creditLimitSen: Int?
    var availableLimitSen: Int?
    /// When the user last typed the limits. They are never live figures from the provider.
    var limitsUpdatedAt: Date?
    var billingDay: Int
    var dueDay: Int
    var remindersOn: Bool
    var reminderDaysBefore: Int
    /// A postpaid line (e.g. Grab PayLater) whose bill changes each month; each statement is one purchase.
    var isRunningBalance = false
    var logo: Data? = nil
}

struct PayLaterPurchase: Identifiable, Equatable, Sendable {
    var id = UUID()
    var accountID: UUID
    var item = ""
    var merchant: String?
    var purchaseDate = Date.now
    var originalPriceSen = 0
    var discountSen = 0
    var downPaymentSen = 0
    var downPaymentAccountID: UUID?
    var tenure = 1
    /// Fees and tax as entered or estimated. Informational: the schedule total decides what is owed.
    var feesSen = 0
    var taxSen = 0
    var method: PayLaterAmountMethod = .confirmedTotal
    /// Snapshot of the rule used for an estimate, kept even if the rule changes later.
    var ruleID: String?
    var monthlyRateBasisPoints: Int?
    var taxBasisPoints: Int?
    /// The agreed schedule. Adjustments are applied on top by `effectiveInstalments`, never written into it.
    var schedule: [PayLaterInstalment] = []
    var adjustments: [PayLaterAdjustment] = []
    var categoryID: UUID?
    var expenseTransactionID: UUID?
    var downPaymentTransactionID: UUID?
    /// A confirmed late charge rather than a purchase.
    var isCharge = false
    var chargeMode: PayLaterChargeMode = .perMonth
    /// The account instalments are usually paid from; prefilled when paying or ticking in Bills.
    var paidFromAccountID: UUID?
    /// Instalments paid before tracking started. They count as paid without creating transactions.
    var paidBeforeCount = 0
    var tracksInBills = false
    var paymentMode: SubscriptionPayment = .onCheck
    /// Instalments ticked in Bills with "Reminder only": paid outside Trekk, no transaction.
    var reminderPaidNumbers: [Int] = []
    /// Automatic payments have been recorded for instalments due up to this day.
    var autoProcessedThrough: Date?
    var logo: Data?
    var createdAt = Date.now
    var updatedAt = Date.now
    var extra = PayLaterExtra()

    /// The category with its subcategory, for the plan and every payment made for it.
    var pick: CategoryPick {
        get { CategoryPick(categoryID, extra) }
        set { categoryID = newValue.categoryID; extra.take(newValue) }
    }

    /// Without charges there is nothing to guess.
    var isEstimate: Bool { method.isEstimate && chargeMode != .none }
    var financedSen: Int { originalPriceSen - discountSen - downPaymentSen }
    var agreedTotalSen: Int { schedule.reduce(0) { $0 + $1.amountSen } }
    var adjustmentTotalSen: Int { adjustments.reduce(0) { $0 + $1.totalDeltaSen } }
    var totalRepaymentSen: Int { agreedTotalSen + adjustmentTotalSen }
    /// Everything paid beyond the price after discount: fees, profit and tax, after corrections.
    var extraCostSen: Int {
        isCharge ? totalRepaymentSen : agreedTotalSen - financedSen + adjustments.reduce(0) { $0 + $1.feeDeltaSen }
    }

    var effectiveInstalments: [PayLaterInstalment] { PayLaterMath.apply(adjustments, to: schedule) }
}

enum PayLaterMath {
    /// Fee and tax for an estimate, each rounded half up to the sen.
    static func estimatedCharges(financedSen: Int, tenure: Int, monthlyRateBasisPoints: Int,
                                 taxBasisPoints: Int, free: Bool) -> (feeSen: Int, taxSen: Int) {
        guard !free, financedSen > 0, tenure > 0, monthlyRateBasisPoints > 0 else { return (0, 0) }
        let fee = (financedSen * monthlyRateBasisPoints * tenure + 5_000) / 10_000
        let tax = (fee * taxBasisPoints + 5_000) / 10_000
        return (fee, tax)
    }

    /// Fee for a charge mode, half up to the sen. Reducing balance uses Decimal for the annuity, never floating point.
    static func charges(financedSen: Int, tenure: Int, mode: PayLaterChargeMode, rateBasisPoints: Int,
                        taxBasisPoints: Int) -> (feeSen: Int, taxSen: Int) {
        guard financedSen > 0, tenure > 0, rateBasisPoints > 0 else { return (0, 0) }
        let fee: Int
        switch mode {
        case .none: return (0, 0)
        case .perMonth: fee = (financedSen * rateBasisPoints * tenure + 5_000) / 10_000
        case .perYear: fee = (financedSen * rateBasisPoints * tenure + 60_000) / 120_000
        case .reducing: fee = reducingMonthlySen(financedSen: financedSen, tenure: tenure, yearlyBasisPoints: rateBasisPoints) * tenure - financedSen
        }
        return (fee, (fee * taxBasisPoints + 5_000) / 10_000)
    }

    /// Equal monthly payment on a reducing balance: P·r / (1 − (1 + r)^−n), r = yearly rate / 12, rounded half up.
    static func reducingMonthlySen(financedSen: Int, tenure: Int, yearlyBasisPoints: Int) -> Int {
        let rate = Decimal(yearlyBasisPoints) / Decimal(120_000)
        let growth = pow(1 + rate, tenure)
        guard growth > 1 else { return (financedSen + tenure - 1) / tenure }
        var payment = Decimal(financedSen) * rate * growth / (growth - 1)
        var rounded = Decimal()
        NSDecimalRound(&rounded, &payment, 0, .plain)
        return NSDecimalNumber(decimal: rounded).intValue
    }

    /// A schedule from the lender's figures: the first payment, then the monthly payment.
    static func schedule(first: Int, monthly: Int, count: Int, firstDue: Date, every days: Int? = nil) -> [PayLaterInstalment] {
        dueDates(from: firstDue, count: count, every: days).enumerated().map {
            PayLaterInstalment(number: $0.offset + 1, dueDate: $0.element, amountSen: $0.offset == 0 ? first : monthly)
        }
    }

    /// Splits `total` into `count` parts that sum exactly to it. Equal parts; the last carries the leftover sen.
    static func split(_ total: Int, into count: Int) -> [Int] {
        guard count > 0 else { return [] }
        let base = total / count
        var parts = Array(repeating: base, count: count)
        parts[count - 1] += total - base * count
        return parts
    }

    /// Monthly due dates on the first date's day of month, clamped to short months (31 Jan, 28 Feb, 31 Mar).
    static func monthlyDates(from first: Date, count: Int, calendar: Calendar = Ledger.calendar) -> [Date] {
        let start = calendar.startOfDay(for: first)
        let day = calendar.component(.day, from: start)
        guard let month = calendar.dateInterval(of: .month, for: start)?.start else { return [] }
        return (0..<max(count, 0)).compactMap { offset in
            guard let target = calendar.date(byAdding: .month, value: offset, to: month),
                  let days = calendar.range(of: .day, in: .month, for: target) else { return nil }
            return calendar.date(byAdding: .day, value: min(day, days.count) - 1, to: target)
        }
    }

    /// Every so many days, or monthly.
    static func dueDates(from first: Date, count: Int, every days: Int?, calendar: Calendar = Ledger.calendar) -> [Date] {
        guard let days else { return monthlyDates(from: first, count: count, calendar: calendar) }
        let start = calendar.startOfDay(for: first)
        return (0..<max(count, 0)).compactMap { calendar.date(byAdding: .day, value: $0 * days, to: start) }
    }

    /// An edited plan keeps the steps its dates have.
    static func daysApart(_ schedule: [PayLaterInstalment], _ provider: PayLaterProvider) -> Int? {
        guard let days = provider.daysApart, let first = schedule.first, schedule.count > 1 else { return provider.daysApart }
        return schedule.map(\.dueDate) == dueDates(from: first.dueDate, count: schedule.count, every: days) ? days : nil
    }

    /// When a new plan's first instalment falls. `account`: the provider's, with its billing cycle.
    static func firstDue(_ provider: PayLaterProvider, purchase: Date, tenure: Int, account: PayLaterAccount?) -> Date {
        let day = Ledger.calendar.startOfDay(for: purchase)
        let nextMonth = Ledger.calendar.date(byAdding: .month, value: 1, to: day) ?? day
        switch provider {
        case .atome: return Ledger.calendar.date(byAdding: .day, value: 1, to: day) ?? day
        case .grab where tenure > 1: return day
        case .boost: return nextMonth
        default: break
        }
        if let account { return firstDueDate(purchase: purchase, billingDay: account.billingDay, dueDay: account.dueDay) }
        return provider == .tiktok ? firstDueDate(purchase: purchase, billingDay: 1, dueDay: 10) : nextMonth
    }

    static func schedule(total: Int, count: Int, firstDue: Date, every days: Int? = nil) -> [PayLaterInstalment] {
        zip(dueDates(from: firstDue, count: count, every: days), split(total, into: count)).enumerated().map {
            PayLaterInstalment(number: $0.offset + 1, dueDate: $0.element.0, amountSen: $0.element.1)
        }
    }

    /// Rebuilds a schedule after an edit. Instalments due before `today` were already billed, and a payment covers exactly
    /// the `settled` ones, so both stay as they were; the rest of `total` is spread over the others. Nil if none is left
    /// but the totals differ (the user then enters the exact schedule).
    static func rebuild(existing: [PayLaterInstalment], total: Int, count: Int, firstDue: Date,
                        today: Date, every days: Int? = nil, settled: Set<Int> = [], calendar: Calendar = Ledger.calendar) -> [PayLaterInstalment]? {
        let startOfToday = calendar.startOfDay(for: today)
        let dates = dueDates(from: firstDue, count: count, every: days, calendar: calendar)
        let kept = existing.filter { $0.number <= count && ($0.dueDate < startOfToday || settled.contains($0.number)) }
        let keptSum = kept.reduce(0) { $0 + $1.amountSen }
        let open = Set(1...max(count, 1)).subtracting(kept.map(\.number)).sorted()
        if open.isEmpty { return keptSum == total ? kept.sorted { $0.number < $1.number } : nil }
        // While the kept ones are as the total splits, so are the rest: the leftover sen stay on the last, as the lender has it.
        let whole = split(total, into: count)
        let parts = kept.allSatisfy { whole[$0.number - 1] == $0.amountSen } ? open.map { whole[$0 - 1] } : split(total - keptSum, into: open.count)
        return (kept + zip(open, parts).map { PayLaterInstalment(number: $0, dueDate: dates[$0 - 1], amountSen: $1) })
            .sorted { $0.number < $1.number }
    }

    /// Applies adjustments in date order. A reduction is spread over instalments due on or after its date;
    /// any rest comes off the latest instalments (a reduction larger than what is left becomes zeros, and the
    /// payments already made then show as credit). An increase is spread over instalments due on or after its
    /// date, or added to the last one.
    static func apply(_ adjustments: [PayLaterAdjustment], to schedule: [PayLaterInstalment],
                      calendar: Calendar = Ledger.calendar) -> [PayLaterInstalment] {
        var lines = schedule.sorted { $0.number < $1.number }
        guard !lines.isEmpty else { return lines }
        for adjustment in adjustments.sorted(by: { $0.date < $1.date }) {
            let day = calendar.startOfDay(for: adjustment.date)
            let future = lines.indices.filter { lines[$0].dueDate >= day }
            let delta = adjustment.totalDeltaSen
            if delta > 0 {
                let targets = future.isEmpty ? [lines.count - 1] : future
                for (index, part) in zip(targets, split(delta, into: targets.count)) { lines[index].amountSen += part }
            } else if delta < 0 {
                var rest = -delta
                let futureTotal = future.reduce(0) { $0 + lines[$1].amountSen }
                let fromFuture = min(rest, futureTotal)
                // Spread the reduction in proportion to what each future instalment still holds.
                var taken = 0
                for (position, index) in future.enumerated() {
                    let share = position == future.count - 1
                        ? fromFuture - taken
                        : fromFuture * lines[index].amountSen / max(futureTotal, 1)
                    let cut = min(share, lines[index].amountSen)
                    lines[index].amountSen -= cut
                    taken += cut
                }
                rest -= taken
                for index in lines.indices.reversed() where rest > 0 {
                    let cut = min(rest, lines[index].amountSen)
                    lines[index].amountSen -= cut
                    rest -= cut
                }
            }
        }
        return lines
    }

    /// Late charge a provider describes for an unpaid bill. A warning until the user confirms it was charged.
    static func possibleLateCharge(provider: PayLaterProvider, unpaidSen: Int) -> Int? {
        guard unpaidSen > 0 else { return nil }
        switch provider {
        case .spaylater: return min(1_000, unpaidSen)
        case .tiktok, .grab: return 1_000
        case .atome: return 2_300
        case .lazada: return 3_000
        case .boost, .custom: return nil
        }
    }

    /// First due date after a purchase on a bill-day / due-day cycle: the next bill on or after the day after
    /// the purchase, then the next due day after that bill.
    /// The next date on the due day of month, on or after `date` (short months use their last day).
    static func nextDueDate(onOrAfter date: Date, dueDay: Int, calendar: Calendar = Ledger.calendar) -> Date {
        nextDate(onOrAfter: date, day: dueDay, calendar: calendar)
    }

    /// With bill day = due day (no separate bill date known), the first due date is the next due day after the purchase.
    static func firstDueDate(purchase: Date, billingDay: Int, dueDay: Int, calendar: Calendar = Ledger.calendar) -> Date {
        let dayAfter = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: purchase)) ?? purchase
        if billingDay == dueDay { return nextDate(onOrAfter: dayAfter, day: dueDay, calendar: calendar) }
        let bill = nextDate(onOrAfter: dayAfter, day: billingDay, calendar: calendar)
        let dueFrom = calendar.date(byAdding: .day, value: 1, to: bill) ?? bill
        return nextDate(onOrAfter: dueDay > billingDay ? bill : dueFrom, day: dueDay, calendar: calendar)
    }

    private static func nextDate(onOrAfter date: Date, day: Int, calendar: Calendar) -> Date {
        let start = calendar.startOfDay(for: date)
        for offset in 0..<3 {
            guard let month = calendar.dateInterval(of: .month, for: start)?.start,
                  let target = calendar.date(byAdding: .month, value: offset, to: month),
                  let days = calendar.range(of: .day, in: .month, for: target),
                  let candidate = calendar.date(byAdding: .day, value: min(max(day, 1), days.count) - 1, to: target)
            else { continue }
            if candidate >= start { return candidate }
        }
        return start
    }
}

// MARK: - Bills and payments

enum PayLaterBillStatus: Equatable, Sendable {
    case upcoming, dueToday, partiallyPaid, paid, paidLate, overdue

    var title: String {
        switch self {
        case .upcoming: "Upcoming"
        case .dueToday: "Due today"
        case .partiallyPaid: "Partially paid"
        case .paid: "Paid"
        case .paidLate: "Paid late"
        case .overdue: "Overdue"
        }
    }
}

/// One instalment with what has been paid towards it.
struct PayLaterLine: Identifiable, Equatable, Sendable {
    struct ID: Hashable, Sendable {
        let purchaseID: UUID
        let number: Int
    }

    let purchaseID: UUID
    let accountID: UUID
    let item: String
    let number: Int
    let count: Int
    let dueDate: Date
    let amountSen: Int
    let isEstimate: Bool
    let isCharge: Bool
    var paidSen = 0
    /// Date of the payment that cleared it.
    var paidOn: Date?
    /// Paid before tracking or ticked as reminder-only: no payment transaction behind it.
    var paidOutside = false

    var id: ID { ID(purchaseID: purchaseID, number: number) }
    var remainingSen: Int { amountSen - paidSen }
}

/// How one instalment stands. What was paid towards an unpaid one is said beside it, so an overdue one always says so.
enum PayLaterLineStatus: Sendable {
    case paid, paidEarly, paidLate, overdue, dueToday, upcoming

    var title: String {
        switch self {
        case .paid: "Paid"
        case .paidEarly: "Paid early"
        case .paidLate: "Paid late"
        case .overdue: "Overdue"
        case .dueToday: "Due today"
        case .upcoming: "Upcoming"
        }
    }
}

extension PayLaterLine {
    func status(today: Date, calendar: Calendar = Ledger.calendar) -> PayLaterLineStatus {
        let day = calendar.startOfDay(for: today)
        if remainingSen <= 0 {
            guard let paid = paidOn.map({ calendar.startOfDay(for: $0) }) else { return .paid }
            return paid > dueDate ? .paidLate : paid < dueDate ? .paidEarly : .paid
        }
        return dueDate < day ? .overdue : dueDate == day ? .dueToday : .upcoming
    }
}

extension PayLaterPurchase {
    /// What a plan with nothing left to pay is called, and an instalment that a refund or cancellation brought to zero.
    var endTitle: String {
        if adjustments.contains(where: { $0.kind == .cancellation }) { return "Cancelled" }
        return totalRepaymentSen == 0 ? "Refunded" : "Paid off"
    }
    var emptyInstalmentTitle: String {
        if adjustments.contains(where: { $0.kind == .cancellation }) { return "Cancelled" }
        return adjustments.contains { $0.kind == .refund } ? "Refunded" : "Nothing due"
    }
}

struct PayLaterPayment: Equatable, Sendable {
    let id: UUID
    let accountID: UUID
    let date: Date
    let amountSen: Int
    /// A payment made for one plan (or one instalment) goes there first, then to the oldest unpaid instalment.
    var purchaseID: UUID? = nil
    var instalment: Int? = nil
}

/// All instalments on one PayLater account due in the same KL month: the provider's monthly bill.
struct PayLaterBill: Identifiable, Equatable, Sendable {
    struct ID: Hashable, Sendable {
        let accountID: UUID
        let month: Date
    }

    let accountID: UUID
    let month: Date
    let dueDate: Date
    let lines: [PayLaterLine]

    var id: ID { ID(accountID: accountID, month: month) }
    var totalSen: Int { lines.reduce(0) { $0 + $1.amountSen } }
    var paidSen: Int { lines.reduce(0) { $0 + $1.paidSen } }
    var remainingSen: Int { totalSen - paidSen }
    var hasEstimate: Bool { lines.contains { $0.isEstimate && $0.remainingSen > 0 } }

    func status(today: Date, calendar: Calendar = Ledger.calendar) -> PayLaterBillStatus {
        let day = calendar.startOfDay(for: today)
        if remainingSen <= 0 {
            let late = lines.contains { line in
                guard let paidOn = line.paidOn else { return false }
                return calendar.startOfDay(for: paidOn) > calendar.startOfDay(for: line.dueDate)
            }
            return late ? .paidLate : .paid
        }
        if dueDate < day { return .overdue }
        if dueDate == day { return .dueToday }
        return paidSen > 0 ? .partiallyPaid : .upcoming
    }
}

struct PayLaterLedger: Equatable, Sendable {
    let lines: [PayLaterLine]
    let bills: [PayLaterBill]
    /// Payments beyond everything owed, per account.
    let creditSen: [UUID: Int]

    /// Payments go to each account's oldest unpaid instalment first, the way a provider clears its oldest bill.
    /// Nothing is stored about which payment paid what, so editing or deleting a payment or purchase always
    /// leaves a consistent picture.
    init(purchases: [PayLaterPurchase], payments: [PayLaterPayment], calendar: Calendar = Ledger.calendar) {
        var lines: [PayLaterLine] = []
        var credit: [UUID: Int] = [:]
        for (accountID, accountPurchases) in Dictionary(grouping: purchases, by: \.accountID) {
            var accountLines = accountPurchases.flatMap { purchase in
                let instalments = purchase.effectiveInstalments
                let outside = Set(purchase.reminderPaidNumbers).union(purchase.paidBeforeCount > 0 ? Array(1...purchase.paidBeforeCount) : [])
                return instalments.map {
                    var line = PayLaterLine(purchaseID: purchase.id, accountID: accountID,
                                            item: purchase.isCharge ? "Late charge" : purchase.title,
                                            number: $0.number, count: instalments.count,
                                            dueDate: calendar.startOfDay(for: $0.dueDate), amountSen: $0.amountSen,
                                            isEstimate: purchase.isEstimate, isCharge: purchase.isCharge)
                    if outside.contains($0.number) {
                        line.paidSen = line.amountSen
                        line.paidOn = line.dueDate
                        line.paidOutside = true
                    }
                    return line
                }
            }
            .filter { $0.amountSen > 0 }
            .sorted {
                if $0.dueDate != $1.dueDate { return $0.dueDate < $1.dueDate }
                if $0.purchaseID != $1.purchaseID { return $0.purchaseID.uuidString < $1.purchaseID.uuidString }
                return $0.number < $1.number
            }
            let accountPayments = payments.filter { $0.accountID == accountID }
                .sorted { $0.date == $1.date ? $0.id.uuidString < $1.id.uuidString : $0.date < $1.date }
            for payment in accountPayments {
                var left = payment.amountSen
                // Targeted instalment, then the rest of its plan, then the account's oldest unpaid instalment.
                let all = Array(accountLines.indices)
                let plan = all.filter { accountLines[$0].purchaseID == payment.purchaseID }
                let target = plan.filter { accountLines[$0].number == payment.instalment }
                var seen = Set<Int>()
                for index in target + plan + all where left > 0 && seen.insert(index).inserted {
                    let take = min(left, accountLines[index].remainingSen)
                    guard take > 0 else { continue }
                    accountLines[index].paidSen += take
                    left -= take
                    if accountLines[index].remainingSen == 0 { accountLines[index].paidOn = payment.date }
                }
                if left > 0 { credit[accountID, default: 0] += left }
            }
            lines += accountLines
        }
        // Payments to an account with no purchases are all credit.
        let known = Set(purchases.map(\.accountID))
        for payment in payments where !known.contains(payment.accountID) {
            credit[payment.accountID, default: 0] += payment.amountSen
        }
        self.lines = lines
        creditSen = credit
        let grouped = Dictionary(grouping: lines) { (line: PayLaterLine) -> PayLaterBill.ID in
            PayLaterBill.ID(accountID: line.accountID, month: Ledger.startOfMonth(containing: line.dueDate))
        }
        let unsorted: [PayLaterBill] = grouped.map { id, lines in
            PayLaterBill(accountID: id.accountID, month: id.month,
                         dueDate: lines.map(\.dueDate).min() ?? id.month, lines: lines)
        }
        bills = unsorted.sorted {
            $0.dueDate == $1.dueDate ? $0.accountID.uuidString < $1.accountID.uuidString : $0.dueDate < $1.dueDate
        }
    }

    var outstandingSen: Int { lines.reduce(0) { $0 + $1.remainingSen } }

    func outstandingSen(for accountID: UUID) -> Int {
        lines.filter { $0.accountID == accountID }.reduce(0) { $0 + $1.remainingSen }
    }

    func paidSen(for purchaseID: UUID) -> Int {
        lines.filter { $0.purchaseID == purchaseID }.reduce(0) { $0 + $1.paidSen }
    }

    func remainingSen(for purchaseID: UUID) -> Int {
        lines.filter { $0.purchaseID == purchaseID }.reduce(0) { $0 + $1.remainingSen }
    }

    func lines(for purchaseID: UUID) -> [PayLaterLine] {
        lines.filter { $0.purchaseID == purchaseID }.sorted { $0.number < $1.number }
    }

    func paidCount(for purchaseID: UUID) -> Int {
        lines(for: purchaseID).filter { $0.remainingSen == 0 }.count
    }

    func nextLine(for purchaseID: UUID) -> PayLaterLine? {
        lines.filter { $0.purchaseID == purchaseID && $0.remainingSen > 0 }.min { $0.dueDate < $1.dueDate }
    }

    /// The earliest bill with something left to pay (overdue bills first).
    func nextBill() -> PayLaterBill? { bills.first { $0.remainingSen > 0 } }

    /// What to pay next: every overdue bill, then each provider's next one, the nearest first. Later months of the same
    /// provider are in the full schedule.
    func upcoming(today: Date, limit: Int = 4) -> [PayLaterBill] {
        let open = bills.filter { $0.remainingSen > 0 }
        var seen = Set<UUID>()
        let next = open.filter { $0.status(today: today) != .overdue && seen.insert($0.accountID).inserted }
        return open.filter { $0.status(today: today) == .overdue } + next.prefix(limit)
    }

    /// When the last unpaid instalment is due, of one plan or of everything.
    func lastDue(for purchaseID: UUID? = nil) -> Date? {
        lines.filter { $0.remainingSen > 0 && (purchaseID == nil || $0.purchaseID == purchaseID) }.map(\.dueDate).max()
    }

    /// Unpaid amounts, split into confirmed and estimated, due before `today + days` (overdue included).
    func dueWithin(days: Int, today: Date, calendar: Calendar = Ledger.calendar) -> (confirmedSen: Int, estimatedSen: Int) {
        let start = calendar.startOfDay(for: today)
        let end = calendar.date(byAdding: .day, value: days + 1, to: start) ?? start
        var confirmed = 0
        var estimated = 0
        for line in lines where line.dueDate < end {
            if line.isEstimate { estimated += line.remainingSen } else { confirmed += line.remainingSen }
        }
        return (confirmed, estimated)
    }

    /// Instalments due per KL month, from the month containing `from`, for `months` months.
    func monthlyCommitments(from: Date, months: Int) -> [(month: Date, confirmedSen: Int, estimatedSen: Int)] {
        let first = Ledger.startOfMonth(containing: from)
        return (0..<months).compactMap { offset in
            guard let month = Ledger.calendar.date(byAdding: .month, value: offset, to: first) else { return nil }
            var confirmed = 0
            var estimated = 0
            for line in lines where Ledger.startOfMonth(containing: line.dueDate) == month {
                if line.isEstimate { estimated += line.amountSen } else { confirmed += line.amountSen }
            }
            return (month, confirmed, estimated)
        }
    }

    /// Possible late charges on overdue bills that have no confirmed charge yet. Never part of the debt.
    func possibleLateCharges(accounts: [PayLaterAccount], purchases: [PayLaterPurchase],
                             today: Date) -> [(bill: PayLaterBill, sen: Int)] {
        let providers = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0.provider) })
        let charged = Set(purchases.filter(\.isCharge).compactMap { purchase in
            purchase.schedule.first.map { PayLaterBill.ID(accountID: purchase.accountID,
                                                          month: Ledger.startOfMonth(containing: $0.dueDate)) }
        })
        return bills.compactMap { bill in
            guard bill.status(today: today) == .overdue, !charged.contains(bill.id),
                  let provider = providers[bill.accountID],
                  let sen = PayLaterMath.possibleLateCharge(provider: provider, unpaidSen: bill.remainingSen)
            else { return nil }
            return (bill, sen)
        }
    }
}

/// This month's instalments beside income and the repayment budget. Paid ones count too: it is the month's burden, not what is left.
struct RepaymentLoad: Equatable, Sendable {
    let dueSen: Int
    /// Recurring income a month, or last month's income when none is set up. 0 when neither is known.
    let incomeSen: Int
    /// 0 when there is none.
    let budgetSen: Int

    /// The debt service ratio in percent, nil without an income.
    var ratio: Int? { incomeSen > 0 ? (dueSen * 100 + incomeSen / 2) / incomeSen : nil }
    /// Below zero when the instalments are more than the budget.
    var budgetLeftSen: Int { budgetSen - dueSen }

    init(ledger: PayLaterLedger, recurring: [RecurringTransaction], transactions: [Transaction], budgetSen: Int, today: Date) {
        let month = ledger.monthlyCommitments(from: today, months: 1).first
        dueSen = (month?.confirmedSen ?? 0) + (month?.estimatedSen ?? 0)
        self.budgetSen = budgetSen
        let regular = recurring.filter { $0.isRunning && $0.type == .income }.reduce(0) { $0 + $1.monthlySen }
        let lastMonth = Ledger.calendar.date(byAdding: .month, value: -1, to: Ledger.startOfMonth(containing: today)) ?? today
        incomeSen = regular > 0 ? regular : max(Ledger.totals(for: transactions, inMonthOf: lastMonth).incomeSen, 0)
    }
}

extension Transaction {
    /// The instalment a payment was made for, recorded here or matched.
    var paidInstalment: Int? { payLaterInstalment ?? extra.matchedPayment.flatMap { $0 > 0 ? $0 : nil } }
}

/// A bank alert may have logged an instalment's payment before it is recorded here. Trekk only asks; what it links by
/// itself is in `PlanPayments`. Ported to Android in `domain/PayLater.kt`; change both.
struct LoggedPaymentFound: Error {
    /// The user's answer: ask, link this row, or record another payment.
    enum Answer { case ask, this(UUID), another }

    /// Closest to the payment's date first.
    let payments: [Transaction]
    /// What was ticked or typed. A payment of more than that covers other instalments too.
    var amountSen: Int?

    static func candidates(_ amountSen: Int, from accountID: UUID, on date: Date, in transactions: [Transaction]) -> [Transaction] {
        func gap(_ t: Transaction) -> TimeInterval { t.occurredAt.map { abs($0.timeIntervalSince(date)) } ?? .infinity }
        return transactions.filter {
            $0.status == .confirmed && $0.type == .expense && $0.amountSen == amountSen && $0.accountID == accountID
                && !$0.paysPlan && $0.subscriptionPayment == nil && $0.extra.debtID == nil && $0.extra.groupID == nil && gap($0) <= 7 * 86_400
        }.sorted { (gap($0), $0.id.uuidString) < (gap($1), $1.id.uuidString) }
    }
}

extension PayLaterLedger {
    /// Repayments: expenses recorded for a plan (the spending happens when an instalment is paid), plus
    /// transfers into a PayLater account written by builds before 65.
    static func payments(from transactions: [Transaction], purchases: [PayLaterPurchase],
                         accountIDs: Set<UUID>) -> [PayLaterPayment] {
        let accountFor = Dictionary(purchases.map { ($0.id, $0.accountID) }, uniquingKeysWith: { first, _ in first })
        return transactions.flatMap { t -> [PayLaterPayment] in
            guard t.status == .confirmed, let amount = t.amountSen, let date = t.occurredAt else { return [] }
            // One payment for several instalments counts for each of them.
            if t.type == .expense, !t.planParts.isEmpty {
                return t.planParts.compactMap { part in
                    accountFor[part.purchaseID].map {
                        PayLaterPayment(id: t.id, accountID: $0, date: date, amountSen: part.amountSen, purchaseID: part.purchaseID, instalment: part.instalment)
                    }
                }
            }
            if t.type == .expense, let purchaseID = t.payLaterPurchaseID, let account = accountFor[purchaseID] {
                return [PayLaterPayment(id: t.id, accountID: account, date: date, amountSen: amount,
                                        purchaseID: purchaseID, instalment: t.paidInstalment)]
            }
            if t.type == .transfer, let to = t.destinationAccountID, accountIDs.contains(to) {
                return [PayLaterPayment(id: t.id, accountID: to, date: date, amountSen: amount,
                                        purchaseID: t.payLaterPurchaseID, instalment: t.paidInstalment)]
            }
            return []
        }
    }
}
