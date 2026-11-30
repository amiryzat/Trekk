import Foundation

enum DuplicateMatch: Equatable, Sendable {
    case none
    case exactReference(Transaction)
    case possible(Transaction)
}

enum DuplicateMatcher {
    static let window: TimeInterval = 2 * 60

    static func match(_ draft: TransactionDraft, against transactions: [Transaction]) -> DuplicateMatch {
        guard draft.source != .manual,
              let type = draft.type,
              let accountID = draft.accountID else { return .none }

        let candidates = transactions.filter {
            ($0.status == .confirmed || $0.status == .needsReview) &&
            representsSameLeg($0, type: type, accountID: accountID)
        }

        if let reference = normalized(draft.providerReference),
           let match = preferred(candidates.filter { normalized($0.providerReference) == reference }) {
            return .exactReference(match)
        }

        guard normalized(draft.providerReference) == nil,
              let amount = draft.amountSen,
              let occurredAt = draft.occurredAt,
              let merchant = normalized(draft.merchant) else { return .none }

        let possible = candidates.filter {
            $0.amountSen == amount &&
            normalized($0.merchant) == merchant &&
            $0.occurredAt.map { abs($0.timeIntervalSince(occurredAt)) <= window } == true
        }
        return preferred(possible).map(DuplicateMatch.possible) ?? .none
    }

    private static func representsSameLeg(_ transaction: Transaction, type: TransactionType, accountID: UUID) -> Bool {
        if transaction.type == type { return transaction.accountID == accountID }
        guard transaction.type == .transfer else { return false }
        if type == .expense { return transaction.accountID == accountID }
        if type == .income { return transaction.destinationAccountID == accountID }
        return false
    }

    private static func preferred(_ transactions: [Transaction]) -> Transaction? {
        transactions.first { $0.status == .needsReview } ?? transactions.first
    }

    private static func normalized(_ value: String?) -> String? {
        guard let value else { return nil }
        let clean = value.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        return clean.isEmpty ? nil : clean
    }
}
