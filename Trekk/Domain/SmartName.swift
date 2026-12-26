import Foundation
import Synchronization

/// What Trekk calls a merchant or a person that a bank, Apple Pay or a file named: a known brand, a person's own names, else the same words in title case.
/// The name as it was detected is kept beside it (`TransactionExtra.detected`), so this can always be undone.
enum SmartName {
    /// Lists and reports ask for the same few hundred names again and again.
    private static let known = Mutex<[String: String]>([:])

    static func display(_ detected: String) -> String {
        if let name = known.withLock({ $0[detected] }) { return name }
        let name = make(detected)
        known.withLock { $0[detected] = name }
        return name
    }

    /// Text as banks write it, which nobody types: only capitals, or with the kind of company.
    static func looksDetected(_ text: String) -> Bool {
        let words = CategoryRules.normalizedName(text).split(separator: " ")
        return words.count > 1 && (words.contains { ["sdn", "bhd", "berhad"].contains($0) } || (text.contains(where: \.isUppercase) && !text.contains(where: \.isLowercase)))
    }

    private static func make(_ detected: String) -> String {
        let text = cleaned(detected)
        let result: String
        if let found = CategoryRules.brand(in: text) {
            let branch = withoutCompany(found.rest, isBrand: true)
            result = branch.isEmpty ? found.name : "\(found.name) \(title(branch))"
        } else if let given = givenNames(text) {
            result = title(given, isPerson: true)
        } else {
            result = title(withoutCompany(text, isBrand: false))
        }
        // Nothing left that says who it was: the name as it came.
        return result.contains(where: \.isLetter) ? result : detected.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// What a learned name belongs to. A shop's covers the ways banks write it, a person's needs the whole name with the father's:
    /// two people called Amir Izzat stay two people.
    static func key(_ detected: String) -> String {
        let text = cleaned(detected)
        if CategoryRules.brand(in: text) == nil, isPerson(text) {
            var words = plain(text).lowercased().replacing(/\ba\s*[\/ ]\s*([lpk])\b/.wordBoundaryKind(.simple)) { "a/\($0.1)" }.replacing(/\b([sd])\s*\/\s*o\b/.wordBoundaryKind(.simple)) { "\($0.1)/o" }
                .split(whereSeparator: { $0.isWhitespace || $0 == "." }).map(String.init)
            if muhammad.contains(words[0]) { words[0] = "muhammad" }
            return "person " + words.map { sameMarkers[$0] ?? $0 }.joined(separator: " ")
        }
        let name = CategoryRules.normalizedName(plain(display(detected)))
        guard name.contains(where: { $0.isLetter || $0.isNumber }) else { return detected.trimmingCharacters(in: .whitespacesAndNewlines) }
        // Two companies, not two ways to write one.
        let kind = CategoryRules.normalizedName(detected).split(separator: " ").first { $0 == "plt" || $0 == "llp" }
        return kind.map { "\(name) \($0)" } ?? name
    }

    /// Only what the iPhone and Android spell alike: they fold ™, ½ or an emoji differently.
    private static func plain(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.compactMap { scalar in
            if scalar.isASCII { return scalar }
            switch scalar.properties.generalCategory {
            case .nonspacingMark: return nil
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: return scalar.value < 0x10000 ? scalar : " "
            default: return " "
            }
        }))
    }

    // MARK: Descriptors

    /// Without the payment service in front, terminal and reference numbers, and the country at the end.
    private static func cleaned(_ detected: String) -> String {
        var text = detected.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if let match = text.firstMatch(of: /^(?i)(paypal|sq|google|ipay88|ipay|sp|stripe|revenue monster|billplz|toyyibpay|senangpay|molpay|razer|fiuu|eghl)\s*\*\s*/), text[match.range.upperBound...].contains(where: \.isLetter) {
            text = String(text[match.range.upperBound...])
        }
        var words = text.split(separator: " ").filter { !isCode($0) }
        if words.count > 2, let last = words.last, ["MY", "MYS"].contains(last) { words.removeLast() }
        return words.contains { $0.contains(where: \.isLetter) } ? words.joined(separator: " ") : text
    }

    private static func isCode(_ word: Substring) -> Bool {
        let bare = word.filter { $0.isLetter || $0.isNumber }
        let digits = bare.count(where: \.isNumber)
        return digits >= 5 && digits * 2 > bare.count || (bare.count >= 6 && digits >= 3 && digits < bare.count && !bare.contains(where: \.isLowercase)) || (word.hasPrefix("#") && digits > 0)
    }

    /// "ABC (M) SDN BHD - TAPAH" → "ABC TAPAH": the branch behind the kind of company stays.
    private static func withoutCompany(_ text: String, isBrand: Bool) -> String {
        var text = text.replacing(/(?i)\(?\b(m|malaysia)\b\)?\s*(?=\(?(sdn|bhd|berhad)\b)/.wordBoundaryKind(.simple), with: " ")
            .replacing(/(?i)\(?\b(sdn|bhd|berhad|plt|llp)\b\)?\.?/.wordBoundaryKind(.simple), with: " ")
        if isBrand {
            text = text.replacing(/(?i)\(m\)|\b(malaysia|malaysian|holdings?|restaurants?|stores?|retail|trading|marketing|enterprise|company|co|group|the)\b\.?/.wordBoundaryKind(.simple), with: " ")
        }
        var words = text.split(separator: " ").filter { word in word.contains { $0.isLetter || $0.isNumber || (!$0.isASCII && !$0.isPunctuation) } || word == "&" || word == "@" }.map(String.init)
        // Punctuation that belonged to what was taken out.
        let loose = CharacterSet(charactersIn: ",-–—_/:;*|")
        if let first = words.first { words[0] = first.trimmingCharacters(in: loose) }
        if let last = words.last { words[words.count - 1] = last.trimmingCharacters(in: loose) }
        return words.filter { !$0.isEmpty }.joined(separator: " ")
    }

    // MARK: People

    private static let muhammad: Set<String> = [
        "muhammad", "mohammad", "mohammed", "mohamad", "mohamed", "muhamad", "muhammed", "muhamed", "mohamet", "mohd", "muhd", "mohmad", "md", "mhd", "muh",
    ]
    private static let sameMarkers = ["b": "bin", "ibni": "bin", "ibn": "bin", "bt": "binti", "bte": "binti", "binte": "binti", "bti": "binti"]
    private static let businessWords: Set<String> = [
        "sdn", "bhd", "berhad", "plt", "llp", "enterprise", "enterprises", "ent", "trading", "holdings", "services", "service", "resources", "company", "co",
        "studio", "house", "centre", "center", "shop", "store", "stores", "kedai", "restoran", "restaurant", "cafe", "warung", "gerai", "kitchen", "catering",
        "group", "global", "agency", "klinik", "clinic", "farmasi", "pharmacy", "bakery", "station", "stesen", "mart", "bank", "masjid", "surau", "sekolah",
        "jalan", "jln", "taman", "tmn", "kampung", "kg", "motor", "auto", "workshop", "bengkel", "management", "solutions", "construction", "hardware", "corner",
    ]

    private static func isPerson(_ text: String) -> Bool {
        let words = CategoryRules.normalizedName(text).split(separator: " ").map(String.init)
        guard words.count > 1, !text.contains(where: \.isNumber), !words.contains(where: businessWords.contains), CategoryRules.categoryName(forMerchant: text) == nil else { return false }
        return CategoryRules.looksLikePersonName(text) || muhammad.contains(words[0]) || father(in: text) != nil
    }

    /// Where the father's name starts, with its bin, binti, a/l and the like. The short forms are also words of places (Bt Caves), so they need a known first name.
    private static func father(in text: String) -> Range<String.Index>? {
        if let match = text.firstMatch(of: /(?i)\s(bin|binti|binte|ibni|anak|a\s*[\/ ]\s*[lpk]|[sd]\s*\/\s*o)\.?\s/) { return match.range }
        let first = CategoryRules.normalizedName(text).split(separator: " ").first.map(String.init) ?? ""
        guard muhammad.contains(first) || CategoryRules.looksLikePersonName("\(first) x") else { return nil }
        return text.firstMatch(of: /(?i)\s(b|bt|bte|bti|bin|binti|binte)\.?(\s|$)/)?.range
    }

    /// A person's own names, without the father's, and without Muhammad where at least two others remain. Nil when it isn't clearly a person.
    private static func givenNames(_ text: String) -> String? {
        guard isPerson(text) else { return nil }
        let own = father(in: text).map { String(text[..<$0.lowerBound]) } ?? text
        let words = own.split(separator: " ")
        guard let first = words.first else { return nil }
        return words.count > 2 && muhammad.contains(first.lowercased().filter(\.isLetter)) ? words.dropFirst().joined(separator: " ") : own
    }

    // MARK: Capitals

    private static let acronyms: Set<String> = [
        "kfc", "aeon", "tnb", "tng", "kl", "klcc", "klia", "atm", "cimb", "rhb", "hsbc", "uob", "ocbc", "ptptn", "lhdn", "uitm", "uia", "ukm", "usm", "upm", "utm", "utp",
        "unimas", "epf", "ioi", "usj", "diy", "bbq", "tv", "it", "ev", "abc", "uk", "usa", "vip", "rfid", "ltat", "ikea", "oyo", "hq", "ii", "iii", "iv", "ss",
    ]
    /// Short words without a vowel that aren't acronyms.
    private static let plainWords: Set<String> = [
        "mr", "mrs", "ms", "dr", "st", "bt", "bkt", "jln", "kg", "kpg", "tmn", "sg", "lrg", "blk", "ltd", "ng", "sdn", "bhd", "tmng", "pkn", "sri", "shj", "hj", "hjh", "pvt", "rd", "ptg", "lg",
    ]
    private static let smallWords: Set<String> = ["of", "and", "the", "by", "at", "in", "for", "dan", "di"]

    private static func title(_ text: String, isPerson: Bool = false) -> String {
        let isMixed = text.contains(where: \.isLowercase) && text.contains(where: \.isUppercase)
        return text.split(separator: " ").enumerated().map { index, part in
            let word = String(part)
            let bare = word.lowercased().filter { $0.isLetter || $0.isNumber }
            if word.firstMatch(of: /(?i)^www\.|\.(com|my|net|org|io|co)(\/|$)/) != nil { return word.lowercased() }
            // Capitals inside a word, or a short word in capitals between others that aren't, are how it is written.
            if isMixed, word.firstMatch(of: /\p{Ll}\p{Lu}/) != nil || (bare.count <= 4 && bare.count > 1 && word == word.uppercased() && word.contains(where: \.isLetter)) { return word }
            if index > 0, !isPerson, smallWords.contains(bare) { return word.lowercased() }
            if !isPerson {
                if acronyms.contains(bare) { return word.uppercased() }
                if bare.contains(where: \.isNumber) { return bare.firstMatch(of: /^\d+(st|nd|rd|th)$/) != nil ? word.lowercased() : word.uppercased() }
                if (2...4).contains(bare.count), !bare.contains(where: { "aeiouy".contains($0) || !$0.isASCII }), !plainWords.contains(bare) { return word.uppercased() }
            }
            return capitalised(word)
        }.joined(separator: " ")
    }

    /// "AL-IKHSAN" → "Al-Ikhsan", "O'BRIEN" → "O'Brien", but "MA'ARUF" → "Ma'aruf".
    private static func capitalised(_ word: String) -> String {
        var result = ""
        var letters = 0
        for character in word.lowercased() {
            let last = result.last
            let starts = letters == 0 || ((last == "'" || last == "’") && letters == 1)
            result += character.isLetter && starts ? character.uppercased() : String(character)
            if character.isLetter { letters += 1 } else if character != "'" && character != "’" { letters = 0 }
        }
        return result
    }
}

/// The user's own name for a merchant or a person. Its id comes from the key, so two phones that learn the same one make one record.
struct LearnedName: SyncedItem {
    static let kind = "name"
    var id: UUID
    /// The text it was learned from.
    var original: String
    var name: String

    static func id(for detected: String) -> UUID { UUID(stable: "name|" + SmartName.key(detected)) }
}

extension Transaction {
    /// What the bank wrote, for everything that compares payments. The user can call a row anything.
    var detectedName: String? { extra.detected ?? merchant }

    /// The shop it counts under in reports: all branches of a chain are one, two people with the same short name are two.
    var shop: (key: String, name: String)? {
        guard let merchant else { return nil }
        let isAutomatic = extra.detected.map { SmartName.display($0) == merchant } ?? false
        return CategoryRules.merchantKey(isAutomatic ? extra.detected : merchant).map { ($0, CategoryRules.chain(merchant) ?? merchant) }
    }
}
