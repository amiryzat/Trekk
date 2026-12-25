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

/// For new passwords only. Eight characters, as the user asked, and no rule about letters, digits or signs. Only what
/// everybody would try first is refused. Ported to Kotlin.
enum PasswordRules {
    static let minimum = 8

    static func length(_ password: String) -> Int { password.unicodeScalars.count }

    /// Why a new password can't be used, or nil when it can. The server ignores everything after 72 bytes.
    static func problem(_ password: String, repeated: String, username: String = "", email: String = "") -> String? {
        if length(password) < minimum { return "Use at least \(minimum) characters." }
        if password.utf8.count > 72 { return "That password is too long. Use at most 72 characters." }
        if isEasy(password.lowercased(), [username, email, email.components(separatedBy: "@")[0]].map { $0.lowercased() }) {
            return "That password is too easy to guess."
        }
        return password == repeated ? nil : "The passwords aren't the same."
    }

    /// The first thing anyone would try: a common password, a word or a sign repeated, a row of keys, or the login itself.
    private static func isEasy(_ password: String, _ names: [String]) -> Bool {
        let signs = Array(password.unicodeScalars)
        if (1...signs.count / 2).contains(where: { size in signs.indices.allSatisfy { signs[$0] == signs[$0 % size] } }) { return true }
        let rows = ["abcdefghijklmnopqrstuvwxyz", "012345678901234567890123456789", "qwertyuiopasdfghjklzxcvbnm", "1q2w3e4r5t6y7u8i9o0p", "1qaz2wsx3edc4rfv5tgb6yhn7ujm"]
        let common = ["password", "password1", "password123", "passw0rd", "p@ssw0rd", "iloveyou", "sunshine", "princess", "football", "welcome1", "abc12345", "qwerty123", "admin123", "malaysia", "trekk123"]
        return names.contains(password) || common.contains(password) || rows.contains { $0.contains(password) || String($0.reversed()).contains(password) }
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
