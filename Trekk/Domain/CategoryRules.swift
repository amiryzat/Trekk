import Foundation

enum CategoryRules {
    static let subscriptions = "Subscriptions"
    static let other = "Other"

    /// Generic words plus common chains (Malaysia first, then big global names). Keywords are written the way
    /// `normalizedName` leaves them (lowercase, punctuation as spaces: "7-Eleven" → "7 eleven", "McDonald's" →
    /// "mcdonald s") and match whole words. The longest matching keyword wins, so "uber eats" beats "uber" and
    /// "bp healthcare" beats "bp". Travel and Education only apply when the user has such a category; otherwise
    /// the merchant falls back to Other. A category the user confirmed for the same merchant always wins.
    // ponytail: static list, extend it by hand when a chain keeps landing in Other; the background AI pass
    // (AICategorizer) covers names the list doesn't know.
    private static let merchantRules: [(category: String, keywords: [String])] = [
        (subscriptions, [
            "openai", "chatgpt", "netflix", "spotify", "icloud", "apple com bill", "apple music", "apple tv",
            "apple one", "youtube premium", "youtube music", "google one", "google storage", "disney", "disney plus",
            "hotstar", "viu", "iqiyi", "wetv", "hbo", "hbo go", "prime video", "amazon prime", "crunchyroll", "dazn",
            "tidal", "deezer", "joox", "audible", "kindle unlimited", "adobe", "microsoft 365", "office 365",
            "game pass", "xbox game pass", "playstation plus", "ps plus", "nintendo switch online", "canva", "notion",
            "dropbox", "github", "figma", "grammarly", "duolingo", "anthropic", "claude ai", "midjourney",
            "perplexity", "patreon", "linkedin premium", "tinder", "bumble", "nordvpn", "expressvpn", "surfshark",
            "1password", "evernote", "zoom us", "discord nitro", "telegram premium", "skillshare", "masterclass",
            "astro go", "sooka", "unifi tv",
        ]),
        ("Groceries", [
            "grocery", "groceries", "supermarket", "hypermarket", "minimarket", "mini market", "pasar raya",
            "pasaraya", "99 speedmart", "speedmart", "lotus s", "lotuss", "tesco", "aeon", "aeon big", "maxvalu",
            "giant", "mydin", "jaya grocer", "village grocer", "econsave", "cold storage", "mercato", "hero market",
            "nsk", "tf value mart", "lulu hypermarket", "servay", "everrise", "pandamart", "grabmart",
            "walmart", "costco", "sam s club", "kroger", "safeway", "whole foods", "trader joe s", "aldi", "lidl",
            "carrefour", "sainsbury s", "asda", "morrisons", "waitrose", "woolworths", "coles", "fairprice", "ntuc",
            "sheng siong", "big c", "makro", "lotte mart", "e mart", "hema", "auchan", "rewe", "edeka", "kaufland",
            "publix", "albertsons", "wegmans", "meijer", "loblaws", "instacart",
        ]),
        ("Food", [
            "restaurant", "cafe", "kafe", "coffee", "bakery", "baker s cottage", "bakers cottage", "kopitiam", "kedai kopi", "kedai makan", "restoran",
            "warung", "gerai", "mamak", "nasi kandar", "nasi lemak", "food court", "foodcourt", "medan selera",
            "catering", "burger", "pizza", "nasi", "mee", "ayam", "sushi", "bistro", "eatery", "canteen", "kantin",
            "mcdonalds", "mcdonald s", "mcd", "kfc", "marrybrown", "texas chicken", "burger king", "subway",
            "pizza hut", "dominos", "domino s", "papa john s", "starbucks", "tealive", "zus", "zus coffee", "chagee",
            "mixue", "chatime", "coolblog", "gong cha", "tiger sugar", "koi the", "secret recipe", "oldtown",
            "old town white coffee", "sushi king", "sushi mentai", "sushi zanmai", "genki sushi", "sukiya",
            "yoshinoya", "kenny rogers", "nando s", "nandos", "wendy s", "taco bell", "chipotle", "five guys",
            "shake shack", "popeyes", "dunkin", "krispy kreme", "tim hortons", "costa coffee", "pret a manger",
            "coffee bean", "luckin", "kopi kenangan", "kenangan", "gigi coffee", "richiamo", "san francisco coffee",
            "bask bear", "flash coffee", "haidilao", "din tai fung", "ippudo", "kyochon", "4fingers",
            "chicken rice shop", "pelita", "hameed", "ayam penyet", "baskin robbins", "llaollao", "inside scoop",
            "auntie anne s", "rotiboy", "big apple", "j co", "jco", "myeongdong topokki", "tutti frutti",
            "foodpanda", "grabfood", "grab food", "shopeefood", "shopee food", "uber eats", "deliveroo",
            "doordash", "grubhub", "just eat", "menulog",
            // Convenience stores: mostly drinks and snacks.
            "7 eleven", "7e", "7eleven", "seven eleven", "familymart", "family mart", "kk mart", "kk super mart",
            "mynews", "lawson", "happy mart", "cu mart", "emart24", "gs25", "circle k", "ministop",
        ]),
        ("Transport", [
            "parking", "parkir", "petrol", "fuel", "toll", "tol", "transit", "highway", "lebuhraya", "car wash",
            "tyre", "tire", "bengkel", "ev charging", "supercharger",
            "petronas", "shell", "petron", "caltex", "bhpetrol", "bhp", "esso", "mobil", "chevron", "bp",
            "totalenergies", "texaco", "exxon", "exxonmobil", "valero", "sunoco", "arco", "phillips 66", "sinopec",
            "pertamina", "ptt", "setel", "buraqoil", "chargev", "gentari", "jomcharge",
            "grab", "grabcar", "grab car", "uber", "lyft", "bolt", "gojek", "indrive", "airasia ride",
            "rapidkl", "rapid kl", "rapid penang", "prasarana", "myrapid", "ktm", "ktmb", "mrt", "lrt", "monorail",
            "smarttag", "plus malaysia", "jpj", "puspakom", "flexiparking", "jompark", "mta", "tfl", "ez link",
            "suica", "pasmo", "hertz", "avis", "sixt", "europcar",
        ]),
        ("Travel", [
            "airbnb", "booking com", "agoda", "expedia", "trip com", "traveloka", "klook", "hotels com", "trivago",
            "airasia", "malaysia airlines", "firefly", "batik air", "singapore airlines", "scoot", "jetstar",
            "cebu pacific", "emirates", "qatar airways", "etihad", "cathay", "turkish airlines", "lufthansa",
            "british airways", "klm", "air france", "united airlines", "delta air", "american airlines",
            "southwest", "ryanair", "easyjet", "vietjet", "thai airways", "garuda", "korean air", "hotel", "hotels",
            "resort", "hostel", "marriott", "hilton", "hyatt", "ihg", "holiday inn", "sheraton", "westin",
            "shangri la", "accor", "novotel", "ibis", "mercure", "pullman", "four seasons", "ritz carlton",
            "tune hotel", "oyo", "reddoorz", "easybook", "redbus", "busonlineticket", "12go",
        ]),
        ("Bills", [
            "electricity", "water bill", "broadband", "internet bill", "tnb", "tenaga nasional", "mytnb", "sesb",
            "sarawak energy", "air selangor", "syabas", "ranhill", "indah water", "iwk", "unifi", "telekom",
            "maxis", "hotlink", "celcom", "xpax", "celcomdigi", "digi", "u mobile", "umobile", "yoodo", "redone",
            "tune talk", "xox", "time dotcom", "time fibre", "astro", "lhdn", "cukai", "cukai pintu", "cukai tanah",
            "dbkl", "prudential", "great eastern", "aia", "allianz", "etiqa", "takaful", "zurich", "tokio marine",
            "manulife", "axa", "at t", "verizon", "t mobile", "vodafone", "comcast", "xfinity", "singtel",
            "starhub", "optus", "telstra",
        ]),
        ("Shopping", [
            "fashion", "clothing", "department store", "boutique", "hardware", "kedai runcit",
            "shopee", "lazada", "zalora", "tiktok shop", "temu", "shein", "amazon", "ebay", "aliexpress", "taobao",
            "etsy", "uniqlo", "h m", "zara", "cotton on", "padini", "brands outlet", "parkson", "isetan", "sogo",
            "metrojaya", "mr diy", "mr d i y", "mr toy", "daiso", "eco shop", "ecoshop", "kaison", "ikea",
            "decathlon", "nike", "adidas", "puma", "sports direct", "al ikhsan", "jd sports", "foot locker",
            "skechers", "bata", "vincci", "charles keith", "charles and keith", "pandora", "swarovski", "sephora",
            "sasa", "bath body works", "the body shop", "innisfree", "muji", "miniso", "typo", "popular book",
            "mph", "borders", "kinokuniya", "harvey norman", "senheng", "courts", "best buy", "apple", "apple store",
            "home depot", "lowe s", "target", "ace hardware", "best denki", "xiaomi", "samsung", "huawei", "oppo",
            "lenovo", "dell", "machines", "nojima",
        ]),
        ("Entertainment", [
            "cinema", "cinemas", "movie theatre", "karaoke", "bowling", "escape room", "theme park",
            "gsc", "golden screen", "tgv", "mbo", "lfs", "dadi", "imax", "red box", "neway", "sunway lagoon",
            "legoland", "kidzania", "steam", "steampowered", "playstation", "nintendo", "xbox", "epic games",
            "riot games", "garena", "razer gold", "codashop", "unipin", "roblox", "ticketmaster", "ticket2u",
            "redtix", "eventbrite", "universal studios", "disneyland",
        ]),
        ("Health", [
            "clinic", "klinik", "poliklinik", "hospital", "pharmacy", "farmasi", "dental", "dentist", "pergigian",
            "optical", "gym", "fitness", "watsons", "guardian", "caring pharmacy", "big pharmacy", "alpro",
            "aa pharmacy", "health lane", "healthlane", "kpj", "pantai hospital", "gleneagles", "columbia asia",
            "prince court", "bp healthcare", "pathlab", "owndays", "fitness first", "celebrity fitness",
            "anytime fitness", "chi fitness", "jatomi", "cvs", "walgreens", "boots", "rite aid",
        ]),
        ("Education", [
            "school", "sekolah", "tuition", "university", "universiti", "college", "kolej", "udemy", "coursera",
        ]),
    ]

