package com.amiryzat.trekk.domain

import java.text.Normalizer
import java.util.Locale

/** Port of Trekk/Domain/CategoryRules.swift. Keep the lists in step: a chain added there belongs here too. */
object CategoryRules {
    const val subscriptions = "Subscriptions"
    const val other = "Other"
    val defaultCategories = listOf("Food", "Groceries", "Transport", "Bills", "Subscriptions", "Shopping", "Entertainment", "Health", "Other")

    private val punctuation = setOf(
        CharCategory.CONNECTOR_PUNCTUATION, CharCategory.DASH_PUNCTUATION, CharCategory.START_PUNCTUATION,
        CharCategory.END_PUNCTUATION, CharCategory.INITIAL_QUOTE_PUNCTUATION, CharCategory.FINAL_QUOTE_PUNCTUATION,
        CharCategory.OTHER_PUNCTUATION)

    /** Keywords are written the way [normalized] leaves them and match whole words; the longest match wins. */
    private val merchantRules: List<Pair<String, List<String>>> = listOf(
        subscriptions to listOf(
            "openai", "chatgpt", "netflix", "spotify", "icloud", "apple com bill", "apple music", "apple tv",
            "apple one", "youtube premium", "youtube music", "google one", "google storage", "disney", "disney plus",
            "hotstar", "viu", "iqiyi", "wetv", "hbo", "hbo go", "prime video", "amazon prime", "crunchyroll", "dazn",
            "tidal", "deezer", "joox", "audible", "kindle unlimited", "adobe", "microsoft 365", "office 365",
            "game pass", "xbox game pass", "playstation plus", "ps plus", "nintendo switch online", "canva", "notion",
            "dropbox", "github", "figma", "grammarly", "duolingo", "anthropic", "claude ai", "midjourney",
            "perplexity", "patreon", "linkedin premium", "tinder", "bumble", "nordvpn", "expressvpn", "surfshark",
            "1password", "evernote", "zoom us", "discord nitro", "telegram premium", "skillshare", "masterclass",
            "astro go", "sooka", "unifi tv",
        ),
        "Groceries" to listOf(
            "grocery", "groceries", "supermarket", "hypermarket", "minimarket", "mini market", "pasar raya",
            "pasaraya", "99 speedmart", "speedmart", "lotus s", "lotuss", "tesco", "aeon", "aeon big", "maxvalu",
            "giant", "mydin", "jaya grocer", "village grocer", "econsave", "cold storage", "mercato", "hero market",
            "nsk", "tf value mart", "lulu hypermarket", "servay", "everrise", "pandamart", "grabmart",
            "walmart", "costco", "sam s club", "kroger", "safeway", "whole foods", "trader joe s", "aldi", "lidl",
            "carrefour", "sainsbury s", "asda", "morrisons", "waitrose", "woolworths", "coles", "fairprice", "ntuc",
            "sheng siong", "big c", "makro", "lotte mart", "e mart", "hema", "auchan", "rewe", "edeka", "kaufland",
            "publix", "albertsons", "wegmans", "meijer", "loblaws", "instacart",
        ),
        "Food" to listOf(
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
        ),
        "Transport" to listOf(
            "parking", "parkir", "petrol", "fuel", "toll", "tol", "transit", "highway", "lebuhraya", "car wash",
            "tyre", "tire", "bengkel", "ev charging", "supercharger",
            "petronas", "shell", "petron", "caltex", "bhpetrol", "bhp", "esso", "mobil", "chevron", "bp",
            "totalenergies", "texaco", "exxon", "exxonmobil", "valero", "sunoco", "arco", "phillips 66", "sinopec",
            "pertamina", "ptt", "setel", "buraqoil", "chargev", "gentari", "jomcharge",
            "grab", "grabcar", "grab car", "uber", "lyft", "bolt", "gojek", "indrive", "airasia ride",
            "rapidkl", "rapid kl", "rapid penang", "prasarana", "myrapid", "ktm", "ktmb", "mrt", "lrt", "monorail",
            "smarttag", "plus malaysia", "jpj", "puspakom", "flexiparking", "jompark", "mta", "tfl", "ez link",
            "suica", "pasmo", "hertz", "avis", "sixt", "europcar",
        ),
        "Travel" to listOf(
            "airbnb", "booking com", "agoda", "expedia", "trip com", "traveloka", "klook", "hotels com", "trivago",
            "airasia", "malaysia airlines", "firefly", "batik air", "singapore airlines", "scoot", "jetstar",
            "cebu pacific", "emirates", "qatar airways", "etihad", "cathay", "turkish airlines", "lufthansa",
            "british airways", "klm", "air france", "united airlines", "delta air", "american airlines",
            "southwest", "ryanair", "easyjet", "vietjet", "thai airways", "garuda", "korean air", "hotel", "hotels",
            "resort", "hostel", "marriott", "hilton", "hyatt", "ihg", "holiday inn", "sheraton", "westin",
            "shangri la", "accor", "novotel", "ibis", "mercure", "pullman", "four seasons", "ritz carlton",
            "tune hotel", "oyo", "reddoorz", "easybook", "redbus", "busonlineticket", "12go",
        ),
        "Bills" to listOf(
            "electricity", "water bill", "broadband", "internet bill", "tnb", "tenaga nasional", "mytnb", "sesb",
            "sarawak energy", "air selangor", "syabas", "ranhill", "indah water", "iwk", "unifi", "telekom",
            "maxis", "hotlink", "celcom", "xpax", "celcomdigi", "digi", "u mobile", "umobile", "yoodo", "redone",
            "tune talk", "xox", "time dotcom", "time fibre", "astro", "lhdn", "cukai", "cukai pintu", "cukai tanah",
            "dbkl", "prudential", "great eastern", "aia", "allianz", "etiqa", "takaful", "zurich", "tokio marine",
            "manulife", "axa", "at t", "verizon", "t mobile", "vodafone", "comcast", "xfinity", "singtel",
            "starhub", "optus", "telstra",
        ),
        "Shopping" to listOf(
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
        ),
        "Entertainment" to listOf(
            "cinema", "cinemas", "movie theatre", "karaoke", "bowling", "escape room", "theme park",
            "gsc", "golden screen", "tgv", "mbo", "lfs", "dadi", "imax", "red box", "neway", "sunway lagoon",
            "legoland", "kidzania", "steam", "steampowered", "playstation", "nintendo", "xbox", "epic games",
            "riot games", "garena", "razer gold", "codashop", "unipin", "roblox", "ticketmaster", "ticket2u",
            "redtix", "eventbrite", "universal studios", "disneyland",
        ),
        "Health" to listOf(
            "clinic", "klinik", "poliklinik", "hospital", "pharmacy", "farmasi", "dental", "dentist", "pergigian",
            "optical", "gym", "fitness", "watsons", "guardian", "caring pharmacy", "big pharmacy", "alpro",
            "aa pharmacy", "health lane", "healthlane", "kpj", "pantai hospital", "gleneagles", "columbia asia",
            "prince court", "bp healthcare", "pathlab", "owndays", "fitness first", "celebrity fitness",
            "anytime fitness", "chi fitness", "jatomi", "cvs", "walgreens", "boots", "rite aid",
        ),
        "Education" to listOf(
            "school", "sekolah", "tuition", "university", "universiti", "college", "kolej", "udemy", "coursera",
        ),
    )

