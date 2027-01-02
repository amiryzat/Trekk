package com.amiryzat.trekk.domain

import java.text.Normalizer
import java.util.Locale

/** Port of Trekk/Domain/CategoryRules.swift. Keep the lists in step: a chain added there belongs here too. */
object CategoryRules {
    const val subscriptions = "Subscriptions"
    const val other = "Other"

    // Life & Entertainment (0.15.0)

    const val life = "Life & Entertainment"
    val lifeDetails = listOf("Health care, doctor", "Wellness, beauty", "Active sport, fitness", "Culture, sport events", "Life events", "Hobbies, games",
        "Education, development", "Books, audio", "Movies, TV", "Holiday, trips, hotels", "Charity, gifts", "Stationery")
    /**
     * The categories it took the place of, by their key, and the subcategory of a payment that only had the category. [merged] says what
     * became of their subcategories; the user's own ones move along as they are.
     */
    val grouped: Map<String, String?> = linkedMapOf("health" to "Health care, doctor", "personal care" to "Wellness, beauty", "entertainment" to null,
        "travel" to "Holiday, trips, hotels", "education" to "Education, development", "gifts donations" to "Charity, gifts")

    /** The categories Trekk starts with and their subcategories, in the order they are offered. */
    val starters: Map<String, List<String>> = linkedMapOf(
        "Food" to listOf("Restaurant", "Coffee & Drinks", "Snacks", "Delivery"),
        "Groceries" to listOf(),
        "Transport" to listOf("Fuel", "Parking", "Toll", "Ride-hailing", "Public Transport", "Maintenance", "Road Tax"),
        "Shopping" to listOf("Clothes & Shoes", "Electronics", "Accessories", "Online Shopping"),
        "Bills" to listOf("Electricity", "Water", "Internet", "Phone", "Insurance"),
        "Home" to listOf("Rent", "Mortgage", "Furniture", "Repairs", "Laundry"),
        "Subscriptions" to listOf("Streaming", "Apps", "Cloud Storage", "Membership"),
        life to lifeDetails,
        "Family" to listOf("Parents", "Children", "Pets"),
        "Finance" to listOf("Loan", "Investment", "Tax", "Zakat", "Bank Fees", "Fines"),
        "Income" to listOf("Salary", "Bonus", "Freelance", "Business", "Dividends", "Allowance", "Sale", "Rental"),
        "Other" to listOf(),
    )
    val defaultCategories = starters.keys
    /**
     * Subcategories that came after those above, by the category's key. [Category.subcategories] adds them, also to existing data.
     * More later: a new list with its own number, or removed ones come back.
     */
    /** Those of version 4: what Paybacks gives its payments. */
    const val repayment = "Repayment"
    const val lending = "Lent & Borrowed"
    val laterDetails = mapOf("finance" to listOf(repayment, lending))
    val newDetails: Map<String, List<String>> = mapOf(
        "food" to listOf("Fast Food"),
        "transport" to listOf("Car Insurance", "Car Loan", "Car Rental"),
        "shopping" to listOf("Postage & Courier"),
        "bills" to listOf("Gas"),
        "home" to listOf("Home Services", "Household & Garden", "Tools & Hardware"),
        "subscriptions" to listOf("Music & Audio"),
        "personal care" to listOf("Toiletries"),
        "travel" to listOf("Bus & Train", "Business Trips"),
        "family" to listOf("Child Support"),
        "gifts donations" to listOf("Celebrations"),
        "finance" to listOf("Professional Advice"),
        "income" to listOf("Interest", "Grants & Aid", "Cashback & Vouchers", "Winnings", "Tax Refund", "Child Support", "Gifts"),
    )
    /**
     * Subcategories that said nearly the same became one (version 2), by the category's key. The old names as [normalized] leaves them.
     * Nothing is rewritten: [Category.subcategories] shows the new one and [Category.subcategory] finds it for older entries.
     */
    val merged: Map<String, List<Pair<String, List<String>>>> = mapOf(
        "transport" to listOf("Road Tax & Insurance" to listOf("road tax", "car insurance")),
        "shopping" to listOf("Clothes & Accessories" to listOf("clothes shoes", "accessories")),
        "home" to listOf(
            "Furniture & Household" to listOf("furniture", "household garden"),
            "Repairs & Tools" to listOf("repairs", "tools hardware"),
            "Cleaning & Laundry" to listOf("laundry", "home services"),
        ),
        "subscriptions" to listOf(
            "Streaming & Music" to listOf("streaming", "music audio"),
            "Apps & Cloud" to listOf("apps", "cloud storage"),
        ),
        "family" to listOf("Children" to listOf("child support")),
        "finance" to listOf("Fees & Fines" to listOf("bank fees", "fines", "professional advice")),
        "income" to listOf(
            "Business & Freelance" to listOf("freelance", "business"),
            "Dividends & Interest" to listOf("dividends", "interest"),
            "Allowance" to listOf("child support"),
            "Grants & Tax Refund" to listOf("grants aid", "tax refund"),
            "Gifts & Winnings" to listOf("gifts", "winnings"),
        ),
        "life entertainment" to listOf(
            "Health care, doctor" to listOf("clinic", "pharmacy", "dental", "eye care"),
            "Wellness, beauty" to listOf("haircut", "skincare", "cosmetics", "spa massage", "toiletries"),
            "Active sport, fitness" to listOf("fitness", "sports"),
            "Culture, sport events" to listOf("events"),
            "Life events" to listOf("weddings", "celebrations"),
            "Hobbies, games" to listOf("hobbies", "games"),
            "Education, development" to listOf("fees", "courses"),
            "Books, audio" to listOf("books audio subscriptions", "books"),
            "Movies, TV" to listOf("tv streaming", "movies"),
            "Holiday, trips, hotels" to listOf("hotels", "activities", "flights", "bus train", "business trips"),
            "Charity, gifts" to listOf("gifts", "charity"),
        ),
    )
    /** Defaults the user didn't want any more, put away together with those in [merged]. */
    val dropped = mapOf("life entertainment" to listOf("alcohol tobacco", "lottery gambling"))
    fun mergedName(name: String, categoryKey: String) = normalized(name).let { key -> merged[categoryKey]?.find { key in it.second }?.first }
    /** Defaults with a new name (version 3), by the category's key. They stay the same subcategory, so their entries follow. */
    val renamed = mapOf("transport" to mapOf("car maintenance" to "Maintenance"))
    const val starterVersion = 4
    /** Those that came later (0.11.7). Existing data gets them once. */
    val laterStarters = listOf("Home", "Family", "Finance", "Income")
    fun starter(name: String, now: Long, id: String = java.util.UUID.randomUUID().toString()) = Category(id, name, now, extra = CategoryExtra(details = starters[name]?.ifEmpty { null }))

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
            "kedai runcit", "runcit", "mini mart", "minimart", "mart", "pasar mini", "pasar tani",
            "fresh market", "wet market", "butcher", "fruits", "buah buahan", "sayur",
        ),
        "Food" to listOf(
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
        ),
        "Transport" to listOf(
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
            "travel", "travels", "tours", "airline", "airlines", "homestay", "chalet", "travel agency",
        ),
        "Bills" to listOf(
            "electricity", "water bill", "broadband", "internet bill", "tnb", "tenaga nasional", "mytnb", "sesb",
            "sarawak energy", "air selangor", "syabas", "ranhill", "indah water", "iwk", "unifi", "telekom",
            "maxis", "hotlink", "celcom", "xpax", "celcomdigi", "digi", "u mobile", "umobile", "yoodo", "redone",
            "tune talk", "xox", "time dotcom", "time fibre", "astro",
            "dbkl", "prudential", "great eastern", "aia", "allianz", "etiqa", "takaful", "zurich", "tokio marine",
            "manulife", "axa", "at t", "verizon", "t mobile", "vodafone", "comcast", "xfinity", "singtel",
            "starhub", "optus", "telstra",
            "postpaid", "prepaid", "insurance", "insurans", "elektrik", "majlis perbandaran",
            "majlis bandaraya", "majlis daerah",
        ),
        "Shopping" to listOf(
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
        ),
        "Entertainment" to listOf(
            "cinema", "cinemas", "movie theatre", "karaoke", "bowling", "escape room", "theme park",
            "gsc", "golden screen", "tgv", "mbo", "lfs", "dadi", "imax", "red box", "neway", "sunway lagoon",
            "legoland", "kidzania", "steam", "steampowered", "playstation", "nintendo", "xbox", "epic games",
            "riot games", "garena", "razer gold", "codashop", "unipin", "roblox", "ticketmaster", "ticket2u",
            "redtix", "eventbrite", "universal studios", "disneyland",
            "arcade", "snooker", "billiard", "billiards", "paintball", "go kart", "futsal", "badminton",
            "pickleball", "golf", "stadium", "museum", "zoo", "aquarium", "concert", "funfair", "timezone",
            "internet cafe", "cyber cafe", "esports", "swimming pool",
        ),
        "Health" to listOf(
            "clinic", "klinik", "poliklinik", "hospital", "pharmacy", "farmasi", "dental", "dentist", "pergigian",
            "optical", "gym", "fitness", "watsons", "guardian", "caring pharmacy", "big pharmacy", "alpro",
            "aa pharmacy", "health lane", "healthlane", "kpj", "pantai hospital", "gleneagles", "columbia asia",
            "prince court", "bp healthcare", "pathlab", "owndays", "fitness first", "celebrity fitness",
            "anytime fitness", "chi fitness", "jatomi", "cvs", "walgreens", "boots", "rite aid",
            "medical", "medical centre", "institut jantung", "perubatan", "kesihatan", "healthcare", "doctor", "doktor", "physio",
            "physiotherapy", "fisioterapi", "chiropractic", "optometry", "optometrist", "optik", "spectacles",
            "cermin mata", "gigi", "yoga", "pilates",
        ),
        "Education" to listOf(
            "school", "sekolah", "tuition", "university", "universiti", "college", "kolej", "udemy", "coursera",
            "kindergarten", "tadika", "tabika", "academy", "akademi", "institute", "institut", "bookstore",
            "book store", "books", "kedai buku", "stationery", "alat tulis", "yuran", "training", "learning",
            "tutor", "polytechnic", "politeknik",
        ),
        "Personal Care" to listOf(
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
        ),
        "Home" to listOf(
            "furniture", "perabot", "laundry", "laundrette", "laundromat", "dobi", "cleaning",
            "cleaning service", "plumber", "plumbing", "aircond", "air cond", "locksmith", "pest control",
            "renovation", "interior design", "rumah sewa", "sewa rumah",
        ),
        "Family" to listOf(
            "pet", "pets", "pet shop", "petshop", "pet store", "pet food", "pet clinic", "pet salon",
            "pet grooming", "veterinary", "vet", "klinik haiwan", "klinik veterinar", "taska",
            "childcare", "child care", "daycare", "baby", "kids", "kidz",
        ),
        "Gifts & Donations" to listOf(
            "florist", "flowers", "kedai bunga", "gift", "gifts", "gift shop", "hadiah", "donation",
            "derma", "sedekah", "infaq", "infak", "wakaf", "masjid", "surau", "gereja",
            "kuil", "charity", "yayasan",
        ),
        "Finance" to listOf(
            "zakat", "lhdn", "lembaga hasil", "hasil dalam negeri", "income tax", "cukai", "cukai pintu",
            "cukai tanah", "ptptn", "loan", "pinjaman", "hire purchase", "saman", "tabung haji", "asnb",
            "amanah saham", "kwsp", "perkeso", "socso", "stashaway", "wahed", "moomoo", "luno", "money changer",
            "remittance", "western union", "aeon credit", "bank charges", "service charge",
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
            "Touch 'n Go", "CARiNG Pharmacy", "CelcomDigi", "U Mobile", "Setel", "YouTube",
        ).associateBy { normalized(it) } + mapOf(
            "7 eleven" to "7E", "7eleven" to "7E", "seven eleven" to "7E", "mcdonalds" to "McDonald's", "dominos" to "Domino's",
            "nandos" to "Nando's", "zus" to "ZUS Coffee", "luckin" to "Luckin Coffee", "bakers cottage" to "Baker's Cottage",
            "grab food" to "GrabFood", "shopee food" to "ShopeeFood", "family mart" to "FamilyMart",
            "kk super mart" to "KK Mart", "lotuss" to "Lotus's", "mr d i y" to "MR.DIY", "ecoshop" to "Eco-Shop",
            "rapid kl" to "RapidKL", "7e" to "7E", "touch n go" to "Touch 'n Go", "touchngo" to "Touch 'n Go", "touch and go" to "Touch 'n Go",
            // Registered companies behind one brand only, each checked. QSR runs both KFC and Pizza Hut, so it isn't here.
            "gerbang alaf" to "McDonald's", "99 speed mart" to "99 Speedmart", "phd delivery" to "Pizza Hut", "dommal food" to "Domino's",
            "berjaya starbucks" to "Starbucks", "berjaya roasters" to "Kenny Rogers", "loob holding" to "Tealive", "bb coffee" to "Bask Bear",
            "zuspresso" to "ZUS Coffee", "kopitiam asia pacific" to "OldTown", "golden scoop" to "Baskin Robbins", "kk supermart superstore" to "KK Mart", "kk supermart" to "KK Mart",
            "ql maxincome" to "FamilyMart", "maxincome resources" to "FamilyMart", "tfp retail" to "Village Grocer", "trendcell" to "Jaya Grocer",
            "gch retail" to "Giant", "watson s personal care" to "Watsons", "watsons personal care" to "Watsons", "caring pharmacy retail management" to "CARiNG Pharmacy",
            "myteksi" to "Grab", "grabcar" to "Grab", "tng digital" to "Touch 'n Go", "setel ventures" to "Setel", "petronas dagangan" to "PETRONAS",
            "boustead petroleum" to "BHPetrol", "ikano handel" to "IKEA", "padini dot com" to "Padini", "senheng electric kl" to "Senheng", "senheng electric" to "Senheng",
            "shopee mobile" to "Shopee", "ecart services" to "Lazada", "delivery hero malaysia" to "foodpanda", "maxis broadband" to "Maxis",
            "telekom malaysia" to "Unifi", "tm technology services" to "Unifi", "measat broadcast network systems" to "Astro", "measat broadcast" to "Astro", "tenaga nasional" to "TNB", "apple com bill" to "Apple",
        )

    private val companySuffix =
        Regex("""(^|[\s,]+)(\(?(m|malaysia)\)?\s*)?\(?(sdn|bhd|berhad)\b.*$""", RegexOption.IGNORE_CASE)

    /** Which subcategory a word points to, within the category that [merchantRules] gives. By the category's key.
     *  Food has none: the user wants food to stay just Food. */
    private val detailRules: Map<String, List<Pair<String, List<String>>>> = mapOf(
        "transport" to listOf(
            "Fuel" to listOf("petrol", "fuel", "petronas", "shell", "petron", "caltex", "bhpetrol", "bhp", "esso", "chevron", "bp", "totalenergies", "setel", "buraqoil", "minyak", "stesen minyak", "petrol station", "chargev", "gentari", "jomcharge", "ev charging", "supercharger", "ron95", "ron 95", "ron97", "ron 97", "diesel"),
            "Parking" to listOf("parking", "parkir", "flexiparking", "jompark"),
            "Toll" to listOf("toll", "tol", "highway", "lebuhraya", "smarttag", "plus malaysia", "rfid"),
            "Ride-hailing" to listOf("grab", "grabcar", "grab car", "uber", "lyft", "bolt", "gojek", "indrive", "airasia ride", "taxi", "teksi"),
            "Public Transport" to listOf("rapidkl", "rapid kl", "rapid penang", "prasarana", "myrapid", "ktm", "ktmb", "mrt", "lrt", "monorail", "komuter", "ets", "bus", "bas", "ferry", "feri", "transit"),
            "Maintenance" to listOf("bengkel", "tyre", "tire", "car wash", "car spa", "car service", "spare parts", "auto parts", "auto service", "bateri kereta", "motor", "motors"),
            "Road Tax & Insurance" to listOf("jpj", "puspakom", "road tax", "car insurance", "motor insurance", "insurans kereta"),
            "Car Rental" to listOf("car rental", "kereta sewa", "sewa kereta", "hertz", "avis", "sixt", "europcar"),
        ),
        "bills" to listOf(
            "Electricity" to listOf("electricity", "tnb", "tenaga nasional", "mytnb", "sesb", "sarawak energy", "elektrik"),
            "Water" to listOf("water bill", "air selangor", "syabas", "ranhill", "indah water", "iwk"),
            "Internet" to listOf("broadband", "internet bill", "unifi", "telekom", "time dotcom", "time fibre"),
            "Phone" to listOf("maxis", "hotlink", "celcom", "xpax", "celcomdigi", "digi", "u mobile", "umobile", "yoodo", "redone", "tune talk", "xox", "postpaid", "prepaid"),
            "Insurance" to listOf("insurance", "insurans", "takaful", "prudential", "great eastern", "aia", "allianz", "etiqa", "zurich", "tokio marine", "manulife", "axa"),
        ),
        "shopping" to listOf(
            "Electronics" to listOf("electronics", "elektronik", "electrical", "computer", "komputer", "laptop", "mobile phone", "handphone", "iphone", "ipad", "arduino", "gadget", "gadgets", "camera", "charger", "earphone", "earbuds", "headphone", "powerbank", "power bank", "keyboard", "senheng", "harvey norman", "machines", "best denki"),
            "Clothes & Accessories" to listOf("uniqlo", "padini", "cotton on", "h m", "zara", "brands outlet", "vincci", "charles keith", "charles and keith", "bata", "skechers", "fashion", "clothing", "boutique", "butik", "pakaian", "tudung", "hijab", "baju", "shirt", "t shirt", "seluar", "pants", "dress", "jacket", "shoes", "shoe", "kasut", "handbag", "jewellery", "jewelry"),
            "Online Shopping" to listOf("shopee", "lazada", "tiktok shop", "temu", "shein", "amazon", "aliexpress", "taobao", "zalora"),
            "Postage & Courier" to listOf("pos laju", "poslaju", "ninja van", "courier", "postage"),
        ),
        "subscriptions" to listOf(
            "Streaming & Music" to listOf("netflix", "spotify", "youtube premium", "youtube music", "disney", "disney plus", "hotstar", "viu", "iqiyi", "wetv", "hbo", "hbo go", "prime video", "crunchyroll", "dazn", "tidal", "deezer", "joox", "astro go", "sooka", "unifi tv", "apple music", "apple tv"),
            "Apps & Cloud" to listOf("openai", "chatgpt", "icloud", "google one", "google storage", "adobe", "microsoft 365", "office 365", "canva", "notion", "dropbox", "github", "figma", "grammarly", "anthropic", "claude ai", "midjourney", "perplexity", "1password", "evernote"),
        ),
        "home" to listOf(
            "Cleaning & Laundry" to listOf("laundry", "laundrette", "laundromat", "dobi", "cleaning", "cleaning service"),
            "Repairs & Tools" to listOf("plumber", "plumbing", "aircond", "air cond", "locksmith", "pest control", "renovation"),
            "Furniture & Household" to listOf("furniture", "perabot"),
            "Rent" to listOf("rumah sewa", "sewa rumah"),
        ),
        "family" to listOf(
            "Pets" to listOf("pet", "pets", "pet shop", "petshop", "pet store", "pet food", "pet clinic", "pet salon", "pet grooming", "veterinary", "vet", "klinik haiwan", "klinik veterinar"),
            "Children" to listOf("taska", "childcare", "child care", "daycare", "baby", "kids", "kidz"),
        ),
        "finance" to listOf(
            "Zakat" to listOf("zakat"),
            "Tax" to listOf("lhdn", "lembaga hasil", "hasil dalam negeri", "income tax", "cukai", "cukai pintu", "cukai tanah"),
            "Loan" to listOf("ptptn", "loan", "pinjaman", "hire purchase"),
            "Investment" to listOf("asnb", "amanah saham", "tabung haji", "stashaway", "wahed", "moomoo", "luno"),
            "Fees & Fines" to listOf("saman", "bank charges", "service charge"),
        ),
        "health" to listOf(
            "Active sport, fitness" to listOf("gym", "fitness", "fitness first", "celebrity fitness", "anytime fitness", "chi fitness", "jatomi", "yoga", "pilates"),
        ),
        "entertainment" to listOf(
            "Movies, TV" to listOf("cinema", "cinemas", "movie theatre", "gsc", "golden screen", "tgv", "mbo", "lfs", "dadi", "imax"),
            "Hobbies, games" to listOf("steam", "steampowered", "playstation", "nintendo", "xbox", "epic games", "riot games", "garena", "razer gold", "codashop", "unipin", "roblox", "arcade", "timezone", "esports", "cyber cafe", "internet cafe"),
            "Active sport, fitness" to listOf("futsal", "badminton", "pickleball", "golf", "bowling", "swimming pool", "snooker", "billiard", "billiards"),
            "Culture, sport events" to listOf("concert", "museum", "stadium", "ticketmaster", "ticket2u", "redtix", "eventbrite", "zoo", "aquarium"),
        ),
        "education" to listOf(
            "Stationery" to listOf("stationery", "alat tulis"),
        ),
    )

    /** The subcategory a shop or an item points to. The longest word wins, as above. */
    fun detailName(text: String?, category: String): String? {
        val key = categoryKey(category)
        val rules = detailRules[key].orEmpty() + everydayDetails[key].orEmpty()
        val phrase = " ${normalized(text ?: return null)} "
        var best: Pair<String, Int>? = null
        for ((detail, keywords) in rules) for (keyword in keywords) {
            if (keyword.length > (best?.second ?: 0) && " $keyword " in phrase) best = detail to keyword.length
        }
        best?.let { return it.first }
        return chain(text)?.takeIf { normalized(it) != normalized(text) }?.let { detailName(it, category) }
    }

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
    fun chain(merchant: String): String? = brand(merchant)?.first

    /** The same, with what stands behind it as it was written. */
    fun brand(merchant: String): Pair<String, String>? {
        val words = word.findAll(merchant).toList()
        return (minOf(5, words.size) downTo 1).firstNotNullOfOrNull { count ->
            brands[normalized(words.take(count).joinToString(" ") { it.value })]?.let { it to merchant.substring(words[count - 1].range.last + 1) }
        }
    }
    private val word = Regex("""[^\s\p{Z}\p{P}+]+""")

    /** Default category for a merchant, or null when no keyword applies. Uses the full name, not the short one. */
    fun categoryName(merchant: String?): String? {
        val words = normalized(merchant ?: return null).split(" ").filter { it.isNotEmpty() }
        var best: Pair<String, Int>? = null
        var length = 0
        for (start in words.indices) for (end in start until minOf(start + longest, words.size)) {
            val phrase = words.subList(start, end + 1).joinToString(" ")
            // Tea when it stands alone, otherwise mostly a surname.
            if (phrase == "teh" && words.size > 1) continue
            val found = index[phrase] ?: singular(phrase) ?: continue
            // The longest wins, then the earlier rule.
            if (phrase.length > length || phrase.length == length && found.second < best!!.second) { best = found; length = phrase.length }
        }
        best?.let { return it.first }
        // The company behind a chain: "GERBANG ALAF …" is McDonald's.
        return chain(merchant)?.takeIf { normalized(it) != normalized(merchant) }?.let(::categoryName)
    }

    /** Every word of [merchantRules] and [EverydayWords] with its category and the number of its rule, because it is asked at each key while typing. */
    private val index: Map<String, Pair<String, Int>> by lazy {
        HashMap<String, Pair<String, Int>>().apply {
            (merchantRules + EverydayWords.rules.map { it.category to it.words }).forEachIndexed { number, (category, keywords) ->
                for (keyword in keywords) if (keyword !in this) put(keyword, category to number)
            }
        }
    }
    private val longest by lazy { index.keys.maxOf { it.split(" ").size } }
    private val everydayDetails by lazy { EverydayWords.rules.filter { it.detail != null }.groupBy({ categoryKey(it.category) }, { it.detail!! to it.words }) }

    /** "burgers" is a burger. Only for food and everyday things: a shop's name has one spelling. */
    private fun singular(phrase: String): Pair<String, Int>? =
        if (phrase.length > 4 && phrase.endsWith("s")) index[phrase.dropLast(1)]?.takeIf { it.first == "Food" || it.second >= merchantRules.size } else null

    /** What the words of a payment say, and which of its texts said so. What was bought says more than a marketplace does, and
     *  food is food at a petrol station too, but not in "ride to KFC". */
    fun category(merchant: String?, note: String?): Pair<String?, List<String?>> {
        val shop = categoryName(merchant)
        val item = categoryName(note)
        val isTrip = normalized(note.orEmpty()).split(" ").any { it in setOf("to", "from", "ke", "dari", "balik") }
        val eaten = item == "Food" && (shop == "Transport" || shop == "Entertainment") && !isTrip
        val name = if (shop == null || shop == "Shopping" || eaten) item ?: shop else shop
        return name to listOf(note.takeIf { name == item }, merchant.takeIf { name == shop })
    }

    fun isOther(category: Category?) = category == null || categoryKey(category.name) == categoryKey(other)

    // MARK: Questions for the on-device model

    /** What it may choose from for a payment: not Other, which is no answer, and not money in. */
    fun spendingChoices(categories: List<Category>) = ordered(categories).filter { suggestedSymbol(it.name) !in setOf("ellipsis.circle", "arrow.down.circle") }

    /** "Personal Care (Haircut, Skincare)": a name alone says too little. */
    fun meaning(category: Category) = category.name + category.choices.let { all -> if (all.isEmpty()) "" else all.joinToString(prefix = " (", postfix = ")") { it.name } }

    private val emptyWords = setOf(
        "studio", "house", "centre", "center", "enterprise", "ent", "resources", "trading", "holdings", "services", "global",
        "group", "shop", "store", "kedai", "company", "sdn", "bhd", "malaysia",
    )

    /** The word the model went by has to be in the name and has to say something, or its answer is a guess. */
    fun isClue(clue: String, merchant: String): Boolean {
        val words = normalized(clue).split(" ")
        return words.any { it.length > 1 && it !in emptyWords } && " ${words.joinToString(" ")} " in " ${normalized(merchant)} "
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
        "heart" to listOf("health", "healthy", "wellness", "medical", "pharmacy", "fitness", "kesihatan"),
        "scissors" to listOf("personal", "beauty", "grooming", "hair", "salon", "skincare", "spa"),
        "cart" to listOf("groceries", "grocery", "supermarket"),
        "fork.knife" to listOf("food", "drink", "drinks", "dining", "restaurant", "coffee", "makan", "minuman"),
        "airplane" to listOf("travel", "flight", "flights", "holiday", "vacation"),
        "car" to listOf("transport", "fuel", "petrol", "parking", "toll", "commute"),
        "arrow.triangle.2.circlepath" to listOf("subscription", "subscriptions", "langganan"),
        "doc.text" to listOf("bill", "bills", "utilities", "electricity", "water", "bil"),
        "bag" to listOf("shopping", "clothes", "clothing", "fashion"),
        "figure.stand" to listOf("life entertainment", "life and entertainment"),
        "film" to listOf("entertainment", "cinema", "movies", "games"),
        "house" to listOf("home", "housing", "rent", "mortgage", "sewa"),
        "gift" to listOf("gift", "gifts", "donation", "charity", "hadiah"),
        "graduationcap" to listOf("education", "school", "tuition", "books"),
        "figure.and.child.holdinghands" to listOf("family", "keluarga", "parents", "baby"),
        "banknote" to listOf("finance", "financial", "tax", "insurance", "investment", "investments", "savings", "zakat"),
    )
    val symbols = iconRules.map { it.first }

    /**
     * Icons of subcategories. The first rule with a word of the name wins, so the longer ones stand first. Main categories don't
     * use them: their icons stay as they are.
     */
    private val detailIcons = listOf(
        "person.2" to listOf("lent", "borrowed", "hutang"),
        "car.side.rear.and.collision.and.car.side.front" to listOf("car insurance", "motor insurance"),
        "lock.shield" to listOf("home insurance", "house insurance"),
        "licenseplate" to listOf("road tax", "roadtax", "cukai jalan"),
        "umbrella" to listOf("insurance", "takaful"),
        "car.badge.gearshape" to listOf("car maintenance", "car service", "car repair", "car repairs", "workshop", "tyres", "bengkel"),
        "creditcard" to listOf("car loan", "credit card"),
        "car.2" to listOf("car rental"),
        "takeoutbag.and.cup.and.straw" to listOf("fast food", "takeaway", "take away", "tapau"),
        "fork.knife.circle" to listOf("restaurant", "restaurants", "dining", "restoran"),
        "cup.and.saucer" to listOf("coffee", "cafe", "kopi", "tea", "drinks", "minuman"),
        "popcorn" to listOf("snack", "snacks", "dessert", "desserts", "kuih"),
        "moped" to listOf("delivery", "penghantaran"),
        "fuelpump" to listOf("fuel", "petrol", "diesel", "minyak"),
        "parkingsign.circle" to listOf("parking", "parkir"),
        "road.lanes" to listOf("toll", "tolls", "tol"),
        "figure.wave" to listOf("ride hailing", "taxi", "teksi", "grab"),
        "train.side.front.car" to listOf("train", "trains", "ets", "ktm"),
        "bus" to listOf("public transport", "bus", "bas", "lrt", "mrt"),
        "tshirt" to listOf("clothes", "clothing", "shoes", "fashion", "pakaian", "baju"),
        "laptopcomputer" to listOf("electronics", "gadgets", "computer", "freelance", "invoices"),
        "watch.analog" to listOf("accessories", "jewellery", "jewelry", "watches"),
        "shippingbox" to listOf("online shopping", "parcel", "parcels"),
        "envelope" to listOf("postage", "courier", "mail", "pos"),
        "bolt" to listOf("electricity", "electric", "elektrik", "tnb"),
        "drop" to listOf("water"),
        "iphone" to listOf("phone", "mobile", "prepaid", "postpaid", "telefon"),
        "flame" to listOf("gas"),
        "key" to listOf("rent", "sewa"),
        "building.columns" to listOf("mortgage", "fees", "fee", "yuran"),
        "sofa" to listOf("furniture", "perabot"),
        "washer" to listOf("laundry", "dobi"),
        "bubbles.and.sparkles" to listOf("home services", "cleaning", "cleaner", "maid"),
        "leaf" to listOf("garden", "gardening", "household", "plants"),
        "hammer" to listOf("tools", "hardware"),
        "wrench.and.screwdriver" to listOf("repairs", "repair", "maintenance", "renovation"),
        "tv" to listOf("streaming", "tv", "television"),
        "square.grid.2x2" to listOf("apps", "app", "software"),
        "cloud" to listOf("cloud"),
        "person.text.rectangle" to listOf("membership", "memberships"),
        "book" to listOf("books", "book", "buku"),
        "headphones" to listOf("music", "audio", "podcasts"),
        "heart" to listOf("health care", "weddings", "wedding", "kahwin"),
        "scissors" to listOf("wellness beauty"),
        "stethoscope" to listOf("clinic", "doctor", "hospital", "medical", "klinik"),
        "pills" to listOf("pharmacy", "medicine", "farmasi", "ubat"),
        "mouth" to listOf("dental", "dentist", "gigi"),
        "eyeglasses" to listOf("eye", "optical", "glasses"),
        "dumbbell" to listOf("fitness", "gym"),
        "comb" to listOf("haircut", "hair", "barber", "rambut"),
        "face.smiling" to listOf("skincare", "facial"),
        "paintbrush.pointed" to listOf("cosmetics", "makeup"),
        "camera.macro" to listOf("spa", "massage", "urut"),
        "shower" to listOf("toiletries"),
        "movieclapper" to listOf("movies", "movie", "cinema", "wayang"),
        "gamecontroller" to listOf("games", "game", "gaming"),
        "party.popper" to listOf("celebrations", "celebration", "party", "birthday", "birthdays", "kenduri", "life events"),
        "ticket" to listOf("events", "event", "concerts", "tickets"),
        "soccerball" to listOf("sports", "sport", "sukan"),
        "paintpalette" to listOf("hobbies", "hobby"),
        "wineglass" to listOf("alcohol", "tobacco", "cigarettes"),
        "dice" to listOf("lottery", "gambling"),
        "airplane.departure" to listOf("flights", "flight"),
        "airplane" to listOf("holiday", "holidays", "vacation"),
        "bed.double" to listOf("hotels", "hotel", "accommodation"),
        "map" to listOf("activities", "tours", "sightseeing"),
        "suitcase.rolling" to listOf("business trips", "business trip", "outstation"),
        "briefcase" to listOf("business", "perniagaan"),
        "play.rectangle" to listOf("courses", "course", "classes", "kursus"),
        "pencil.and.ruler" to listOf("stationery", "alat tulis"),
        "figure.2" to listOf("parents", "ibu bapa"),
        "stroller" to listOf("child support", "baby", "nafkah"),
        "figure.child" to listOf("children", "child", "kids", "anak"),
        "pawprint" to listOf("pets", "pet", "cat", "dog", "kucing"),
        "gift" to listOf("charity gifts"),
        "giftcard" to listOf("gifts", "gift", "hadiah"),
        "hands.and.sparkles" to listOf("charity", "donation", "donations", "sedekah", "grants", "aid", "bantuan"),
        "signature" to listOf("loan", "loans", "pinjaman"),
        "chart.line.uptrend.xyaxis" to listOf("investment", "investments", "stocks", "pelaburan"),
        "doc.text" to listOf("tax refund"),
        "moon.stars" to listOf("zakat", "fitrah"),
        "percent" to listOf("tax", "interest", "cukai"),
        "exclamationmark.triangle" to listOf("fines", "fine", "summons", "saman"),
        "bubble.left.and.bubble.right" to listOf("advice", "advisory", "legal", "lawyer", "consultation"),
        "banknote" to listOf("salary", "wages", "gaji"),
        "star" to listOf("bonus"),
        "chart.pie" to listOf("dividends", "dividend"),
        "wallet.bifold" to listOf("allowance", "elaun"),
        "storefront" to listOf("sale", "sales", "jualan"),
        "house" to listOf("rental"),
        "arrow.uturn.backward" to listOf("cashback", "vouchers", "voucher"),
        "trophy" to listOf("winnings", "prize", "prizes"),
    )

    /** Every icon a subcategory can have. */
    val detailSymbols = (detailIcons.map { it.first } + symbols).distinct()

    /** Null: nothing fits the name, so it looks like its category. */
    fun detailSymbol(name: String): String? {
        val key = " ${normalized(name)} "
        return detailIcons.find { (_, words) -> words.any { " $it " in key } }?.first ?: suggestedSymbol(name).takeIf { it != "tag" }
    }

    /** The one for money in. */
    fun isIncome(category: Category) = suggestedSymbol(category.name) == "arrow.down.circle"

    /** For a category whose colour nobody chose. Every one is also offered in the form. */
    private val colors = mapOf(
        "ellipsis.circle" to 0x94A3B8, "wifi" to 0x60A5FA, "arrow.uturn.backward" to 0x94A3B8, "arrow.up.right.circle" to 0xFDBA74,
        "arrow.down.circle" to 0x34D399, "heart.circle" to 0xFB7185, "heart" to 0xFB7185, "scissors" to 0xE879F9,
        "cart" to 0x4ADE80, "fork.knife" to 0xFF7938, "airplane" to 0x22D3EE, "car" to 0x60A5FA,
        "arrow.triangle.2.circlepath" to 0xA78BFA, "doc.text" to 0xFACC15, "bag" to 0xF472B6, "film" to 0x818CF8, "figure.stand" to 0xA3E635,
        "house" to 0x2DD4BF, "gift" to 0xF87171, "graduationcap" to 0xA3E635, "figure.and.child.holdinghands" to 0xFDBA74,
        "banknote" to 0x94A3B8,
    )
    fun suggestedColor(name: String): Int = colors[suggestedSymbol(name)] ?: Category.defaultColor

    /** As offered when choosing one: Trekk's own order, then the user's by name, then money in and Other. For [income], the ones for money in come first. */
    fun ordered(categories: List<Category>, income: Boolean = false): List<Category> {
        val ranks = starters.keys.withIndex().associate { categoryKey(it.value) to it.index }
        return categories.sortedWith(compareBy<Category> {
            val key = categoryKey(it.name)
            if (key == categoryKey(other)) 300 else if (suggestedSymbol(it.name) == "arrow.down.circle") (if (income) -1 else 200) else ranks[key] ?: 100
        }.thenBy { it.name.lowercase() })
    }
    fun suggestedSymbol(name: String): String {
        val key = normalized(name)
        val words = key.split(" ").toSet()
        return iconRules.firstOrNull { rule -> rule.second.any { it == key || it in words } }?.first ?: "tag"
    }

    /** Names that mean the same category, so phones agree on what is a duplicate. */
    fun categoryKey(name: String): String = when (val key = normalized(name)) {
        "health and beauty", "health beauty", "wellness and beauty", "wellness beauty" -> "health"
        "food and drink", "food and drinks", "food drink", "food drinks" -> "food"
        "education development", "education and development" -> "education"
        "life and entertainment" -> "life entertainment"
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