    /// Same shop, same key: branches and company suffixes are ignored, so rows logged under the long name still match.
    static func merchantKey(_ merchant: String?) -> String? {
        guard let merchant else { return nil }
        let key = normalizedName(shortName(merchant))
        return key.isEmpty ? nil : key
    }

    /// Display names for common chains. A merchant that starts with one is logged under it, without the branch.
    /// Everyday words (Apple, Shell, Giant, Guardian) are left out: "APPLE ORCHARD CAFE" is not Apple.
    // ponytail: static list like `merchantRules`; a chain missing here only keeps its branch name.
    private static let brands: [String: String] = {
        let names = [
            "McDonald's", "KFC", "Marrybrown", "Texas Chicken", "Burger King", "Pizza Hut", "Domino's", "Starbucks",
            "Tealive", "ZUS Coffee", "CHAGEE", "Mixue", "Chatime", "Coolblog", "Gong Cha", "Tiger Sugar",
            "Secret Recipe", "OldTown", "Sushi King", "Sushi Mentai", "Sushi Zanmai", "Kenny Rogers", "Nando's",
            "Luckin Coffee", "Kopi Kenangan", "Gigi Coffee", "Richiamo", "Bask Bear", "Baker's Cottage", "Rotiboy",
            "Baskin Robbins", "llaollao", "Inside Scoop", "Auntie Anne's", "foodpanda", "GrabFood", "ShopeeFood",
            "Uber Eats", "FamilyMart", "KK Mart", "myNEWS", "Emart24",
            "99 Speedmart", "Lotus's", "Tesco", "AEON", "AEON BiG", "AEON Credit", "Mydin", "Jaya Grocer",
            "Village Grocer", "Econsave", "GrabMart",
            "PETRONAS", "Petron", "Caltex", "BHPetrol", "Grab", "RapidKL", "KTMB", "Airbnb", "Agoda", "Klook",
            "AirAsia", "AirAsia Ride", "MR.DIY", "MR.Toy", "Eco-Shop", "Shopee", "Lazada", "TikTok Shop", "UNIQLO",
            "Padini", "IKEA", "Decathlon", "Daiso", "Miniso", "Sephora", "Senheng", "Watsons", "BIG Pharmacy",
            "Alpro Pharmacy", "Golden Screen Cinemas", "TGV Cinemas", "Netflix", "Spotify", "OpenAI",
        ]
        var map = Dictionary(uniqueKeysWithValues: names.map { (normalizedName($0), $0) })
        let aliases = [
            "7 eleven": "7E", "7eleven": "7E", "seven eleven": "7E", "mcdonalds": "McDonald's", "dominos": "Domino's",
            "nandos": "Nando's", "zus": "ZUS Coffee", "luckin": "Luckin Coffee", "bakers cottage": "Baker's Cottage",
            "grab food": "GrabFood", "shopee food": "ShopeeFood", "family mart": "FamilyMart",
            "kk super mart": "KK Mart", "lotuss": "Lotus's", "mr d i y": "MR.DIY", "ecoshop": "Eco-Shop",
            "rapid kl": "RapidKL",
        ]
        map.merge(aliases) { name, _ in name }
        return map
    }()