    private val brands: Map<String, String> = listOf(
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
        ).associateBy { normalized(it) } + mapOf(
            "7 eleven" to "7E", "7eleven" to "7E", "seven eleven" to "7E", "mcdonalds" to "McDonald's", "dominos" to "Domino's",
            "nandos" to "Nando's", "zus" to "ZUS Coffee", "luckin" to "Luckin Coffee", "bakers cottage" to "Baker's Cottage",
            "grab food" to "GrabFood", "shopee food" to "ShopeeFood", "family mart" to "FamilyMart",
            "kk super mart" to "KK Mart", "lotuss" to "Lotus's", "mr d i y" to "MR.DIY", "ecoshop" to "Eco-Shop",
            "rapid kl" to "RapidKL",
        )

    private val companySuffix =
        Regex("""(^|[\s,]+)(\(?(m|malaysia)\)?\s*)?\(?(sdn|bhd|berhad)\b.*$""", RegexOption.IGNORE_CASE)

    /** Same shop, same key: branches and company suffixes are ignored. */
    fun merchantKey(merchant: String?): String? =
        merchant?.let { normalized(shortName(it)) }?.takeIf { it.isNotEmpty() }

    /** The chain's usual name ("7-ELEVEN MALAYSIA SDN BHD" is "7E"), else the name without its company suffix. */
    fun shortName(merchant: String): String {
        chain(merchant)?.let { return it }
        val name = merchant.trim()
        val suffix = companySuffix.find(name) ?: return name
        return if (suffix.range.first > 0) name.substring(0, suffix.range.first) else name
    }

    /** The common chain a name starts with. */
    fun chain(merchant: String): String? {
        val words = normalized(merchant).split(" ")
        return (minOf(5, words.size) downTo 1).firstNotNullOfOrNull { brands[words.take(it).joinToString(" ")] }
    }

    /** Default category for a merchant, or null when no keyword applies. Uses the full name, not the short one. */
    fun categoryName(merchant: String?): String? {
        val phrase = " ${normalized(merchant ?: return null)} "
        var best: Pair<String, Int>? = null
        for ((category, keywords) in merchantRules) for (keyword in keywords) {
            if (keyword.length > (best?.second ?: 0) && " $keyword " in phrase) best = category to keyword.length
        }
        return best?.first
    }

