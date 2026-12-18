import Foundation
import FoundationModels

/// Fills in categories for bank-alert and Apple Pay expenses after they're saved, so logging never waits on it.
/// It runs right after each automatic log (inside the Shortcuts run, in the background) and again whenever Trekk
/// becomes active, catching anything iOS rate-limited or that was logged before.
///
/// 1. Merchant history and the chain list (`suggestedCategoryID`), which also fixes rows logged before a chain was added.
/// 2. The on-device model (never Private Cloud Compute), constrained to the user's own category names. It sees only
///    the merchant name and those names. Its pick is marked "Auto" and the user can change it.
@MainActor
enum AICategorizer {
    private static let triedKey = "trekk.aiCategoryTried"

    /// Looks at up to `limit` rows (newest first, skipping ones already settled), at most one model call each.
    static func run(_ repository: Repository, limit: Int = 30) async {
        guard let rows = try? repository.loggedExpensesNeedingCategory(), !rows.isEmpty,
              let categories = try? repository.categories(), !categories.isEmpty else { return }
        let otherKey = CategoryRules.categoryKey(CategoryRules.other)
        let isOther = { (id: UUID) in
            categories.first { $0.id == id }.map { CategoryRules.categoryKey($0.name) == otherKey } ?? false
        }
        // ponytail: ids the model already answered for live in UserDefaults (unclassifiable rows only, so it stays small).
        var tried = Set(UserDefaults.standard.stringArray(forKey: triedKey) ?? [])
        defer { UserDefaults.standard.set(Array(tried), forKey: triedKey) }
        // ponytail: rows nothing can place stay in the scan; the limit keeps each run's cost flat.
        let pending = rows.filter { !tried.contains($0.id.uuidString) }.prefix(limit)
        for row in pending {
            if Task.isCancelled { return }
            if let id = try? repository.suggestedCategoryID(for: row.merchant, type: .expense),
               id != row.categoryID, !isOther(id) {
                try? repository.setAutomaticCategory(id, for: row.id)
                continue
            }
            let key = row.id.uuidString
            guard let merchant = row.merchant else { continue }
            if CategoryRules.looksLikePersonName(merchant) { tried.insert(key); continue }
            guard SystemLanguageModel.default.isAvailable else { continue }
            do {
                if let name = try await choose(for: merchant, from: categories.map(\.name)),
                   let category = categories.first(where: { $0.name == name }), category.id != row.categoryID {
                    try repository.setAutomaticCategory(category.id, for: row.id)
                }
                tried.insert(key)
            } catch let error as LanguageModelError {
                switch error {
                case .guardrailViolation, .refusal, .unsupportedLanguageOrLocale, .contextSizeExceeded:
                    tried.insert(key)  // about this merchant: asking again won't help
                default:
                    return  // rate limited in the background, timeout or busy: try again next run
                }
            } catch {
                return
            }
        }
    }

    /// The model says what kind of name it is before picking a category; anything it can't place stays in Other.
    private static func choose(for merchant: String, from names: [String]) async throws -> String? {
        let brand = "Well-known brand", descriptive = "Name says what it sells", unclear = "Person or unclear"
        let unknown = "Unknown"
        let schema = try GenerationSchema(root: DynamicGenerationSchema(name: "Merchant", properties: [
            .init(name: "kind", schema: DynamicGenerationSchema(name: "Kind", anyOf: [brand, descriptive, unclear])),
            .init(name: "category", schema: DynamicGenerationSchema(name: "Category", anyOf: names + [unknown])),
        ]), dependencies: [])
        let session = LanguageModelSession(instructions: """
            You sort card payments and bank transfers from Malaysian bank and Apple Pay alerts into spending categories.
            You get the merchant name as the bank wrote it, often in capitals, cut short, or with a branch or city.
            First decide the kind of name:
            - "\(brand)": a chain or company you are certain about.
            - "\(descriptive)": a word in the name states the product or service, such as a bakery or a car wash.
            - "\(unclear)": everything else, including names of people (Malay, Chinese or Indian) and shops named after people.
            Then pick the category. For "\(unclear)" the category is always \(unknown).
            Never guess from how a name sounds. A wrong category is worse than \(unknown).
            """)
        let response = try await session.respond(
            to: Prompt("Merchant: \(merchant)"), schema: schema, options: GenerationOptions(samplingMode: .greedy))
        let kind = try response.content.value(String.self, forProperty: "kind")
        let name = try response.content.value(String.self, forProperty: "category")
        return kind == unclear || name == unknown ? nil : name
    }
}