    /// What to call a merchant: the chain's usual name ("7-ELEVEN MALAYSIA SDN BHD" → "7E", "MIXUE TAPAH" → "Mixue"),
    /// otherwise the name as written minus "(M) SDN BHD", "BERHAD" and anything after it.
    static func shortName(_ merchant: String) -> String {
        if let brand = chain(merchant) { return brand }
        let name = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let suffix = name.range(
            of: #"(^|[\s,]+)(\(?(m|malaysia)\)?\s*)?\(?(sdn|bhd|berhad)\b.*$"#,
            options: [.regularExpression, .caseInsensitive]), suffix.lowerBound > name.startIndex else { return name }
        return String(name[..<suffix.lowerBound])
    }

    /// The common chain a name starts with.
    static func chain(_ merchant: String) -> String? {
        let words = normalizedName(merchant).split(separator: " ")
        for count in stride(from: min(5, words.count), to: 0, by: -1) {
            if let brand = brands[words.prefix(count).joined(separator: " ")] { return brand }
        }
        return nil
    }

    /// Default category for a merchant, or nil when no keyword applies.
    static func categoryName(forMerchant merchant: String?) -> String? {
        guard let merchant else { return nil }
        // The full name, not the short one: "ABC SDN BHD PARKING" should still find "parking".
        let phrase = " \(normalizedName(merchant)) "
        var best: (category: String, length: Int)?
        for rule in merchantRules {
            for keyword in rule.keywords where keyword.count > (best?.length ?? 0) && phrase.contains(" \(keyword) ") {
                best = (rule.category, keyword.count)
            }
        }
        return best?.category
    }

