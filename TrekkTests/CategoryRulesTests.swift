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
}
