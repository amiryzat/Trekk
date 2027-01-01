import Foundation
import FoundationModels
import UIKit

/// Fills in categories for bank-alert and Apple Pay expenses after they're saved, so logging never waits on it.
/// It runs right after each automatic log (inside the Shortcuts run, in the background) and again whenever Trekk
/// becomes active, catching anything iOS rate-limited or that was logged before.
///
/// 1. Merchant history and the chain list (`suggestedCategory`), which also fixes rows logged before a chain was added.
/// 2. The on-device model (never Private Cloud Compute), constrained to the user's own categories. It sees only
///    the merchant name and the names of the categories and subcategories. Its pick is marked "Auto" and the user can change it.
@MainActor
enum AICategorizer {
    private static let triedKey = "trekk.aiCategoryTried2"  // 2: asked again with the categories and rules of build 119

    /// Looks at up to `limit` rows (newest first, skipping ones already settled), at most one model call each.
    static func run(_ repository: Repository, limit: Int = 30) async {
        guard let rows = try? repository.loggedExpensesNeedingCategory(), !rows.isEmpty,
              let categories = try? repository.categories(), !categories.isEmpty else { return }
        let otherKey = CategoryRules.categoryKey(CategoryRules.other)
        let isOther = { (id: UUID) in
            categories.first { $0.id == id }.map { CategoryRules.categoryKey($0.name) == otherKey } ?? false
        }
        // ponytail: ids the model already answered for live in UserDefaults (unclassifiable rows only, so it stays small).
        var tried = Set(repository.defaults.stringArray(forKey: triedKey) ?? [])
        defer { repository.defaults.set(Array(tried), forKey: triedKey) }
        // ponytail: rows nothing can place stay in the scan; the limit keeps each run's cost flat.
        let pending = rows.filter { !tried.contains($0.id.uuidString) }.prefix(limit)
        for row in pending {
            if Task.isCancelled { return }
            if let pick = try? repository.suggestedCategory(for: row.detectedName, type: .expense),
               let id = pick.categoryID, id != row.categoryID, !isOther(id) {
                try? repository.setAutomaticCategory(pick, for: row.id)
                continue
            }
            let key = row.id.uuidString
            guard let merchant = row.detectedName else { continue }
            // The user's own name for a person's stall can say more than the bank's.
            let usual = SmartName.display(merchant), name = (try? repository.displayName(for: merchant)) ?? usual
            if name == usual ? CategoryRules.looksLikePersonName(merchant) : CategoryRules.looksLikePersonName(name) { tried.insert(key); continue }
            guard SystemLanguageModel.default.isAvailable else { continue }
            do {
                if let category = try await choose(for: name, from: categories), category.id != row.categoryID {
                    try repository.setAutomaticCategory(CategoryPick(category), for: row.id)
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

    /// The category of what the user types, when Trekk's words and the past know neither the note nor the merchant. Nil when it can't tell.
    static func category(typed note: String, at merchant: String, from categories: [Category]) async -> CategoryPick? {
        guard SystemLanguageModel.default.isAvailable else { return nil }
        if !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let pick = await category(forItem: note, at: merchant, picture: nil, from: categories) { return pick }
        guard !Task.isCancelled, CategoryRules.merchantKey(merchant) != nil, !CategoryRules.looksLikePersonName(merchant) else { return nil }
        return try? await choose(for: merchant, from: categories).map { CategoryPick($0) }
    }

    /// The category of something bought, from its picture and its name. The model says what it is; where Trekk's own words know
    /// that, they decide, and give the subcategory too. Both stay on the phone. Nil when it can't tell.
    static func category(forItem name: String, at shop: String = "", picture: Data?, from categories: [Category]) async -> CategoryPick? {
        let model = SystemLanguageModel.default
        guard model.isAvailable else { return nil }
        let image = model.capabilities.contains(.vision) ? picture.flatMap { UIImage(data: $0)?.cgImage } : nil
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines), unknown = "Unknown"
        let choices = CategoryRules.spendingChoices(categories)
        guard image != nil || !name.isEmpty, !choices.isEmpty,
              let schema = try? GenerationSchema(root: DynamicGenerationSchema(name: "Item", properties: [
                  .init(name: "what", description: "What the item is, in one to four plain English words.", schema: DynamicGenerationSchema(type: String.self)),
                  .init(name: "category", schema: DynamicGenerationSchema(name: "Category", anyOf: choices.map(\.name) + [unknown])),
              ]), dependencies: []) else { return nil }
        let session = LanguageModelSession(instructions: """
            You sort things a person in Malaysia bought into spending categories.
            The categories and what belongs in them:
            \(choices.map(CategoryRules.meaning).joined(separator: "\n"))
            Food and drink are Food, wherever they were bought. Say what the item is, then its category. Answer \(unknown) when you can't tell.
            """)
        let listed = (name.isEmpty ? "What was bought?" : "What was bought? It is listed as \"\(name)\".")
            + (shop.isEmpty ? "" : " It was paid to \"\(shop)\".")
        do {
            let answer: GeneratedContent
            if let image {
                answer = try await session.respond(schema: schema) { listed; Attachment(image) }.content
            } else {
                answer = try await session.respond(to: listed, schema: schema, options: GenerationOptions(samplingMode: .greedy)).content
            }
            let what = try answer.value(String.self, forProperty: "what"), said = try answer.value(String.self, forProperty: "category")
            guard let main = CategoryRules.categoryName(forMerchant: what) ?? (said == unknown ? nil : said) else { return nil }
            return categories.pick(named: main, from: [what, name])
        } catch { return nil }
    }

    /// The model says what kind of name it is and which word gives it away before picking a category. Code checks that
    /// the word is really in the name; anything it can't place stays in Other.
    private static func choose(for merchant: String, from categories: [Category]) async throws -> Category? {
        let brand = "Well-known brand", descriptive = "Name says what it sells", unclear = "Person or unclear"
        let unknown = "Unknown"
        let choices = CategoryRules.spendingChoices(categories)
        let schema = try GenerationSchema(root: DynamicGenerationSchema(name: "Merchant", properties: [
            .init(name: "kind", schema: DynamicGenerationSchema(name: "Kind", anyOf: [brand, descriptive, unclear])),
            .init(name: "clue", description: "The one word of the merchant name that says what is sold, copied exactly. The brand for a well-known brand. - when there is none.",
                  schema: DynamicGenerationSchema(type: String.self)),
            .init(name: "category", schema: DynamicGenerationSchema(name: "Category", anyOf: choices.map(\.name) + [unknown])),
        ]), dependencies: [])
        let session = LanguageModelSession(instructions: """
            You sort card payments and bank transfers from Malaysian bank and Apple Pay alerts into spending categories.
            You get the merchant name as the bank wrote it, often in capitals, cut short, or with a branch or city.
            The categories and what belongs in them:
            \(choices.map(CategoryRules.meaning).joined(separator: "\n"))
            First decide the kind of name:
            - "\(brand)": a chain or company you are certain about.
            - "\(descriptive)": a word in the name states the product or service, such as a bakery or a car wash.
            - "\(unclear)": everything else, including names of people (Malay, Chinese or Indian) and shops named after people.
            Then find the clue: the word for the product or service. In "ROSE HAIR STUDIO" it is HAIR, so it is about hair care.
            Studio, House, Centre, Enterprise, Resources, Trading, Holdings and names of places never say what is sold.
            Then pick the category that the clue belongs in. For "\(unclear)" the category is always \(unknown).
            Never guess from how a name sounds. A wrong category is worse than \(unknown).
            """)
        let response = try await session.respond(
            to: Prompt("Merchant: \(merchant)"), schema: schema, options: GenerationOptions(samplingMode: .greedy))
        let kind = try response.content.value(String.self, forProperty: "kind")
        let clue = try response.content.value(String.self, forProperty: "clue")
        let name = try response.content.value(String.self, forProperty: "category")
        guard kind != unclear, CategoryRules.isClue(clue, in: merchant) else { return nil }
        return choices.first { $0.name == name }
    }

    /// A few words of a shop listing's title that say what was bought. Nil when the model can't be used or adds words.
    static func productName(_ title: String) async -> String? {
        guard ProductName.short(title).split(separator: " ").count > 3, SystemLanguageModel.default.isAvailable else { return nil }
        let answer = try? await LanguageModelSession().respond(to: ProductName.prompt(title), options: GenerationOptions(samplingMode: .greedy)).content
        return answer.flatMap { ProductName.accepted($0, from: title) }
    }
}
