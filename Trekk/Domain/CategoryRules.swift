import Foundation

enum CategoryRules {
    static let subscriptions = "Subscriptions"
    static let other = "Other"

    /// The categories Trekk starts with and their subcategories, in the order they are offered.
    static let starters: [(name: String, details: [String])] = [
        ("Food", ["Restaurant", "Coffee & Drinks", "Snacks", "Delivery"]),
        ("Groceries", []),
        ("Transport", ["Fuel", "Parking", "Toll", "Ride-hailing", "Public Transport", "Maintenance", "Road Tax"]),
        ("Shopping", ["Clothes & Shoes", "Electronics", "Accessories", "Online Shopping"]),
        ("Bills", ["Electricity", "Water", "Internet", "Phone", "Insurance"]),
        ("Home", ["Rent", "Mortgage", "Furniture", "Repairs", "Laundry"]),
        ("Subscriptions", ["Streaming", "Apps", "Cloud Storage", "Membership"]),
        (life, lifeDetails),
        ("Family", ["Parents", "Children", "Pets"]),
        ("Finance", ["Loan", "Investment", "Tax", "Zakat", "Bank Fees", "Fines"]),
        ("Income", ["Salary", "Bonus", "Freelance", "Business", "Dividends", "Allowance", "Sale", "Rental"]),
        ("Other", []),
    ]
    /// Subcategories that came after those above, by the category's key. `Category.subcategories` adds them, also to existing data.
    /// More later: a new list with its own number, or removed ones come back.
    static let newDetails: [String: [String]] = [
        "food": ["Fast Food"],
        "transport": ["Car Insurance", "Car Loan", "Car Rental"],
        "shopping": ["Postage & Courier"],
        "bills": ["Gas"],
        "home": ["Home Services", "Household & Garden", "Tools & Hardware"],
        "subscriptions": ["Music & Audio"],
        "personal care": ["Toiletries"],
        "travel": ["Bus & Train", "Business Trips"],
        "family": ["Child Support"],
        "gifts donations": ["Celebrations"],
        "finance": ["Professional Advice"],
        "income": ["Interest", "Grants & Aid", "Cashback & Vouchers", "Winnings", "Tax Refund", "Child Support", "Gifts"],
    ]
    /// Those of version 4: what Paybacks gives its payments.
    static let laterDetails = ["finance": [repayment, lending]]
    static let repayment = "Repayment", lending = "Lent & Borrowed"
    /// Subcategories that said nearly the same became one (version 2), by the category's key. The old names as `normalizedName` leaves
    /// them. Nothing is rewritten: `Category.subcategories` shows the new one and `Category.subcategory(of:)` finds it for older entries.
    static let merged: [String: [(name: String, old: [String])]] = [
        "transport": [("Road Tax & Insurance", ["road tax", "car insurance"])],
        "shopping": [("Clothes & Accessories", ["clothes shoes", "accessories"])],
        "home": [
            ("Furniture & Household", ["furniture", "household garden"]),
            ("Repairs & Tools", ["repairs", "tools hardware"]),
            ("Cleaning & Laundry", ["laundry", "home services"]),
        ],
        "subscriptions": [
            ("Streaming & Music", ["streaming", "music audio"]),
            ("Apps & Cloud", ["apps", "cloud storage"]),
        ],
        "family": [("Children", ["child support"])],
        "finance": [("Fees & Fines", ["bank fees", "fines", "professional advice"])],
        "income": [
            ("Business & Freelance", ["freelance", "business"]),
            ("Dividends & Interest", ["dividends", "interest"]),
            ("Allowance", ["child support"]),
            ("Grants & Tax Refund", ["grants aid", "tax refund"]),
            ("Gifts & Winnings", ["gifts", "winnings"]),
        ],
        "life entertainment": [
            ("Health care, doctor", ["clinic", "pharmacy", "dental", "eye care"]),
            ("Wellness, beauty", ["haircut", "skincare", "cosmetics", "spa massage", "toiletries"]),
            ("Active sport, fitness", ["fitness", "sports"]),
            ("Culture, sport events", ["events"]),
            ("Life events", ["weddings", "celebrations"]),
            ("Hobbies, games", ["hobbies", "games"]),
            ("Education, development", ["fees", "courses"]),
            ("Books, audio", ["books audio subscriptions", "books"]),
            ("Movies, TV", ["tv streaming", "movies"]),
            ("Holiday, trips, hotels", ["hotels", "activities", "flights", "bus train", "business trips"]),
            ("Charity, gifts", ["gifts", "charity"]),
        ],
    ]
    /// Defaults the user didn't want any more, put away together with those in `merged`.
    static let dropped = ["life entertainment": ["alcohol tobacco", "lottery gambling"]]
    static func mergedName(of name: String, in categoryKey: String) -> String? {
        let key = normalizedName(name)
        return merged[categoryKey]?.first { $0.old.contains(key) }?.name
    }
    /// Defaults with a new name (version 3), by the category's key. They stay the same subcategory, so their entries follow.
    static let renamed = ["transport": ["car maintenance": "Maintenance"]]
    static let starterVersion = 4

    // MARK: Life & Entertainment (build 146)

