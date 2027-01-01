import Foundation

/// A shop listing's title cut down to what was bought. Ported to Kotlin; change both.
enum ProductName {
    private static let salesWords: Set = ["original", "official", "authentic", "genuine", "100%"]
    private static let salesPhrases: Set = ["ready stock", "free gift", "free gifts", "free shipping", "hot sale"]
    private static let units: Set = ["ml", "l", "g", "kg", "mg", "oz", "pcs", "gb", "tb"]
    private static let dangling: Set = ["for", "with", "and", "&", "+", "-", "x", "/", "|"]

    /// Written only one way: abbreviations that would pass for words, and names with capitals of their own.
    private static let spellings = Dictionary(uniqueKeysWithValues: [
        "EDP", "EDT", "EDC", "USB", "LED", "OLED", "AMOLED", "UHD", "UV", "PU", "ABS", "AC", "AI", "AHA", "BHA", "PHA", "PA", "TXA", "SE", "FE",
        "ASUS", "IKEA", "COSRX", "iPhone", "iPad", "iMac", "MacBook", "AirPods", "eSIM",
    ].map { ($0.lowercased(), $0) })
    private static let smallWords: Set = ["of", "and", "the", "by", "at", "in", "on", "to", "for", "with", "or", "dan", "untuk"]

    /// Without tags, sizes and sales words, at most 5 words, in even capitals. Never adds a word.
    static func short(_ title: String) -> String {
        var text = title.replacing(/\[[^\]]*\]|\([^)]*\)|【[^】]*】/, with: " ")
        if let cut = text.firstMatch(of: /\||\s-\s|,\s/), text[..<cut.range.lowerBound].split(whereSeparator: \.isWhitespace).count > 1 {
            text = String(text[..<cut.range.lowerBound])
        }
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        var kept: [String] = [], index = 0
        while index < words.count {
            let word = words[index].lowercased(), next = index + 1 < words.count ? words[index + 1].lowercased() : ""
            if salesPhrases.contains("\(word) \(next)") || (Double(word) != nil && units.contains(next)) { index += 2; continue }
            // "5G" is a network, not a weight.
            if !salesWords.contains(word), word.wholeMatch(of: /x\d+|\d+(\.\d+)?(ml|l|kg|mg|oz|pcs|gb|tb|mah|cm|mm)|\d{2,}g/) == nil { kept.append(words[index]) }
            index += 1
        }
        kept = Array(kept.prefix(5))
        while let last = kept.last, dangling.contains(last.lowercased()) { kept.removeLast() }
        let result = kept.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " ,-"))
        return cased(result.isEmpty ? title.trimmingCharacters(in: .whitespaces) : result)
    }

    /// "DUBAI CHEWY cookie" → "Dubai Chewy Cookie". Abbreviations, model numbers and words like "McDonald" stay.
    private static func cased(_ name: String) -> String {
        name.split(separator: " ").enumerated().map { index, word in
            // Each side of a hyphen or slash is a word of its own: "T-SHIRT".
            String(word).replacing(/[^-\/]+/) { cased(part: String($0.output), opens: index == 0) }
        }.joined(separator: " ")
    }

    private static func cased(part word: String, opens: Bool) -> String {
        let key = word.lowercased().filter { $0.isLetter || $0.isNumber }
        if let spelling = spellings[key] { return word.lowercased().replacing(key, with: spelling) }
        if word.contains(where: \.isNumber) || word.contains(where: \.isLowercase) && word.dropFirst().contains(where: \.isUppercase) { return word }
        if !opens && smallWords.contains(key) { return word.lowercased() }
        if key.count == 1 { return key == "x" ? word : word.uppercased() }
        // A short word without a vowel is an abbreviation: SPF, XL, TV.
        if key.count <= 4, key.allSatisfy({ $0.isASCII && !"aeiouy".contains($0) }) { return word.uppercased() }
        var result = word.lowercased()
        if let first = result.firstIndex(where: \.isLetter) { result.replaceSubrange(first...first, with: result[first].uppercased()) }
        return result
    }

    /// The on-device model's answer, only when it is 2 to 4 words of the title in their order, so it can't invent any.
    static func accepted(_ answer: String, from title: String) -> String? {
        func key(_ word: Substring) -> String { word.lowercased().filter { $0.isLetter || $0.isNumber } }
        var rest = title.split(whereSeparator: \.isWhitespace)[...]
        var picked: [Substring] = []
        for word in answer.split(whereSeparator: \.isWhitespace).map(key) where !word.isEmpty {
            guard let at = rest.firstIndex(where: { key($0) == word }) else { return nil }
            picked.append(rest[at])
            rest = rest[(at + 1)...]
        }
        let name = short(picked.joined(separator: " "))
        return picked.count <= 4 && name.split(separator: " ").count >= 2 ? name : nil
    }

    static func prompt(_ title: String) -> String {
        "Name what was bought in 2 to 4 words: the brand and what the thing is. Copy words from the title, in their order. Leave out places, sizes and selling words. Answer with the name only.\nTitle: \(title)"
    }
}