    private val personMarkers = listOf("bin", "binti", "a l", "a p")
    /** Common Malaysian Chinese surnames and Malay first names, as banks spell them. */
    private val personFirstWords = setOf(
        "ang", "beh", "chai", "chan", "cheah", "chen", "cheng", "cheong", "chew", "chia", "chin", "chong", "choo",
        "choong", "chow", "chua", "eng", "fong", "foo", "gan", "goh", "heng", "hew", "ho", "hong", "huang", "kam",
        "khoo", "khor", "koh", "kok", "kong", "kwan", "lai", "lam", "lau", "law", "lee", "leong", "lew", "li", "liew",
        "lim", "lin", "ling", "liu", "loh", "loo", "looi", "low", "mok", "neoh", "ng", "ong", "ooi", "pang", "phang",
        "quek", "saw", "seow", "siew", "sim", "siow", "soh", "tan", "tang", "tay", "tee", "teh", "teo", "teoh",
        "tham", "thong", "tiong", "toh", "voon", "wang", "wee", "wong", "woo", "yap", "yee", "yeo", "yeoh", "yew",
        "yip", "yong", "yuen", "zhang",
        "abdul", "ahmad", "mohamad", "mohamed", "mohammad", "mohd", "muhamad", "muhammad", "nur", "nurul", "siti", "syed",
    )

    /** Names of people. What they sell can't be told from the name, so it isn't guessed. Ask after [categoryName] finds nothing. */
    fun looksLikePersonName(merchant: String?): Boolean {
        val words = normalized(merchant ?: return false).split(" ")
        val phrase = " ${words.joinToString(" ")} "
        return (words.size > 1 && words[0] in personFirstWords) || personMarkers.any { " $it " in phrase }
    }

    /** Icons by the iPhone's names, so a choice made on one phone shows on the other. */
    private val iconRules = listOf(
        "ellipsis.circle" to listOf("other", "misc", "miscellaneous", "lain"),
        "wifi" to listOf("internet", "broadband", "wifi", "wi fi", "telecom"),
        "arrow.uturn.backward" to listOf("repay", "repayment", "refund", "reimbursement"),
        "arrow.up.right.circle" to listOf("lent", "lend", "lending", "loan", "pinjaman"),
        "arrow.down.circle" to listOf("income", "salary", "payroll", "wages", "gaji", "pendapatan"),
        "heart.circle" to listOf("love", "romance", "dating"),
        "heart" to listOf("health", "healthy", "beauty", "wellness", "medical", "pharmacy", "fitness", "kesihatan"),
        "cart" to listOf("groceries", "grocery", "supermarket"),
        "fork.knife" to listOf("food", "drink", "drinks", "dining", "restaurant", "coffee", "makan", "minuman"),
        "airplane" to listOf("travel", "flight", "flights", "holiday", "vacation"),
        "car" to listOf("transport", "fuel", "petrol", "parking", "toll", "commute"),
        "arrow.triangle.2.circlepath" to listOf("subscription", "subscriptions", "langganan"),
        "doc.text" to listOf("bill", "bills", "utilities", "electricity", "water", "bil"),
        "bag" to listOf("shopping", "clothes", "clothing", "fashion"),
        "film" to listOf("entertainment", "cinema", "movies", "games"),
        "house" to listOf("home", "housing", "rent", "mortgage", "sewa"),
        "gift" to listOf("gift", "gifts", "donation", "charity", "hadiah"),
        "graduationcap" to listOf("education", "school", "tuition", "books"),
    )
    val symbols = iconRules.map { it.first }
    fun suggestedSymbol(name: String): String {
        val key = normalized(name)
        val words = key.split(" ").toSet()
        return iconRules.firstOrNull { rule -> rule.second.any { it == key || it in words } }?.first ?: "tag"
    }

    /** Names that mean the same category, so phones agree on what is a duplicate. */
    fun categoryKey(name: String): String = when (val key = normalized(name)) {
        "health and beauty", "health beauty", "wellness and beauty", "wellness beauty" -> "health"
        "food and drink", "food and drinks", "food drink", "food drinks" -> "food"
        else -> key
    }

    /** Which of several duplicates stays. Same order as CategoryRules.prefers on iPhone. */
    val preferred = compareBy<Category>({ !it.name.equals(categoryKey(it.name), ignoreCase = true) }, { it.createdAt }, { it.id })

    fun normalized(name: String): String {
        val folded = Normalizer.normalize(name, Normalizer.Form.NFKD)
            .filter { it.category != CharCategory.NON_SPACING_MARK }.lowercase(Locale.ROOT)
        val words = folded.map { if (it.isWhitespace() || it.category in punctuation || it == '+') ' ' else it }
            .joinToString("").split(" ").filter { it.isNotEmpty() }
        return if (words.isEmpty()) folded.trim() else words.joinToString(" ")
    }
}
