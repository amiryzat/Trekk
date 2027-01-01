import Foundation

/// Merchants and notes written before, offered while the user fills in a transaction. They only ever fill the field
/// they were picked for. Ported to PastDetails.kt; change both.
enum PastDetails {
    static let limit = 5

    /// Newest first, each once, spelled as the last time. Only from the same kind of transaction: a transfer's payee is no shop.
    static func list(_ transactions: [Transaction], for type: TransactionType, _ field: (Transaction) -> String?) -> [String] {
        func kind(_ type: TransactionType?) -> TransactionType? { type == .refund ? .expense : type }
        var seen = Set<String>()
        return transactions
            .filter { $0.status == .confirmed && kind($0.type) == kind(type) }
            .sorted { ($0.occurredAt ?? .distantPast, $0.createdAt) > ($1.occurredAt ?? .distantPast, $1.createdAt) }
            .compactMap { field($0)?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert(CategoryRules.normalizedName($0)).inserted }
    }

    /// The latest ones for an empty field. Otherwise names that start with what was typed, then a word that does, then
    /// any that contain it.
    static func matches(_ typed: String, in past: [String]) -> [String] {
        let typed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return Array(past.prefix(limit)) }
        let query = CategoryRules.normalizedName(typed)
        var ranked: [[String]] = [[], [], []]
        for text in past where text != typed {
            let name = CategoryRules.normalizedName(text)
            if name.hasPrefix(query) { ranked[0].append(text) }
            else if name.contains(" " + query) { ranked[1].append(text) }
            else if name.contains(query) { ranked[2].append(text) }
        }
        return Array(ranked.joined().prefix(limit))
    }

    /// Whether a note, as `normalizedName` leaves it, stands in another as whole words. Very short ones say too little.
    static func isPart(_ part: String, of whole: String) -> Bool { part.count >= 4 && " \(whole) ".contains(" \(part) ") }
}