    static let life = "Life & Entertainment"
    static let lifeDetails = [
        "Health care, doctor", "Wellness, beauty", "Active sport, fitness", "Culture, sport events", "Life events", "Hobbies, games",
        "Education, development", "Books, audio", "Movies, TV", "Holiday, trips, hotels", "Charity, gifts", "Stationery",
    ]
    /// The categories it took the place of, by their key, and the subcategory of a payment that only had the category. `merged` says what
    /// became of their subcategories; the user's own ones move along as they are.
    static let grouped: [(key: String, home: String?)] = [
        ("health", "Health care, doctor"), ("personal care", "Wellness, beauty"), ("entertainment", nil), ("travel", "Holiday, trips, hotels"),
        ("education", "Education, development"), ("gifts donations", "Charity, gifts"),
    ]

    /// Those that came later (build 119). Existing data gets them once.
    static let laterStarters = ["Home", "Family", "Finance", "Income"]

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
            "kedai runcit", "runcit", "mini mart", "minimart", "mart", "pasar mini", "pasar tani",
            "fresh market", "wet market", "butcher", "fruits", "buah buahan", "sayur",
        ]),
        ("Food", [
            "cookie", "cookies", "biscuit", "biskut", "marshmallow", "chocolate", "coklat", "snack", "snacks", "keropok", "candy",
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
            "food", "foods", "makan", "makanan", "minuman", "selera", "katering", "masakan", "dapur", "kitchen",
            "steakhouse", "steak", "grill", "bbq", "seafood", "steamboat", "dim sum", "dimsum", "ramen",
            "noodle", "noodles", "laksa", "satay", "sate", "bakso", "briyani", "biryani", "biriyani", "kebab",
            "murtabak", "roti canai", "tomyam", "tom yam", "char kuey teow", "ikan bakar", "dessert",
            "desserts", "cendol", "ice cream", "ais krim", "gelato", "boba", "bubble tea", "juice", "donut",
            "donuts", "cake", "cakes", "kek", "kuih", "pastry", "patisserie", "espresso", "roastery", "hawker",
            "pasar malam",
        ]),
        ("Transport", [
            "ron95", "ron 95", "ron97", "ron 97", "diesel", "road tax", "car insurance", "motor insurance", "insurans kereta",
            "parking", "parkir", "petrol", "fuel", "toll", "tol", "transit", "highway", "lebuhraya", "car wash",
            "tyre", "tire", "bengkel", "ev charging", "supercharger",
            "petronas", "shell", "petron", "caltex", "bhpetrol", "bhp", "esso", "mobil", "chevron", "bp",
            "totalenergies", "texaco", "exxon", "exxonmobil", "valero", "sunoco", "arco", "phillips 66", "sinopec",
            "pertamina", "ptt", "setel", "buraqoil", "chargev", "gentari", "jomcharge",
            "grab", "grabcar", "grab car", "uber", "lyft", "bolt", "gojek", "indrive", "airasia ride",
            "rapidkl", "rapid kl", "rapid penang", "prasarana", "myrapid", "ktm", "ktmb", "mrt", "lrt", "monorail",
            "smarttag", "plus malaysia", "jpj", "puspakom", "flexiparking", "jompark", "mta", "tfl", "ez link",
            "suica", "pasmo", "hertz", "avis", "sixt", "europcar",
            "car spa", "car service", "car rental", "kereta sewa", "sewa kereta", "auto parts", "auto service",
            "spare parts", "motor", "motors", "cycle", "bicycle", "basikal", "bateri kereta", "minyak",
            "stesen minyak", "petrol station", "taxi", "teksi", "bus", "bas", "ferry", "feri", "komuter", "ets",
            "rfid",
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
            "travel", "travels", "tours", "airline", "airlines", "homestay", "chalet", "travel agency",
        ]),
        ("Bills", [
            "electricity", "water bill", "broadband", "internet bill", "tnb", "tenaga nasional", "mytnb", "sesb",
            "sarawak energy", "air selangor", "syabas", "ranhill", "indah water", "iwk", "unifi", "telekom",
            "maxis", "hotlink", "celcom", "xpax", "celcomdigi", "digi", "u mobile", "umobile", "yoodo", "redone",
            "tune talk", "xox", "time dotcom", "time fibre", "astro",
            "dbkl", "prudential", "great eastern", "aia", "allianz", "etiqa", "takaful", "zurich", "tokio marine",
            "manulife", "axa", "at t", "verizon", "t mobile", "vodafone", "comcast", "xfinity", "singtel",
            "starhub", "optus", "telstra",
            "postpaid", "prepaid", "insurance", "insurans", "elektrik", "majlis perbandaran",
            "majlis bandaraya", "majlis daerah",
        ]),
        ("Shopping", [
            "iphone", "ipad", "arduino", "laptop", "charger", "earphone", "earbuds", "headphone", "powerbank", "power bank", "keyboard", "baju", "shirt", "t shirt", "seluar", "pants", "dress", "jacket", "handbag", "pos laju", "poslaju", "ninja van", "courier", "postage",
            "fashion", "clothing", "department store", "boutique", "hardware",
            "shopee", "lazada", "zalora", "tiktok shop", "temu", "shein", "amazon", "ebay", "aliexpress", "taobao",
            "etsy", "uniqlo", "h m", "zara", "cotton on", "padini", "brands outlet", "parkson", "isetan", "sogo",
            "metrojaya", "mr diy", "mr d i y", "mr toy", "daiso", "eco shop", "ecoshop", "kaison", "ikea",
            "decathlon", "nike", "adidas", "puma", "sports direct", "al ikhsan", "jd sports", "foot locker",
            "skechers", "bata", "vincci", "charles keith", "charles and keith", "pandora", "swarovski",
            "muji", "miniso", "typo", "popular book",
            "mph", "borders", "kinokuniya", "harvey norman", "senheng", "courts", "best buy", "apple", "apple store",
            "home depot", "lowe s", "target", "ace hardware", "best denki", "xiaomi", "samsung", "huawei", "oppo",
            "lenovo", "dell", "machines", "nojima",
            "shoes", "shoe", "kasut", "butik", "pakaian", "tailor", "tudung", "hijab", "jewellery", "jewelry",
            "electronics", "elektronik", "electrical", "computer", "komputer", "mobile phone", "handphone",
            "gadget", "gadgets", "camera", "toys", "souvenir",
        ]),
        ("Entertainment", [
            "cinema", "cinemas", "movie theatre", "karaoke", "bowling", "escape room", "theme park",
            "gsc", "golden screen", "tgv", "mbo", "lfs", "dadi", "imax", "red box", "neway", "sunway lagoon",
            "legoland", "kidzania", "steam", "steampowered", "playstation", "nintendo", "xbox", "epic games",
            "riot games", "garena", "razer gold", "codashop", "unipin", "roblox", "ticketmaster", "ticket2u",
            "redtix", "eventbrite", "universal studios", "disneyland",
            "arcade", "snooker", "billiard", "billiards", "paintball", "go kart", "futsal", "badminton",
            "pickleball", "golf", "stadium", "museum", "zoo", "aquarium", "concert", "funfair", "timezone",
            "internet cafe", "cyber cafe", "esports", "swimming pool",
        ]),
        ("Health", [
            "clinic", "klinik", "poliklinik", "hospital", "pharmacy", "farmasi", "dental", "dentist", "pergigian",
            "optical", "gym", "fitness", "watsons", "guardian", "caring pharmacy", "big pharmacy", "alpro",
            "aa pharmacy", "health lane", "healthlane", "kpj", "pantai hospital", "gleneagles", "columbia asia",
            "prince court", "bp healthcare", "pathlab", "owndays", "fitness first", "celebrity fitness",
            "anytime fitness", "chi fitness", "jatomi", "cvs", "walgreens", "boots", "rite aid",
            "medical", "medical centre", "institut jantung", "perubatan", "kesihatan", "healthcare", "doctor", "doktor", "physio",
            "physiotherapy", "fisioterapi", "chiropractic", "optometry", "optometrist", "optik", "spectacles",
            "cermin mata", "gigi", "yoga", "pilates",
        ]),
        ("Education", [
            "school", "sekolah", "tuition", "university", "universiti", "college", "kolej", "udemy", "coursera",
            "kindergarten", "tadika", "tabika", "academy", "akademi", "institute", "institut", "bookstore",
            "book store", "books", "kedai buku", "stationery", "alat tulis", "yuran", "training", "learning",
            "tutor", "polytechnic", "politeknik",
        ]),
        ("Personal Care", [
            "hair", "hairs", "haircut", "haircuts", "hairdresser", "hairdressers", "hairdressing",
            "hairstylist", "hairstyling", "hairstudio", "hairsalon", "hair salon", "salon", "saloon", "barber",
            "barbers", "barbershop", "barber shop", "rambut", "gunting rambut", "potong rambut",
            "kedai gunting", "tukang gunting", "beauty", "kecantikan", "cosmetic", "cosmetics", "kosmetik",
            "skincare", "skin care", "facial", "aesthetic", "aesthetics", "grooming", "nail", "nails",
            "manicure", "pedicure", "lash", "lashes", "eyelash", "brow", "brows", "waxing", "spa", "massage",
            "urut", "reflexology", "refleksologi", "sauna", "perfume", "minyak wangi", "sephora", "sasa",
            "bath body works", "the body shop", "innisfree",
            "ampoule", "serum", "sunscreen", "sunblock", "moisturiser", "moisturizer", "cleanser", "lipstick", "shampoo",
            "edp", "edt", "eau de parfum",
        ]),
        ("Home", [
            "furniture", "perabot", "laundry", "laundrette", "laundromat", "dobi", "cleaning",
            "cleaning service", "plumber", "plumbing", "aircond", "air cond", "locksmith", "pest control",
            "renovation", "interior design", "rumah sewa", "sewa rumah",
        ]),
        ("Family", [
            "pet", "pets", "pet shop", "petshop", "pet store", "pet food", "pet clinic", "pet salon",
            "pet grooming", "veterinary", "vet", "klinik haiwan", "klinik veterinar", "taska",
            "childcare", "child care", "daycare", "baby", "kids", "kidz",
        ]),
        ("Gifts & Donations", [
            "florist", "flowers", "kedai bunga", "gift", "gifts", "gift shop", "hadiah", "donation",
            "derma", "sedekah", "infaq", "infak", "wakaf", "masjid", "surau", "gereja",
            "kuil", "charity", "yayasan",
        ]),
        ("Finance", [
            "zakat", "lhdn", "lembaga hasil", "hasil dalam negeri", "income tax", "cukai", "cukai pintu",
            "cukai tanah", "ptptn", "loan", "pinjaman", "hire purchase", "saman", "tabung haji", "asnb",
            "amanah saham", "kwsp", "perkeso", "socso", "stashaway", "wahed", "moomoo", "luno", "money changer",
            "remittance", "western union", "aeon credit", "bank charges", "service charge",
        ]),
    ]

    /// Which subcategory a word points to, within the category that `merchantRules` gives. By the category's key.
    /// Food has none: the user wants food to stay just Food.
    private static let detailRules: [String: [(detail: String, keywords: [String])]] = [
        "transport": [
            ("Fuel", ["petrol", "fuel", "petronas", "shell", "petron", "caltex", "bhpetrol", "bhp", "esso", "chevron", "bp", "totalenergies", "setel", "buraqoil", "minyak", "stesen minyak", "petrol station", "chargev", "gentari", "jomcharge", "ev charging", "supercharger", "ron95", "ron 95", "ron97", "ron 97", "diesel"]),
            ("Parking", ["parking", "parkir", "flexiparking", "jompark"]),
            ("Toll", ["toll", "tol", "highway", "lebuhraya", "smarttag", "plus malaysia", "rfid"]),
            ("Ride-hailing", ["grab", "grabcar", "grab car", "uber", "lyft", "bolt", "gojek", "indrive", "airasia ride", "taxi", "teksi"]),
            ("Public Transport", ["rapidkl", "rapid kl", "rapid penang", "prasarana", "myrapid", "ktm", "ktmb", "mrt", "lrt", "monorail", "komuter", "ets", "bus", "bas", "ferry", "feri", "transit"]),
            ("Maintenance", ["bengkel", "tyre", "tire", "car wash", "car spa", "car service", "spare parts", "auto parts", "auto service", "bateri kereta", "motor", "motors"]),
            ("Road Tax & Insurance", ["jpj", "puspakom", "road tax", "car insurance", "motor insurance", "insurans kereta"]),
            ("Car Rental", ["car rental", "kereta sewa", "sewa kereta", "hertz", "avis", "sixt", "europcar"]),
        ],
        "bills": [
            ("Electricity", ["electricity", "tnb", "tenaga nasional", "mytnb", "sesb", "sarawak energy", "elektrik"]),
            ("Water", ["water bill", "air selangor", "syabas", "ranhill", "indah water", "iwk"]),
            ("Internet", ["broadband", "internet bill", "unifi", "telekom", "time dotcom", "time fibre"]),
            ("Phone", ["maxis", "hotlink", "celcom", "xpax", "celcomdigi", "digi", "u mobile", "umobile", "yoodo", "redone", "tune talk", "xox", "postpaid", "prepaid"]),
            ("Insurance", ["insurance", "insurans", "takaful", "prudential", "great eastern", "aia", "allianz", "etiqa", "zurich", "tokio marine", "manulife", "axa"]),
        ],
        "shopping": [
            ("Electronics", ["electronics", "elektronik", "electrical", "computer", "komputer", "laptop", "mobile phone", "handphone", "iphone", "ipad", "arduino", "gadget", "gadgets", "camera", "charger", "earphone", "earbuds", "headphone", "powerbank", "power bank", "keyboard", "senheng", "harvey norman", "machines", "best denki"]),
            ("Clothes & Accessories", ["uniqlo", "padini", "cotton on", "h m", "zara", "brands outlet", "vincci", "charles keith", "charles and keith", "bata", "skechers", "fashion", "clothing", "boutique", "butik", "pakaian", "tudung", "hijab", "baju", "shirt", "t shirt", "seluar", "pants", "dress", "jacket", "shoes", "shoe", "kasut", "handbag", "jewellery", "jewelry"]),
            ("Online Shopping", ["shopee", "lazada", "tiktok shop", "temu", "shein", "amazon", "aliexpress", "taobao", "zalora"]),
            ("Postage & Courier", ["pos laju", "poslaju", "ninja van", "courier", "postage"]),
        ],
        "subscriptions": [
            ("Streaming & Music", ["netflix", "spotify", "youtube premium", "youtube music", "disney", "disney plus", "hotstar", "viu", "iqiyi", "wetv", "hbo", "hbo go", "prime video", "crunchyroll", "dazn", "tidal", "deezer", "joox", "astro go", "sooka", "unifi tv", "apple music", "apple tv"]),
            ("Apps & Cloud", ["openai", "chatgpt", "icloud", "google one", "google storage", "adobe", "microsoft 365", "office 365", "canva", "notion", "dropbox", "github", "figma", "grammarly", "anthropic", "claude ai", "midjourney", "perplexity", "1password", "evernote"]),
        ],
        "home": [
            ("Cleaning & Laundry", ["laundry", "laundrette", "laundromat", "dobi", "cleaning", "cleaning service"]),
            ("Repairs & Tools", ["plumber", "plumbing", "aircond", "air cond", "locksmith", "pest control", "renovation"]),
            ("Furniture & Household", ["furniture", "perabot"]),
            ("Rent", ["rumah sewa", "sewa rumah"]),
        ],
        "family": [
            ("Pets", ["pet", "pets", "pet shop", "petshop", "pet store", "pet food", "pet clinic", "pet salon", "pet grooming", "veterinary", "vet", "klinik haiwan", "klinik veterinar"]),
            ("Children", ["taska", "childcare", "child care", "daycare", "baby", "kids", "kidz"]),
        ],
        "finance": [
            ("Zakat", ["zakat"]),
            ("Tax", ["lhdn", "lembaga hasil", "hasil dalam negeri", "income tax", "cukai", "cukai pintu", "cukai tanah"]),
            ("Loan", ["ptptn", "loan", "pinjaman", "hire purchase"]),
            ("Investment", ["asnb", "amanah saham", "tabung haji", "stashaway", "wahed", "moomoo", "luno"]),
            ("Fees & Fines", ["saman", "bank charges", "service charge"]),
        ],
        "health": [
            ("Active sport, fitness", ["gym", "fitness", "fitness first", "celebrity fitness", "anytime fitness", "chi fitness", "jatomi", "yoga", "pilates"]),
        ],
        "entertainment": [
            ("Movies, TV", ["cinema", "cinemas", "movie theatre", "gsc", "golden screen", "tgv", "mbo", "lfs", "dadi", "imax"]),
            ("Hobbies, games", ["steam", "steampowered", "playstation", "nintendo", "xbox", "epic games", "riot games", "garena", "razer gold", "codashop", "unipin", "roblox", "arcade", "timezone", "esports", "cyber cafe", "internet cafe"]),
            ("Active sport, fitness", ["futsal", "badminton", "pickleball", "golf", "bowling", "swimming pool", "snooker", "billiard", "billiards"]),
            ("Culture, sport events", ["concert", "museum", "stadium", "ticketmaster", "ticket2u", "redtix", "eventbrite", "zoo", "aquarium"]),
        ],
        "education": [
            ("Stationery", ["stationery", "alat tulis"]),
        ],
    ]

    /// The subcategory a shop or an item points to. The longest word wins, as above.
    static func detailName(for text: String?, in category: String) -> String? {
        let key = categoryKey(category), rules = (detailRules[key] ?? []) + (everydayDetails[key] ?? [])
        guard let text, !rules.isEmpty else { return nil }
        let phrase = " \(normalizedName(text)) "
        var best: (detail: String, length: Int)?
        for rule in rules {
            for keyword in rule.keywords where keyword.count > (best?.length ?? 0) && phrase.contains(" \(keyword) ") {
                best = (rule.detail, keyword.count)
            }
        }
        if let best { return best.detail }
        guard let brand = chain(text), normalizedName(brand) != normalizedName(text) else { return nil }
        return detailName(for: brand, in: category)
    }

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
            "Touch 'n Go", "CARiNG Pharmacy", "CelcomDigi", "U Mobile", "Setel", "YouTube",
        ]
        var map = Dictionary(uniqueKeysWithValues: names.map { (normalizedName($0), $0) })
        let aliases = [
            "7 eleven": "7E", "7eleven": "7E", "seven eleven": "7E", "mcdonalds": "McDonald's", "dominos": "Domino's",
            "nandos": "Nando's", "zus": "ZUS Coffee", "luckin": "Luckin Coffee", "bakers cottage": "Baker's Cottage",
            "grab food": "GrabFood", "shopee food": "ShopeeFood", "family mart": "FamilyMart",
            "kk super mart": "KK Mart", "lotuss": "Lotus's", "mr d i y": "MR.DIY", "ecoshop": "Eco-Shop",
            "rapid kl": "RapidKL", "7e": "7E", "touch n go": "Touch 'n Go", "touchngo": "Touch 'n Go", "touch and go": "Touch 'n Go",
            // Registered companies behind one brand only, each checked. QSR runs both KFC and Pizza Hut, so it isn't here.
            "gerbang alaf": "McDonald's", "99 speed mart": "99 Speedmart", "phd delivery": "Pizza Hut", "dommal food": "Domino's",
            "berjaya starbucks": "Starbucks", "berjaya roasters": "Kenny Rogers", "loob holding": "Tealive", "bb coffee": "Bask Bear",
            "zuspresso": "ZUS Coffee", "kopitiam asia pacific": "OldTown", "golden scoop": "Baskin Robbins", "kk supermart superstore": "KK Mart", "kk supermart": "KK Mart",
            "ql maxincome": "FamilyMart", "maxincome resources": "FamilyMart", "tfp retail": "Village Grocer", "trendcell": "Jaya Grocer",
            "gch retail": "Giant", "watson s personal care": "Watsons", "watsons personal care": "Watsons", "caring pharmacy retail management": "CARiNG Pharmacy",
            "myteksi": "Grab", "grabcar": "Grab", "tng digital": "Touch 'n Go", "setel ventures": "Setel", "petronas dagangan": "PETRONAS",
            "boustead petroleum": "BHPetrol", "ikano handel": "IKEA", "padini dot com": "Padini", "senheng electric kl": "Senheng", "senheng electric": "Senheng",
            "shopee mobile": "Shopee", "ecart services": "Lazada", "delivery hero malaysia": "foodpanda", "maxis broadband": "Maxis",
            "telekom malaysia": "Unifi", "tm technology services": "Unifi", "measat broadcast network systems": "Astro", "measat broadcast": "Astro", "tenaga nasional": "TNB", "apple com bill": "Apple",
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
    static func chain(_ merchant: String) -> String? { brand(in: merchant)?.name }

    /// The same, with what stands behind it as it was written.
    static func brand(in merchant: String) -> (name: String, rest: String)? {
        let words = merchant.split { $0.isWhitespace || $0.isPunctuation || $0 == "+" }
        for count in stride(from: min(5, words.count), to: 0, by: -1) {
            if let brand = brands[normalizedName(words.prefix(count).joined(separator: " "))] { return (brand, String(merchant[words[count - 1].endIndex...])) }
        }
        return nil
    }

    /// Default category for a merchant, or nil when no keyword applies.
    static func categoryName(forMerchant merchant: String?) -> String? {
        guard let merchant else { return nil }
        // The full name, not the short one: "ABC SDN BHD PARKING" should still find "parking".
        let words = normalizedName(merchant).split(separator: " ")
        var best: (category: String, length: Int, rule: Int)?
        for start in words.indices {
            for end in start..<min(start + index.longest, words.count) {
                let phrase = words[start...end].joined(separator: " ")
                // Tea when it stands alone, otherwise mostly a surname.
                guard phrase != "teh" || words.count == 1, let found = index.words[phrase] ?? singular(phrase) else { continue }
                // The longest wins, then the earlier rule.
                if let best, (best.length, found.rule) >= (phrase.count, best.rule) { continue }
                best = (found.category, phrase.count, found.rule)
            }
        }
        if let best { return best.category }
        // The company behind a chain: "GERBANG ALAF …" is McDonald's.
        guard let brand = chain(merchant), normalizedName(brand) != normalizedName(merchant) else { return nil }
        return categoryName(forMerchant: brand)
    }

    /// Every word of `merchantRules` and `EverydayWords` with its category, because it is asked at each key while typing.
    private static let index: (words: [String: (category: String, rule: Int)], longest: Int) = {
        var words: [String: (category: String, rule: Int)] = [:]
        for (number, rule) in (merchantRules + EverydayWords.rules.map { ($0.category, $0.words) }).enumerated() {
            for keyword in rule.keywords where words[keyword] == nil { words[keyword] = (rule.category, number) }
        }
        return (words, words.keys.map { $0.split(separator: " ").count }.max() ?? 1)
    }()

    private static let everydayDetails: [String: [(detail: String, keywords: [String])]] =
        Dictionary(grouping: EverydayWords.rules.filter { $0.detail != nil }) { categoryKey($0.category) }.mapValues { $0.map { ($0.detail!, $0.words) } }

    /// "burgers" is a burger. Only for food and everyday things: a shop's name has one spelling.
    private static func singular(_ phrase: String) -> (category: String, rule: Int)? {
        guard phrase.count > 4, phrase.hasSuffix("s"), let found = index.words[String(phrase.dropLast())],
              found.category == "Food" || found.rule >= merchantRules.count else { return nil }
        return found
    }

    /// What the words of a payment say, and which of its texts said so. What was bought says more than a marketplace does, and
    /// food is food at a petrol station too, but not in "ride to KFC".
    static func category(forMerchant merchant: String?, note: String?) -> (name: String?, from: [String?]) {
        let shop = categoryName(forMerchant: merchant), item = categoryName(forMerchant: note)
        let isTrip = !Set(normalizedName(note ?? "").split(separator: " ")).isDisjoint(with: ["to", "from", "ke", "dari", "balik"])
        let eaten = item == "Food" && (shop == "Transport" || shop == "Entertainment") && !isTrip
        let name = shop == nil || shop == "Shopping" || eaten ? item ?? shop : shop
        return (name, [name == item ? note : nil, name == shop ? merchant : nil])
    }

    static func isOther(_ category: Category?) -> Bool { category.map { categoryKey($0.name) == categoryKey(other) } ?? true }

    // MARK: Questions for the on-device model

    /// What it may choose from for a payment: not Other, which is no answer, and not money in.
    static func spendingChoices(_ categories: [Category]) -> [Category] {
        categories.inOrder().filter { !["ellipsis.circle", "arrow.down.circle"].contains(suggestedSymbol(for: $0.name)) }
    }

    /// "Personal Care (Haircut, Skincare)": a name alone says too little.
    static func meaning(_ category: Category) -> String {
        let names = category.choices.map(\.name)
        return names.isEmpty ? category.name : "\(category.name) (\(names.joined(separator: ", ")))"
    }

    private static let emptyWords: Set<String> = [
        "studio", "house", "centre", "center", "enterprise", "ent", "resources", "trading", "holdings", "services", "global",
        "group", "shop", "store", "kedai", "company", "sdn", "bhd", "malaysia",
    ]

    /// The word the model went by has to be in the name and has to say something, or its answer is a guess.
    static func isClue(_ clue: String, in merchant: String) -> Bool {
        let words = normalizedName(clue).split(separator: " ").map(String.init)
        return words.contains { $0.count > 1 && !emptyWords.contains($0) } && " \(normalizedName(merchant)) ".contains(" \(words.joined(separator: " ")) ")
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
        ("heart", ["health", "healthy", "wellness", "medical", "pharmacy", "fitness", "kesihatan"]),
        ("scissors", ["personal", "beauty", "grooming", "hair", "salon", "skincare", "spa"]),
        ("cart", ["groceries", "grocery", "supermarket"]),
        ("fork.knife", ["food", "drink", "drinks", "dining", "restaurant", "coffee", "makan", "minuman"]),
        ("airplane", ["travel", "flight", "flights", "holiday", "vacation"]),
        ("car", ["transport", "fuel", "petrol", "parking", "toll", "commute"]),
        ("arrow.triangle.2.circlepath", ["subscription", "subscriptions", "langganan"]),
        ("doc.text", ["bill", "bills", "utilities", "electricity", "water", "bil"]),
        ("bag", ["shopping", "clothes", "clothing", "fashion"]),
        ("figure.stand", ["life entertainment", "life and entertainment"]),
        ("film", ["entertainment", "cinema", "movies", "games"]),
        ("house", ["home", "housing", "rent", "mortgage", "sewa"]),
        ("gift", ["gift", "gifts", "donation", "charity", "hadiah"]),
        ("graduationcap", ["education", "school", "tuition", "books"]),
        ("figure.and.child.holdinghands", ["family", "keluarga", "parents", "baby"]),
        ("banknote", ["finance", "financial", "tax", "insurance", "investment", "investments", "savings", "zakat"]),
    ]

    static let symbols = iconRules.map(\.symbol)

    /// Icons of subcategories. The first rule with a word of the name wins, so the longer ones stand first. Main categories don't
    /// use them: their icons stay as they are.
    private static let detailIcons: [(symbol: String, words: [String])] = [
        ("car.side.rear.and.collision.and.car.side.front", ["car insurance", "motor insurance"]),
        ("lock.shield", ["home insurance", "house insurance"]),
        ("licenseplate", ["road tax", "roadtax", "cukai jalan"]),
        ("umbrella", ["insurance", "takaful"]),
        ("car.badge.gearshape", ["car maintenance", "car service", "car repair", "car repairs", "workshop", "tyres", "bengkel"]),
        ("creditcard", ["car loan", "credit card"]),
        ("car.2", ["car rental"]),
        ("takeoutbag.and.cup.and.straw", ["fast food", "takeaway", "take away", "tapau"]),
        ("fork.knife.circle", ["restaurant", "restaurants", "dining", "restoran"]),
        ("cup.and.saucer", ["coffee", "cafe", "kopi", "tea", "drinks", "minuman"]),
        ("popcorn", ["snack", "snacks", "dessert", "desserts", "kuih"]),
        ("moped", ["delivery", "penghantaran"]),
        ("fuelpump", ["fuel", "petrol", "diesel", "minyak"]),
        ("parkingsign.circle", ["parking", "parkir"]),
        ("road.lanes", ["toll", "tolls", "tol"]),
        ("figure.wave", ["ride hailing", "taxi", "teksi", "grab"]),
        ("train.side.front.car", ["train", "trains", "ets", "ktm"]),
        ("bus", ["public transport", "bus", "bas", "lrt", "mrt"]),
        ("tshirt", ["clothes", "clothing", "shoes", "fashion", "pakaian", "baju"]),
        ("laptopcomputer", ["electronics", "gadgets", "computer", "freelance", "invoices"]),
        ("watch.analog", ["accessories", "jewellery", "jewelry", "watches"]),
        ("shippingbox", ["online shopping", "parcel", "parcels"]),
        ("envelope", ["postage", "courier", "mail", "pos"]),
        ("bolt", ["electricity", "electric", "elektrik", "tnb"]),
        ("drop", ["water"]),
        ("iphone", ["phone", "mobile", "prepaid", "postpaid", "telefon"]),
        ("flame", ["gas"]),
        ("key", ["rent", "sewa"]),
        ("building.columns", ["mortgage", "fees", "fee", "yuran"]),
        ("sofa", ["furniture", "perabot"]),
        ("washer", ["laundry", "dobi"]),
        ("bubbles.and.sparkles", ["home services", "cleaning", "cleaner", "maid"]),
        ("leaf", ["garden", "gardening", "household", "plants"]),
        ("hammer", ["tools", "hardware"]),
        ("wrench.and.screwdriver", ["repairs", "repair", "maintenance", "renovation"]),
        ("tv", ["streaming", "tv", "television"]),
        ("square.grid.2x2", ["apps", "app", "software"]),
        ("cloud", ["cloud"]),
        ("person.text.rectangle", ["membership", "memberships"]),
        ("book", ["books", "book", "buku"]),
        ("headphones", ["music", "audio", "podcasts"]),
        ("heart", ["health care", "weddings", "wedding", "kahwin"]),
        ("scissors", ["wellness beauty"]),
        ("stethoscope", ["clinic", "doctor", "hospital", "medical", "klinik"]),
        ("pills", ["pharmacy", "medicine", "farmasi", "ubat"]),
        ("mouth", ["dental", "dentist", "gigi"]),
        ("eyeglasses", ["eye", "optical", "glasses"]),
        ("dumbbell", ["fitness", "gym"]),
        ("comb", ["haircut", "hair", "barber", "rambut"]),
        ("face.smiling", ["skincare", "facial"]),
        ("paintbrush.pointed", ["cosmetics", "makeup"]),
        ("camera.macro", ["spa", "massage", "urut"]),
        ("shower", ["toiletries"]),
        ("movieclapper", ["movies", "movie", "cinema", "wayang"]),
        ("gamecontroller", ["games", "game", "gaming"]),
        ("party.popper", ["celebrations", "celebration", "party", "birthday", "birthdays", "kenduri", "life events"]),
        ("ticket", ["events", "event", "concerts", "tickets"]),
        ("soccerball", ["sports", "sport", "sukan"]),
        ("paintpalette", ["hobbies", "hobby"]),
        ("wineglass", ["alcohol", "tobacco", "cigarettes"]),
        ("dice", ["lottery", "gambling"]),
        ("airplane.departure", ["flights", "flight"]),
        ("airplane", ["holiday", "holidays", "vacation"]),
        ("bed.double", ["hotels", "hotel", "accommodation"]),
        ("map", ["activities", "tours", "sightseeing"]),
        ("suitcase.rolling", ["business trips", "business trip", "outstation"]),
        ("briefcase", ["business", "perniagaan"]),
        ("play.rectangle", ["courses", "course", "classes", "kursus"]),
        ("pencil.and.ruler", ["stationery", "alat tulis"]),
        ("figure.2", ["parents", "ibu bapa"]),
        ("stroller", ["child support", "baby", "nafkah"]),
        ("figure.child", ["children", "child", "kids", "anak"]),
        ("pawprint", ["pets", "pet", "cat", "dog", "kucing"]),
        ("gift", ["charity gifts"]),
        ("giftcard", ["gifts", "gift", "hadiah"]),
        ("hands.and.sparkles", ["charity", "donation", "donations", "sedekah", "grants", "aid", "bantuan"]),
        ("signature", ["loan", "loans", "pinjaman"]),
        ("chart.line.uptrend.xyaxis", ["investment", "investments", "stocks", "pelaburan"]),
        ("doc.text", ["tax refund"]),
        ("moon.stars", ["zakat", "fitrah"]),
        ("percent", ["tax", "interest", "cukai"]),
        ("exclamationmark.triangle", ["fines", "fine", "summons", "saman"]),
        ("bubble.left.and.bubble.right", ["advice", "advisory", "legal", "lawyer", "consultation"]),
        ("banknote", ["salary", "wages", "gaji"]),
        ("star", ["bonus"]),
        ("chart.pie", ["dividends", "dividend"]),
        ("wallet.bifold", ["allowance", "elaun"]),
        ("storefront", ["sale", "sales", "jualan"]),
        ("house", ["rental"]),
        ("person.2", ["lent", "borrowed", "hutang"]),
        ("arrow.uturn.backward", ["cashback", "vouchers", "voucher"]),
        ("trophy", ["winnings", "prize", "prizes"]),
    ]

    /// Every icon a subcategory can have.
    static let detailSymbols = detailIcons.map(\.symbol) + symbols.filter { symbol in !detailIcons.contains { $0.symbol == symbol } }

    /// Nil: nothing fits the name, so it looks like its category.
    static func detailSymbol(for name: String) -> String? {
        let key = " \(normalizedName(name)) "
        if let rule = detailIcons.first(where: { $0.words.contains { key.contains(" \($0) ") } }) { return rule.symbol }
        let symbol = suggestedSymbol(for: name)
        return symbol == "tag" ? nil : symbol
    }

    /// For a category whose colour nobody chose. Every one is also offered in the form.
    private static let colors = [
        "ellipsis.circle": 0x94A3B8, "wifi": 0x60A5FA, "arrow.uturn.backward": 0x94A3B8, "arrow.up.right.circle": 0xFDBA74,
        "arrow.down.circle": 0x34D399, "heart.circle": 0xFB7185, "heart": 0xFB7185, "scissors": 0xE879F9,
        "cart": 0x4ADE80, "fork.knife": 0xFF7938, "airplane": 0x22D3EE, "car": 0x60A5FA,
        "arrow.triangle.2.circlepath": 0xA78BFA, "doc.text": 0xFACC15, "bag": 0xF472B6, "film": 0x818CF8, "figure.stand": 0xA3E635,
        "house": 0x2DD4BF, "gift": 0xF87171, "graduationcap": 0xA3E635, "figure.and.child.holdinghands": 0xFDBA74,
        "banknote": 0x94A3B8,
    ]
    static func suggestedColor(for name: String) -> Int { colors[suggestedSymbol(for: name)] ?? 0xE8742E }

    static func suggestedSymbol(for name: String) -> String {
        let key = normalizedName(name)
        let words = Set(key.split(separator: " ").map(String.init))
        return iconRules.first { rule in
            rule.words.contains { $0 == key || words.contains($0) }
        }?.symbol ?? "tag"
    }

    /// The one for money in.
    static func isIncome(_ category: Category) -> Bool { suggestedSymbol(for: category.name) == "arrow.down.circle" }

    static func categoryKey(_ name: String) -> String {
        let key = normalizedName(name)
        switch key {
        case "health and beauty", "health beauty", "wellness and beauty", "wellness beauty":
            return "health"
        case "food and drink", "food and drinks", "food drink", "food drinks":
            return "food"
        case "education development", "education and development":
            return "education"
        case "life and entertainment":
            return "life entertainment"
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

    /// 0xE8742E is stored when nobody chose a colour, so it follows the name too.
    var displayColor: Int { colorHex == 0xE8742E ? CategoryRules.suggestedColor(for: name) : colorHex }
}

extension [Category] {
    /// As offered when choosing one: Trekk's own order, then the user's by name, then money in and Other.
    /// For income, the ones for money in come first.
    func inOrder(income: Bool = false) -> [Category] {
        let ranks = Dictionary(uniqueKeysWithValues: CategoryRules.starters.enumerated().map { (CategoryRules.categoryKey($1.name), $0) })
        func rank(_ category: Category) -> Int {
            let key = CategoryRules.categoryKey(category.name)
            if key == CategoryRules.categoryKey(CategoryRules.other) { return 300 }
            if CategoryRules.isIncome(category) { return income ? -1 : 200 }
            return ranks[key] ?? 100
        }
        return sorted { (a: Category, b: Category) -> Bool in
            let ranks = (rank(a), rank(b))
            if ranks.0 != ranks.1 { return ranks.0 < ranks.1 }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }
}
