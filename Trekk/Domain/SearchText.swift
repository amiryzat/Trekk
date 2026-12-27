import Foundation

// Ported to SearchText.kt; change both.

/// What someone typed into a search field. Every word has to be found, in any order and in any detail, so "ryt haircut" finds what
/// "haircut" and "ryt" have in common. Capitals, accents, apostrophes, dashes and commas make no difference.
struct SearchText: Sendable {
    private struct Word: Sendable {
        let text: String
        /// The day or year beside a month: "25 dec" isn't about RM125.
        var isDate = false
    }
    private var words: [Word]

    init(_ typed: String) {
        let raw = Self.fold(typed).split(whereSeparator: \.isWhitespace).map(String.init)
        words = raw.map(Self.trimmed).filter { !$0.isEmpty }.map { Word(text: $0) }
        if words.isEmpty { words = raw.map { Word(text: $0) } }  // only signs, such as "&"
        for order in [Array(words.indices), words.indices.reversed()] {
            var beside = false
            for i in order {
                let number = Self.number(words[i].text)
                if beside, let number, (1...31).contains(number) || (2000...2099).contains(number) { words[i].isDate = true }
                beside = words[i].isDate || Self.index(of: words[i].text, in: Self.months) != nil
            }
        }
    }

    var isEmpty: Bool { words.isEmpty }

    /// `folded` went through `fold`. `date` is only asked for when a word could be about it.
    func finds(folded: String, date: Date? = nil) -> Bool {
        var parts: DateComponents?
        return words.allSatisfy { word in
            if !word.isDate, folded.contains(word.text) { return true }
            guard let date, word.isDate || Self.canBeDate(word.text) else { return false }
            let known = parts ?? Ledger.calendar.dateComponents([.year, .month, .day, .weekday, .hour, .minute], from: date)
            parts = known
            return Self.isPart(word.text, of: known)
        }
    }

    func finds(_ name: String) -> Bool { finds(folded: Self.fold(name)) }

    static func fold(_ text: String) -> String {
        var result = ""
        for character in text.utf8.allSatisfy({ $0 < 128 }) ? text.lowercased()
            : text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil) {
            switch character {
            case "'", "’", "‘", "`": break
            case "-", "–", "—": result.append(" ")
            default: result.append(character)
            }
        }
        return result
    }

    private static let months = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]
    private static let weekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]

    private static func trimmed(_ word: String) -> String {
        func isKept(_ c: Character) -> Bool { c.isLetter || c.isNumber }
        guard let first = word.firstIndex(where: isKept), let last = word.lastIndex(where: isKept) else { return "" }
        return String(word[first...last])
    }

    private static func number(_ word: String) -> Int? { word.utf8.allSatisfy { (48...57).contains($0) } ? Int(word) : nil }

    /// The whole name or its first three letters, from 1.
    private static func index(of word: String, in names: [String]) -> Int? { names.firstIndex { $0 == word || $0.prefix(3) == word }.map { $0 + 1 } }

    private static func canBeDate(_ word: String) -> Bool {
        word.contains("/") || word.contains(":") || word == "am" || word == "pm" || index(of: word, in: months) != nil || index(of: word, in: weekdays) != nil
    }

    /// "dec", "friday", "25", "2026", "25/12", "25/12/2026", "2:11", "14:11" or "pm".
    private static func isPart(_ word: String, of date: DateComponents) -> Bool {
        guard let year = date.year, let month = date.month, let day = date.day, let hour = date.hour, let minute = date.minute else { return false }
        if let number = number(word) { return number == day || number == year }
        if word == "am" || word == "pm" { return (word == "pm") == (hour >= 12) }
        for (sign, isTime) in [("/", false), (":", true)] where word.contains(sign) {
            let numbers = word.components(separatedBy: sign).map { $0.isEmpty ? nil : number($0) }
            guard numbers.count >= 2, let first = numbers[0], let second = numbers[1] else { return false }
            if isTime { return numbers.count == 2 && second == minute && (first == hour || first == (hour + 11) % 12 + 1) }
            return first == day && second == month && (numbers.count == 2 || numbers.count == 3 && (numbers[2] == year || numbers[2] == year % 100))
        }
        return index(of: word, in: months) == month || index(of: word, in: weekdays) == date.weekday
    }
}
