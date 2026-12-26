import Foundation

/// Reads a typed sentence such as "lunch 15 at mamak" or "transfer 50 to tng". English and everyday Malay, on the
/// phone, no model. Suggestions only: whatever it isn't sure of stays nil and the user fills it in.
/// Ported to Kotlin (QuickEntry.kt); change both.
enum QuickEntry {
    /// `suggest`: the category for a merchant, from the user's history and `CategoryRules`.
    static func read(_ sentence: String, now: Date, accounts: [Account], categories: [Category],
                     suggest: (String) -> UUID? = { _ in nil }) -> TransactionDraft {
        var draft = TransactionDraft()
        var text = " " + sentence.replacingOccurrences(of: "@", with: " at ") + " "
        draft.occurredAt = date(&text, now: now)
        // Before the amount, or "8 am" would be one.
        let time = time(&text)
        _ = take(#"\bpukul \d{1,2}(?:[:.]\d{2})?\b(?: (?:pagi|petang|malam))?"#, &text) { _ in true }
        draft.amountSen = amount(&text)
        if draft.occurredAt == nil { draft.occurredAt = weekday(&text, now: now) }
        if let time {
            draft.occurredAt = Ledger.calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: draft.occurredAt ?? now)
        }
        _ = take(#"\b(?:top[ -]up|tambah nilai)\b"#, &text, with: " topup ") { _ in true }

        var words = text.split(whereSeparator: \.isWhitespace).map { String($0).trimmingCharacters(in: edges) }.filter { !$0.isEmpty }
        func has(_ list: Set<String>) -> Bool { words.contains { list.contains(plain($0)) } }
        func drop(_ list: Set<String>) { words.removeAll { list.contains(plain($0)) } }

        let paying = has(["paid", "pay", "bayar", "beli", "bought", "buy", "spent"])
        if has(["refund", "refunded"]) { draft.type = .refund } else if !paying && has(incomeWords) { draft.type = .income }
        let moving = draft.type == nil && !paying && has(moveWords), reloading = draft.type == nil && !paying && has(reloadWords)
        drop(moveWords.union(["refund", "refunded", "received", "receive", "terima", "dapat"]))

        if moving || reloading {
            var to = account(after: toward, &words, accounts), from = account(after: source, &words, accounts)
            if to != nil && from == nil { from = onlyAccount(&words, accounts) } else if to == nil { to = onlyAccount(&words, accounts) }
            // "transfer 50 to ali" pays somebody else, so whether it is a transfer is left to the user.
            if to != nil || (moving && !has(toward)) { draft.type = .transfer }
            draft.accountID = from == to ? nil : from
            draft.destinationAccountID = to
            if draft.type == .transfer { drop(reloadWords) }
        } else {
            draft.accountID = account(after: draft.type == nil ? source : source.union(toward), &words, accounts)
            if draft.accountID == nil { draft.accountID = onlyAccount(&words, accounts) }
        }

        let at = words.firstIndex { place.contains(plain($0)) || origin.contains(plain($0)) || toward.contains(plain($0)) }
        let before = trimmed(Array(words[..<(at ?? words.endIndex)]))
        var after = at.map { Array(words[($0 + 1)...]) } ?? []
        var reason: [String] = []
        if let split = after.firstIndex(where: { ["for", "untuk"].contains(plain($0)) }) {
            reason = trimmed(Array(after[split...]))
            after = Array(after[..<split])
        }
        after = trimmed(after)
        var merchant: [String] = [], note = before
        if draft.type == .transfer {
            note = before + after
        } else if after.isEmpty {
            if !before.allSatisfy(isPlain) { merchant = before; note = [] }
        } else if let at, !before.isEmpty, CategoryRules.chain(before.joined(separator: " ")) != nil
                    || (toward.contains(plain(words[at])) && !before.allSatisfy(isPlain)) {
            merchant = before  // "grab to klcc"
            note = [words[at]] + after
        } else {
            merchant = after
        }
        draft.merchant = merchant.isEmpty ? nil : shopName(merchant.joined(separator: " "))
        let said = (note + reason).joined(separator: " ")
        draft.note = said.isEmpty ? nil : capitalized(said)
        if draft.type != .transfer {
            let other = CategoryRules.categoryKey(CategoryRules.other)
            let usual = draft.merchant.flatMap(suggest)
            // What the user said it was ("dinner") tells more than a guess from the shop's name.
            draft.categoryID = category(for: said, income: draft.type == .income, categories)
                ?? (categories.contains { $0.id == usual && CategoryRules.categoryKey($0.name) == other } ? nil : usual)
                ?? category(for: draft.merchant ?? "", income: draft.type == .income, categories) ?? usual
        }
        return draft
    }

    /// Keeps a form field in step with the sentence while it is typed. A value the user changed by hand stays until the
    /// sentence says something new; one the sentence no longer says goes back to `empty`.
    static func follow<T: Equatable>(_ now: T, new: T?, old: T?, empty: T) -> T {
        if new == old { return now }
        return new ?? (now == old ? empty : now)
    }

    // MARK: Words

    private static let toward: Set = ["to", "ke", "kepada", "into", "masuk"]
    private static let source: Set = ["from", "dari", "with", "using", "guna", "pakai", "via"]
    private static let place: Set = ["at", "di", "dekat", "dkt", "kat"]
    private static let origin: Set = ["from", "dari", "daripada"]
    private static let moveWords: Set = ["transfer", "transferred", "trf", "pindah", "pindahkan"]
    private static let reloadWords: Set = ["topup", "reload"]
    private static let incomeWords: Set = ["gaji", "salary", "bonus", "elaun", "allowance", "dividend", "dividen", "cashback", "income", "received", "receive", "terima", "dapat"]
    /// Dropped at either end of a name or note.
    private static let fillers: Set = ["on", "for", "untuk", "the", "a", "an", "and", "with", "by", "to", "ke", "into", "from", "dari", "at", "di", "kat", "using",
                                       "guna", "pakai", "via", "my", "i", "rm", "paid", "pay", "bayar", "beli", "bought", "buy", "spent"]
    private static let edges = CharacterSet(charactersIn: ".,;:!?\"()-")

    /// Everyday words for what was bought, not names of shops.
    private static let things: [(category: String, words: Set<String>)] = [
        ("Food", ["breakfast", "lunch", "dinner", "supper", "brunch", "snack", "snacks", "sarapan", "makan", "makanan", "minum", "minuman", "tengahari", "food",
                  "drink", "drinks", "coffee", "kopi", "teh", "tea", "tarik", "nasi", "lemak", "goreng", "mee", "roti", "canai", "ayam", "kuih", "ais"]),
        ("Groceries", ["groceries", "grocery", "sayur", "telur", "beras", "dapur"]),
        ("Transport", ["petrol", "minyak", "fuel", "parking", "parkir", "toll", "tol", "taxi", "teksi", "bus", "bas", "train", "tren", "lrt", "mrt"]),
        ("Home", ["rent", "sewa", "furniture", "perabot", "laundry", "dobi"]),
        ("Bills", ["bill", "bills", "bil", "electricity", "elektrik", "letrik", "water", "internet", "wifi", "rent", "sewa", "topup", "reload", "prepaid"]),
        ("Shopping", ["clothes", "shirt", "baju", "seluar", "shoes", "kasut", "tudung", "bag", "beg"]),
        ("Entertainment", ["movie", "movies", "wayang", "game", "games"]),
        ("Health", ["medicine", "ubat", "doctor", "doktor", "dentist"]),
        ("Personal Care", ["haircut", "rambut", "salon", "barber", "spa", "massage", "urut", "skincare", "makeup"]),
        ("Gifts & Donations", ["gift", "gifts", "hadiah", "donation", "derma", "sedekah"]),
        ("Travel", ["hotel", "flight", "flights"]),
        ("Education", ["book", "books", "buku", "tuition", "yuran"]),
    ]

    private static func plain(_ word: String) -> String { CategoryRules.normalizedName(word) }

    private static func isPlain(_ word: String) -> Bool {
        let word = plain(word)
        return word.allSatisfy(\.isNumber) || ["pagi", "petang", "malam", "duit"].contains(word) || incomeWords.contains(word) || things.contains { $0.words.contains(word) }
    }

    private static func trimmed(_ words: [String]) -> [String] {
        let start = words.drop { fillers.contains(plain($0)) }
        return Array(start.reversed().drop { fillers.contains(plain($0)) }.reversed())
    }

    private static func capitalized(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }

    /// "kfc" → "KFC", "mamak" → "Mamak". A branch the user typed stays.
    private static func shopName(_ name: String) -> String {
        guard let chain = CategoryRules.chain(name), plain(chain) == plain(name) else { return capitalized(name) }
        return chain
    }

    /// The user's own category said by name, then everyday words, then the shop list.
    private static func category(for text: String, income: Bool, _ categories: [Category]) -> UUID? {
        guard !text.isEmpty else { return nil }
        func named(_ name: String) -> UUID? {
            categories.filter { CategoryRules.categoryKey($0.name) == CategoryRules.categoryKey(name) }.min { CategoryRules.prefers($0, over: $1) }?.id
        }
        let phrase = " \(plain(text)) "
        if let own = categories.filter({ phrase.contains(" \(plain($0.name)) ") }).max(by: { $0.name.count < $1.name.count }) { return own.id }
        if income { return named("Salary") ?? named("Income") ?? named("Gaji") }
        let words = Set(phrase.split(separator: " ").map(String.init))
        // The first one the user has: rent goes to Bills when there is no Home.
        for thing in things where !thing.words.isDisjoint(with: words) { if let id = named(thing.category) { return id } }
        return CategoryRules.categoryName(forMerchant: text).flatMap(named)
    }

    // MARK: Accounts

    private static let banks: [Provider: [String]] = [
        .maybank: ["maybank", "maybank2u", "mae", "mbb"], .gxbank: ["gxbank", "gx bank", "gx"], .ryt: ["ryt bank", "rytbank", "ryt"],
        .tng: ["touch n go", "touchngo", "tng ewallet", "tng"], .bankIslam: ["bank islam", "bankislam", "bimb"],
        .aeon: ["aeon bank"], .cash: ["cash", "tunai"], .creditCard: ["credit card", "kad kredit"],
    ]

    /// Where the longest account or bank name is said, and which account it is. Nil when it could be several.
    private static func findAccount(_ words: [String], _ accounts: [Account], at start: Int? = nil) -> (range: Range<Int>, id: UUID?)? {
        // PayLater accounts only change through Bills & Debt.
        let accounts = accounts.filter { $0.provider != .paylater }
        for length in stride(from: min(6, words.count), to: 0, by: -1) {
            for from in 0...(words.count - length) where start == nil || start == from {
                let phrase = plain(words[from..<(from + length)].joined(separator: " "))
                // An account called "Grab" in "grab 12.50" is the shop, unless "with" or "from" comes before it.
                let named = start == nil && CategoryRules.chain(phrase) != nil ? [] : accounts.filter { plain($0.name) == phrase }
                let found = named.isEmpty ? accounts.filter { banks[$0.provider]?.contains(phrase) == true } : named
                if !found.isEmpty { return (from..<(from + length), found.count == 1 ? found[0].id : nil) }
            }
        }
        return nil
    }

    /// The account right after one of these words ("to tng"), taken out of the sentence with the word.
    private static func account(after list: Set<String>, _ words: inout [String], _ accounts: [Account]) -> UUID? {
        for i in words.indices where list.contains(plain(words[i])) {
            if let found = findAccount(words, accounts, at: i + 1), let id = found.id {
                words.removeSubrange(i..<found.range.upperBound)
                return id
            }
        }
        return nil
    }

    /// The one account in the sentence. Two of them say nothing about which is meant, and "paid 50 to maybank" isn't from there.
    private static func onlyAccount(_ words: inout [String], _ accounts: [Account]) -> UUID? {
        guard let found = findAccount(words, accounts), let id = found.id,
              found.range.lowerBound == 0 || !toward.contains(plain(words[found.range.lowerBound - 1])) else { return nil }
        var rest = words
        rest.removeSubrange(found.range)
        if let second = findAccount(rest, accounts), second.id != id { return nil }
        words = rest
        return id
    }

    // MARK: Amount and date

    /// One number, or the only one marked RM. Two numbers could be a price and a quantity, so neither is taken.
    /// Numbers inside a word, "10%", "2x" and "1,2" aren't amounts, and neither are those in "7 eleven" and "99 speedmart".
    private static func amount(_ text: inout String) -> Int? {
        let pattern = #"(?<![\w.,/:-])(?!7 eleven|99 speed ?mart)(rm\s*)?(\d+(?:,\d{3})*(?:\.\d{1,2})?)(?:\s*(rm|ringgit|sen|cents?)\b)?(?![\w%/:]|[.,-]\w)"#
        var found: [[String]] = []
        var all = text
        while let groups = take(pattern, &all, { $0 }) { found.append(groups) }
        let marked = found.filter { !$0[1].isEmpty || !$0[3].isEmpty }
        guard let one = marked.count == 1 ? marked[0] : marked.isEmpty && found.count == 1 ? found[0] : nil else { return nil }
        let isSen = one[1].isEmpty && ["sen", "cent", "cents"].contains(one[3].lowercased())
        guard case .success(let sen) = Money.parse(isSen ? "0.\(one[2].count == 1 ? "0" : "")\(one[2])" : one[2]) else { return nil }
        _ = take(pattern, &text) { $0 == one ? true : nil }
        return sen
    }

    /// A day, at the present time of day.
    private static func date(_ text: inout String, now: Date) -> Date? {
        func days(_ n: Int) -> Date? { Ledger.calendar.date(byAdding: .day, value: n, to: now) }
        if let n = take(#"\b(\d{1,2}) (?:days? ago|hari (?:lepas|lalu))\b"#, &text, { Int($0[1]) }) { return days(-n) }
        if take(#"\b(?:(?:malam )?semalam|smlm|malam tadi|last night|yesterday|ytd)\b"#, &text, { _ in true }) != nil { return days(-1) }
        if take(#"\b(?:today|hari ini|harini|tadi)\b"#, &text, { _ in true }) != nil { return now }
        if take(#"\b(?:tomorrow|esok)\b"#, &text, { _ in true }) != nil { return days(1) }
        if let day = take(#"(?<![\w/.])(?:on )?(\d{1,2})/(\d{1,2})(?:/(\d{4}|\d{2}))?(?![\w/])"#, &text, {
            day(Int($0[1]), Int($0[2]), Int($0[3]), now: now)
        }) { return day }
        let names = "jan(?:uary|uari)?|feb(?:ruary|ruari)?|mar(?:ch)?|mac|apr(?:il)?|may|mei|june?|jun|july?|julai|aug(?:ust)?|ogos|sept?(?:ember)?|oct(?:ober)?|okt(?:ober)?|nov(?:ember)?|dec(?:ember)?|dis(?:ember)?"
        return take(#"(?<![\w.,/])(?<!rm )(?:on )?(\d{1,2})(?:st|nd|rd|th|hb)? ("# + names + #")(?: (20[23]\d))?\b"#, &text) {
            day(Int($0[1]), months[String($0[2].lowercased().prefix(3))], Int($0[3]), now: now)
        }
    }

    private static let months = ["jan": 1, "feb": 2, "mar": 3, "mac": 3, "apr": 4, "may": 5, "mei": 5, "jun": 6, "jul": 7, "aug": 8, "ogo": 8,
                                 "sep": 9, "oct": 10, "okt": 10, "nov": 11, "dec": 12, "dis": 12]

    /// Without a year, the one nearest to today: "28/12" typed in January was last month.
    private static func day(_ day: Int?, _ month: Int?, _ year: Int?, now: Date) -> Date? {
        let calendar = Ledger.calendar, this = calendar.component(.year, from: now)
        let time = calendar.dateComponents([.hour, .minute, .second], from: now)
        let years = year.map { [$0 < 100 ? $0 + 2000 : $0] } ?? [this - 1, this, this + 1]
        return years.compactMap { year -> Date? in
            let parts = DateComponents(calendar: calendar, timeZone: Ledger.timeZone, year: year, month: month, day: day, hour: time.hour, minute: time.minute, second: time.second)
            return parts.isValidDate ? parts.date : nil
        }.min { abs($0.timeIntervalSince(now)) < abs($1.timeIntervalSince(now)) }
    }

    /// "last friday", "hari isnin", or a day at the end of the sentence. The latest one that has been.
    private static func weekday(_ text: inout String, now: Date) -> Date? {
        let names = ["monday", "isnin", "tuesday", "selasa", "wednesday", "rabu", "thursday", "khamis", "friday", "jumaat", "saturday", "sabtu", "sunday", "ahad"]
        let list = names.joined(separator: "|")
        guard let groups = take(#"\b(on |last |hari )(\#(list))\b(?: (?:lepas|lalu))?"#, &text, { $0 }) ?? take(#"\b()(\#(list))(?: (?:lepas|lalu))?\s*$"#, &text, { $0 }),
              let index = names.firstIndex(of: groups[2].lowercased()) else { return nil }
        let today = (Ledger.calendar.component(.weekday, from: now) + 5) % 7
        let back = (today - index / 2 + 7) % 7
        return Ledger.calendar.date(byAdding: .day, value: -(back == 0 && groups[1].lowercased() == "last " ? 7 : back), to: now)
    }

    private static func time(_ text: inout String) -> (hour: Int, minute: Int)? {
        take(#"(?<![\w.,/])(?:at )?(\d{1,2})(?:[:.]([0-5]\d))? ?([ap])m\b"#, &text) {
            guard let hour = Int($0[1]), (1...12).contains(hour) else { return nil }
            return (hour % 12 + ($0[3].lowercased() == "p" ? 12 : 0), Int($0[2]) ?? 0)
        } ?? take(#"(?<![\w.,/:])(?:at )?([01]?\d|2[0-3]):([0-5]\d)(?![\w:])"#, &text) { (Int($0[1]) ?? 0, Int($0[2]) ?? 0) }
    }

    /// Takes the first match `read` accepts out of the text. Groups that matched nothing are "".
    private static func take<T>(_ pattern: String, _ text: inout String, with replacement: String = " ", _ read: ([String]) -> T?) -> T? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return nil }
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            let groups = (0..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
            guard let value = read(groups), let range = Range(match.range, in: text) else { continue }
            text.replaceSubrange(range, with: replacement)
            return value
        }
        return nil
    }
}
