import Foundation

enum TransferMatch: Equatable, Sendable {
    case none
    case matched(Transaction)
    case ambiguous
}

enum TransferMatcher {
    static let window: TimeInterval = 10 * 60

    /// `ownNames` comes from all payments when `transactions` holds only some of them.
    static func match(_ draft: TransactionDraft, against transactions: [Transaction], ownNames: Set<String>? = nil) -> TransferMatch {
        let names = ownNames ?? OwnTransfers.ownNames(transactions)
        guard draft.source == .notification,
              OwnTransfers.isMove(draft.type, draft.paymentMethod, draft.merchant, names),
              draft.type == .expense || draft.type == .income,
              let amount = draft.amountSen,
              let occurredAt = draft.occurredAt,
              let accountID = draft.accountID else { return .none }

        let opposite: TransactionType = draft.type == .expense ? .income : .expense
        let candidates = transactions.filter {
            $0.status == .confirmed &&
            $0.source == .notification &&
            OwnTransfers.isMove($0.type, $0.paymentMethod, $0.detectedName, names) &&
            (draft.type == .expense ? OwnTransfers.fits(draft.paymentMethod, sender: $0.detectedName, names)
                : OwnTransfers.fits($0.paymentMethod, sender: draft.merchant, names)) &&
            $0.type == opposite &&
            $0.amountSen == amount &&
            $0.accountID != nil &&
            $0.accountID != accountID &&
            $0.destinationAccountID == nil &&
            $0.payLaterPurchaseID == nil && $0.extra.groupID == nil &&
            $0.occurredAt.map { abs($0.timeIntervalSince(occurredAt)) <= window } == true
        }

        if candidates.count == 1 { return .matched(candidates[0]) }
        guard candidates.count > 1 else { return .none }

        let sameName = candidates.filter { namesMatch($0.detectedName, draft.merchant) }
        return sameName.count == 1 ? .matched(sameName[0]) : .ambiguous
    }

    private static func namesMatch(_ lhs: String?, _ rhs: String?) -> Bool {
        // Saved names are shortened and the incoming one isn't yet; the key ignores that difference.
        guard let lhs = CategoryRules.merchantKey(lhs), let rhs = CategoryRules.merchantKey(rhs) else { return false }
        return lhs == rhs
    }
}
