import Foundation

enum NameError: Error, Equatable {
    case empty
    case tooLong
    case duplicate
}

enum NameRules {
    static let maxLength = 60

    /// Returns the trimmed name, or why it is invalid. `existing` are the other names (case-insensitive unique).
    static func validate(_ name: String, existing: [String]) -> Result<String, NameError> {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .failure(.empty) }
        if trimmed.count > maxLength { return .failure(.tooLong) }
        let key = trimmed.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        let clash = existing.contains {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
                .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) == key
        }
        return clash ? .failure(.duplicate) : .success(trimmed)
    }
}

enum TransactionValidationError: Error, Equatable {
    case missingType
    case missingAmount
    case amountNotPositive
    case amountTooLarge
    case missingDate
    case dateTooFarAhead
    case missingAccount
    case missingDestination
    case sameAccount
    case destinationNotAllowed
    case categoryNotAllowedOnTransfer
}

extension TransactionDraft {
    /// A date may be at most one day after `now`.
    static let maxDaysAhead: TimeInterval = 24 * 60 * 60

    /// Rules a confirmed transaction must meet. Empty array = valid.
    func validate(now: Date) -> [TransactionValidationError] {
        var errors: [TransactionValidationError] = []
        if type == nil { errors.append(.missingType) }
        if let amountSen {
            if amountSen <= 0 { errors.append(.amountNotPositive) }
            if amountSen > Money.maxSen { errors.append(.amountTooLarge) }
        } else {
            errors.append(.missingAmount)
        }
        if let occurredAt {
            if occurredAt > now.addingTimeInterval(Self.maxDaysAhead) { errors.append(.dateTooFarAhead) }
        } else {
            errors.append(.missingDate)
        }
        if accountID == nil { errors.append(.missingAccount) }
        if type == .transfer {
            if let destinationAccountID {
                if destinationAccountID == accountID { errors.append(.sameAccount) }
            } else {
                errors.append(.missingDestination)
            }
            if categoryID != nil { errors.append(.categoryNotAllowedOnTransfer) }
        } else if destinationAccountID != nil {
            errors.append(.destinationNotAllowed)
        }
        return errors
    }
}
