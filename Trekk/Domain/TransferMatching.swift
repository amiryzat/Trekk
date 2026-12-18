import Foundation

enum TransferMatch: Equatable, Sendable {
    case none
    case matched(Transaction)
    case ambiguous
}

enum TransferMatcher {
    static let window: TimeInterval = 10 * 60

    static func match(_ draft: TransactionDraft, against transactions: [Transaction]) -> TransferMatch {
        guard draft.source == .notification,
              draft.paymentMethod == .bankTransfer,
              draft.type == .expense || draft.type == .income,
              let amount = draft.amountSen,
              let occurredAt = draft.occurredAt,
              let accountID = draft.accountID else { return .none }

        let opposite: TransactionType = draft.type == .expense ? .income : .expense
        let candidates = transactions.filter {
            $0.status == .confirmed &&
            $0.source == .notification &&
            $0.paymentMethod == .bankTransfer &&
            $0.type == opposite &&
            $0.amountSen == amount &&
            $0.accountID != nil &&
            $0.accountID != accountID &&
            $0.destinationAccountID == nil &&
            $0.occurredAt.map { abs($0.timeIntervalSince(occurredAt)) <= window } == true
        }

        if candidates.count == 1 { return .matched(candidates[0]) }
        guard candidates.count > 1 else { return .none }

        let sameName = candidates.filter { namesMatch($0.merchant, draft.merchant) }
        return sameName.count == 1 ? .matched(sameName[0]) : .ambiguous
    }

    private static func namesMatch(_ lhs: String?, _ rhs: String?) -> Bool {
        // Saved names are shortened and the incoming one isn't yet; the key ignores that difference.
        guard let lhs = CategoryRules.merchantKey(lhs), let rhs = CategoryRules.merchantKey(rhs) else { return false }
        return lhs == rhs
    }
}
