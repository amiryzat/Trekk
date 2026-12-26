import Foundation

// Ported to Android in `domain/MoneyPlan.kt`; change both, words included.

/// How the month's income is meant to be shared out. One for the whole account.
struct MoneyPlan: SyncedItem {
    static let kind = "moneyPlan"
    static let planID = UUID(stable: "moneyPlan")

    var id = planID
    var needsPercent = 50
    var wantsPercent = 30
    var savingsPercent = 20
    /// The user's own figure for a month's income. Nil uses the income recorded in the month.
    var incomeSen: Int?

    var totalPercent: Int { needsPercent + wantsPercent + savingsPercent }
    var isValid: Bool { min(needsPercent, wantsPercent, savingsPercent) >= 0 && totalPercent == 100 }

    /// Every phone picks the same one, should there ever be two.
    static func current(_ plans: [MoneyPlan]) -> MoneyPlan {
        plans.filter(\.isValid).min { ($0.id == planID ? 0 : 1, $0.id.uuidString) < ($1.id == planID ? 0 : 1, $1.id.uuidString) } ?? MoneyPlan()
    }

    /// What Trekk assumes for its own default categories until the user decides. Never stored.
    static func suggestion(for name: String) -> Bool? {
        switch CategoryRules.categoryKey(name) {
        case "food", "groceries", "transport", "bills", "health", "home", "education", "family", "finance": true
        case "subscriptions", "shopping", "entertainment", "personal care", "travel", "gifts donations": false
        default: nil
        }
    }
}

extension Category {
    /// True a need, false a want, nil not decided.
    var countsAsNeed: Bool? { extra.isNeed ?? MoneyPlan.suggestion(for: name) }
}

/// One month measured against the plan.
struct MoneyPlanMonth: Equatable, Sendable {
    let incomeSen: Int
    let needsSen: Int
    let wantsSen: Int
    /// Spending in categories that are neither yet, or without a category.
    let undecidedSen: Int
    let needsTargetSen: Int
    let wantsTargetSen: Int
    let savingsTargetSen: Int
    /// Income minus all spending.
    var savedSen: Int { incomeSen - needsSen - wantsSen - undecidedSen }

    init(_ plan: MoneyPlan, month: Date, transactions: [Transaction], categories: [Category]) {
        let kinds = Dictionary(categories.map { ($0.id, $0.countsAsNeed) }, uniquingKeysWith: { a, _ in a })
        let period = ReportPeriod(.month, containing: month)
        var sums: [Bool?: Int] = [:], income = 0
        for t in transactions where period.contains(t.occurredAt) {
            sums[t.categoryID.flatMap { kinds[$0] ?? nil }, default: 0] += t.spendingSen
            income += t.incomeSen
        }
        incomeSen = plan.incomeSen ?? income
        needsSen = sums[true] ?? 0
        wantsSen = sums[false] ?? 0
        undecidedSen = sums[nil] ?? 0
        needsTargetSen = incomeSen * plan.needsPercent / 100
        wantsTargetSen = incomeSen * plan.wantsPercent / 100
        savingsTargetSen = incomeSen - needsTargetSen - wantsTargetSen // the odd sen goes here, so the three add up
    }
}