    private static let personMarkers = ["bin", "binti", "a l", "a p"]
    /// Common Malaysian Chinese surnames and Malay first names, as banks spell them.
    private static let personFirstWords: Set<String> = [
        "ang", "beh", "chai", "chan", "cheah", "chen", "cheng", "cheong", "chew", "chia", "chin", "chong", "choo",
        "choong", "chow", "chua", "eng", "fong", "foo", "gan", "goh", "heng", "hew", "ho", "hong", "huang", "kam",
        "khoo", "khor", "koh", "kok", "kong", "kwan", "lai", "lam", "lau", "law", "lee", "leong", "lew", "li", "liew",
        "lim", "lin", "ling", "liu", "loh", "loo", "looi", "low", "mok", "neoh", "ng", "ong", "ooi", "pang", "phang",
        "quek", "saw", "seow", "siew", "sim", "siow", "soh", "tan", "tang", "tay", "tee", "teh", "teo", "teoh",
        "tham", "thong", "tiong", "toh", "voon", "wang", "wee", "wong", "woo", "yap", "yee", "yeo", "yeoh", "yew",
        "yip", "yong", "yuen", "zhang",
        "abdul", "ahmad", "mohamad", "mohamed", "mohammad", "mohd", "muhamad", "muhammad", "nur", "nurul", "siti", "syed",
    ]

    /// Names of people ("… BIN …", "… A/L …", "TAN …"). What they sell can't be told from the name, so it isn't
    /// guessed. Only asked after `categoryName` finds nothing, so "AHMAD BENGKEL" is still Transport.
    // ponytail: a shop named after its owner also counts as a person and stays in Other, which beats a wrong guess.
    static func looksLikePersonName(_ merchant: String?) -> Bool {
        guard let merchant else { return false }
        let words = normalizedName(merchant).split(separator: " ").map(String.init)
        if words.count > 1, personFirstWords.contains(words[0]) { return true }
        let phrase = " \(words.joined(separator: " ")) "
        return personMarkers.contains { phrase.contains(" \($0) ") }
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

    static func normalizedName(_ name: String) -> String {
        let folded = name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        let words = folded.split { $0.isWhitespace || $0.isPunctuation || $0 == "+" }
        return words.isEmpty ? folded.trimmingCharacters(in: .whitespacesAndNewlines) : words.joined(separator: " ")
    }
}

extension Category {
    /// "tag" is the stored default for automatic icons, including categories from existing installs.
    var displaySymbol: String { symbolName == "tag" ? CategoryRules.suggestedSymbol(for: name) : symbolName }
}
