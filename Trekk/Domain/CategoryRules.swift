import Foundation

/// Maps recurring-subscription merchants to the canonical "Subscriptions" default category.
enum CategoryRules {
    static let subscriptions = "Subscriptions"
    // ponytail: plain keyword list; grow it from real merchants in the user's history, not guesses.
    private static let subscriptionKeywords = ["openai", "chatgpt", "netflix", "spotify", "icloud", "youtube premium"]

    /// Default-category name for a merchant, or nil when no rule applies.
    static func categoryName(forMerchant merchant: String?) -> String? {
        guard let merchant = merchant?.lowercased() else { return nil }
        return subscriptionKeywords.contains { merchant.contains($0) } ? subscriptions : nil
    }

    private static let iconRules: [(symbol: String, words: [String])] = [
        ("ellipsis.circle", ["other", "misc", "miscellaneous", "lain"]),
        ("wifi", ["internet", "broadband", "wifi", "wi fi", "telecom"]),
        ("arrow.uturn.backward", ["repay", "repayment", "refund", "reimbursement"]),
        ("arrow.up.right.circle", ["lent", "lend", "lending", "loan", "pinjaman"]),
        ("arrow.down.circle", ["income", "salary", "payroll", "wages", "gaji", "pendapatan"]),
        ("heart.circle", ["love", "romance", "dating"]),
        ("heart", ["health", "healthy", "beauty", "wellness", "medical", "pharmacy", "fitness", "kesihatan"]),
        ("cart", ["groceries", "grocery", "supermarket"]),
        ("fork.knife", ["food", "drink", "drinks", "dining", "restaurant", "coffee", "makan", "minuman"]),
        ("airplane", ["travel", "flight", "flights", "holiday", "vacation"]),
        ("car", ["transport", "fuel", "petrol", "parking", "toll", "commute"]),
        ("arrow.triangle.2.circlepath", ["subscription", "subscriptions", "langganan"]),
        ("doc.text", ["bill", "bills", "utilities", "electricity", "water", "bil"]),
        ("bag", ["shopping", "clothes", "clothing", "fashion"]),
        ("film", ["entertainment", "cinema", "movies", "games"]),
        ("house", ["home", "housing", "rent", "mortgage", "sewa"]),
        ("gift", ["gift", "gifts", "donation", "charity", "hadiah"]),
        ("graduationcap", ["education", "school", "tuition", "books"]),
    ]

    static let symbols = iconRules.map(\.symbol)

    static func suggestedSymbol(for name: String) -> String {
        let key = normalizedName(name)
        let words = Set(key.split(separator: " ").map(String.init))
        return iconRules.first { rule in
            rule.words.contains { $0 == key || words.contains($0) }
        }?.symbol ?? "tag"
    }

    static func categoryKey(_ name: String) -> String {
        let key = normalizedName(name)
        switch key {
        case "health and beauty", "health beauty", "wellness and beauty", "wellness beauty":
            return "health"
        case "food and drink", "food and drinks", "food drink", "food drinks":
            return "food"
        default:
            return key
        }
    }

    static func prefers(_ left: Category, over right: Category) -> Bool {
        func rank(_ category: Category) -> (Int, Date, String) {
            let key = categoryKey(category.name)
            let isCanonical = category.name.caseInsensitiveCompare(key) == .orderedSame
            return (isCanonical ? 0 : 1, category.createdAt, category.id.uuidString)
        }
        return rank(left) < rank(right)
    }

    private static func normalizedName(_ name: String) -> String {
        let folded = name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        let words = folded.split { $0.isWhitespace || $0.isPunctuation || $0 == "+" }
        return words.isEmpty ? folded.trimmingCharacters(in: .whitespacesAndNewlines) : words.joined(separator: " ")
    }
}

extension Category {
    /// "tag" is the stored default for automatic icons, including categories from existing installs.
    var displaySymbol: String { symbolName == "tag" ? CategoryRules.suggestedSymbol(for: name) : symbolName }
}
