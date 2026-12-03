import Testing
@testable import Trekk

@Suite("Category rules")
struct CategoryRulesTests {
    @Test func subscriptionMerchantsMapToSubscriptions() {
        #expect(CategoryRules.categoryName(forMerchant: "OPENAI *CHATGPT SUBSCR") == "Subscriptions")
        #expect(CategoryRules.categoryName(forMerchant: "Netflix.com") == "Subscriptions")
    }

    @Test func otherMerchantsGetNoRule() {
        #expect(CategoryRules.categoryName(forMerchant: "FAMILYMART-TEST") == nil)
        #expect(CategoryRules.categoryName(forMerchant: nil) == nil)
    }

    @Test func contextualIconsAndDuplicateKeys() {
        let examples = [
            "Health and beauty": "heart", "Income": "arrow.down.circle", "Home Internet": "wifi",
            "Lent": "arrow.up.right.circle", "Love": "heart.circle", "Other": "ellipsis.circle",
            "Repay": "arrow.uturn.backward",
        ]
        for (name, symbol) in examples {
            #expect(CategoryRules.suggestedSymbol(for: name) == symbol)
        }
        #expect(CategoryRules.categoryKey("HEALTH & beauty!") == CategoryRules.categoryKey("Health"))
        #expect(CategoryRules.categoryKey("Food / Drinks") == CategoryRules.categoryKey("Food"))
        #expect(CategoryRules.categoryKey("Lent") != CategoryRules.categoryKey("Repay"))
    }
}
