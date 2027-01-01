import Foundation

/// Only what is clearly not an address is refused: the code Trekk sends is the real check. Ported to Kotlin.
enum EmailAddress {
    static func clean(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// For comparing and sending. What the user typed is never changed on screen.
    static func key(_ text: String) -> String { clean(text).lowercased() }

    static func isValid(_ text: String) -> Bool {
        let text = clean(text)
        guard let at = text.lastIndex(of: "@"), text.utf8.count <= 254,
              !text.unicodeScalars.contains(where: { CharacterSet.whitespacesAndNewlines.contains($0) || CharacterSet.controlCharacters.contains($0) })
        else { return false }
        let name = text[..<at], parts = text[text.index(after: at)...].split(separator: ".", omittingEmptySubsequences: false)
        return !name.isEmpty && name.utf8.count <= 64 && parts.count > 1 && !parts.contains(where: \.isEmpty)
            && parts.last!.count > 1 && parts.last!.allSatisfy(\.isLetter)
    }

    /// One letter missing, extra or different, or two neighbours swapped.
    static func isOneSlip(_ a: [Character], _ b: [Character]) -> Bool {
        guard a != b, abs(a.count - b.count) < 2 else { return false }
        let start = zip(a, b).prefix { $0 == $1 }.count
        let restA = a[start...], restB = b[start...]
        if a.count != b.count { return a.count > b.count ? restA.dropFirst() == restB : restA == restB.dropFirst() }
        return restA.dropFirst() == restB.dropFirst()
            || (restA.count > 1 && Array(restA.prefix(2)) == Array(restB.prefix(2).reversed()) && restA.dropFirst(2) == restB.dropFirst(2))
    }
}
