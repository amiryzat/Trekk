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
        #expect(CategoryRules.looksLikePersonName("TAN TEST TEST"))
        #expect(!CategoryRules.looksLikePersonName("Tandoor Test"))
        #expect(!CategoryRules.looksLikePersonName("Binance Test"))
        #expect(!CategoryRules.looksLikePersonName(nil))
    }

    @Test func shortNamesKeepTheMainName() {
        // Synthetic outlet suffixes on public brand names, and synthetic companies.
        let examples = [
            "7-ELEVEN MALAYSIA SDN BHD": "7E", "KOPI KENANGAN SDN BHD": "Kopi Kenangan", "MIXUE TEST": "Mixue",
            "BAKER'S COTTAGE - TEST": "Baker's Cottage", "Mcdonalds-Test Outlet": "McDonald's",
            "McDonald’s TEST": "McDonald's", "GRAB*FOOD TEST": "GrabFood", "AEON CREDIT TEST": "AEON Credit",
            "ACME TRADING (M) SDN. BHD.": "ACME TRADING", "Acme Resources Sdn. Bh": "Acme Resources",
            "ACME MALAYSIA BERHAD": "ACME", "ACME SDN BHD-TEST": "ACME",
            "APPLE ORCHARD CAFE": "APPLE ORCHARD CAFE", "TEST PERSON BIN TEST": "TEST PERSON BIN TEST",
            "Grabbers Test": "Grabbers Test", "SDN BHD": "SDN BHD", "": "",
        ]
        for (merchant, name) in examples {
            #expect(CategoryRules.shortName(merchant) == name, "\(merchant)")
            #expect(CategoryRules.shortName(name) == name, "\(name)")  // shortening twice changes nothing
            #expect(CategoryRules.categoryName(forMerchant: name) == CategoryRules.categoryName(forMerchant: merchant), "\(merchant)")
        }
        #expect(CategoryRules.merchantKey("7-ELEVEN MALAYSIA SDN BHD") == CategoryRules.merchantKey("7E"))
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
