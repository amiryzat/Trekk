import Testing
@testable import Trekk

@Suite("Category rules")
struct CategoryRulesTests {
    @Test func subscriptionMerchantsMapToSubscriptions() {
        #expect(CategoryRules.categoryName(forMerchant: "OPENAI *CHATGPT SUBSCR") == "Subscriptions")
        #expect(CategoryRules.categoryName(forMerchant: "Netflix.com") == "Subscriptions")
    }

    @Test func otherMerchantsGetNoRule() {
        // Synthetic names.
        #expect(CategoryRules.categoryName(forMerchant: "ACME TRADING SDN BHD-TEST") == nil)
        #expect(CategoryRules.categoryName(forMerchant: "TEST PERSON BIN TEST") == nil)
        #expect(CategoryRules.categoryName(forMerchant: "Shellfish House-TEST") == nil)  // keywords match whole words only
        #expect(CategoryRules.categoryName(forMerchant: nil) == nil)
    }

    @Test func malaysianChainsMapByBrand() {
        // Synthetic outlet suffixes on public brand names.
        let examples = [
            "Mcdonalds-Test Outlet": "Food", "McDonald's TEST": "Food", "7-ELEVEN MALAYSIA TEST": "Food",
            "Familymart Test": "Food", "99 SPEEDMART-TEST": "Groceries", "Lotus's Test": "Groceries",
            "PETRONAS TEST STATION": "Transport", "MR. DIY TEST": "Shopping", "WATSONS-TEST": "Health",
            "GSC TEST MALL": "Entertainment", "TNB TEST": "Bills", "APPLE.COM/BILL": "Subscriptions",
        ]
        for (merchant, category) in examples {
            #expect(CategoryRules.categoryName(forMerchant: merchant) == category, "\(merchant)")
        }
    }

    @Test func longestKeywordWins() {
        // Synthetic outlet suffixes on public brand names.
        let examples = [
            "UBER EATS TEST": "Food", "UBER TEST": "Transport", "BP HEALTHCARE TEST": "Health",
            "BP TEST STATION": "Transport", "AMAZON PRIME TEST": "Subscriptions", "AMAZON TEST": "Shopping",
            "GRAB*FOOD TEST": "Food", "GRAB TEST": "Transport", "Big Apple Donuts Test": "Food",
            "Hotel Restoran Test": "Food", "AIRBNB TEST": "Travel",
        ]
        for (merchant, category) in examples {
            #expect(CategoryRules.categoryName(forMerchant: merchant) == category, "\(merchant)")
        }
    }

    @Test func malaysianPersonNames() {
        #expect(CategoryRules.looksLikePersonName("TEST PERSON BIN TEST"))
        #expect(CategoryRules.looksLikePersonName("Test Binti Test"))
        #expect(CategoryRules.looksLikePersonName("TEST A/L TEST"))
        #expect(!CategoryRules.looksLikePersonName("Binance Test"))
        #expect(!CategoryRules.looksLikePersonName(nil))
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
