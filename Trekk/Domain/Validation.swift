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

enum PasswordRules {
    /// Why a new password can't be used, or nil when it can. The server ignores everything after 72 bytes.
    static func problem(_ password: String, repeated: String) -> String? {
        if password.count < 8 { return "Use at least 8 characters." }
        if password.utf8.count > 72 { return "That password is too long." }
        return password == repeated ? nil : "The two passwords don't match."
    }
}

enum TransactionValidationError: Error, Equatable {
    case missingType
    case missingAmount
    case amountNotPositive
    case amountTooLarge
    case missingDate
    case missingAccount
    case missingDestination
    case sameAccount
    case destinationNotAllowed
    case categoryNotAllowedOnTransfer
}

extension TransactionDraft {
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
        // Any past, present or future date is allowed (backdating, scheduled entries, test data).
        if occurredAt == nil { errors.append(.missingDate) }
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
