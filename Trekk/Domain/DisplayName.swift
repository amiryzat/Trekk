import Foundation

/// What Home calls the user. Ported to Kotlin.
enum DisplayName {
    /// The username, which the user chose, then the login's own name, then one made from the email. Nil when there is none.
    static func of(username: String?, account: String?, email: String?) -> String? {
        for name in [username, account] {
            if let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty { return name }
        }
        return email.flatMap(fromEmail)
    }

    /// "amir.test+shop99@example.com" is "Amir Test".
    static func fromEmail(_ email: String) -> String? {
        let local = email.prefix { $0 != "@" && $0 != "+" }
        let words = local.split { !$0.isLetter }
        let name = words.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
        return name.isEmpty ? (local.isEmpty ? nil : String(local)) : name
    }
}
