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
}
