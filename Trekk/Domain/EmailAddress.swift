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

    /// Real domains, so they are never "corrected", even where two look alike (mail.com and gmail.com).
    private static let known: Set<String> = [
        "gmail.com", "googlemail.com", "yahoo.com", "yahoo.com.my", "ymail.com", "hotmail.com", "outlook.com", "outlook.my", "live.com",
        "live.com.my", "msn.com", "icloud.com", "me.com", "mac.com", "mail.com", "proton.me", "protonmail.com", "aol.com", "gmx.com", "zoho.com",
    ]
    private static let common = ["gmail.com", "yahoo.com", "hotmail.com", "outlook.com", "icloud.com", "live.com", "proton.me", "protonmail.com"]

    /// The whole address with the domain that was probably meant, one typing slip away. Only offered, never filled in.
    static func suggestion(_ text: String) -> String? {
        let text = clean(text)
        guard let at = text.lastIndex(of: "@"), at != text.startIndex else { return nil }
        let domain = text[text.index(after: at)...].lowercased()
        guard !known.contains(domain) else { return nil }
        let close = common.filter { isOneSlip(Array(domain), Array($0)) }
        return close.count == 1 ? text[...at] + close[0] : nil
    }

    /// One letter missing, extra or different, or two neighbours swapped.
    private static func isOneSlip(_ a: [Character], _ b: [Character]) -> Bool {
        guard a != b, abs(a.count - b.count) < 2 else { return false }
        let start = zip(a, b).prefix { $0 == $1 }.count
        let restA = a[start...], restB = b[start...]
        if a.count != b.count { return a.count > b.count ? restA.dropFirst() == restB : restA == restB.dropFirst() }
        return restA.dropFirst() == restB.dropFirst()
            || (restA.count > 1 && Array(restA.prefix(2)) == Array(restB.prefix(2).reversed()) && restA.dropFirst(2) == restB.dropFirst(2))
    }
}
