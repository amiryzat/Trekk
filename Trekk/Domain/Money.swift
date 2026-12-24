import Foundation

/// Money is integer sen (RM12.50 = 1250). Nothing here uses floating point.
enum MoneyParseError: Error, Equatable {
    case empty
    case invalid
    case tooManyDecimals
    case notPositive
    case tooLarge
}

enum Money {
    /// RM 10,000,000.00
    static let maxSen = 1_000_000_000

    /// Parses user input like "12.5", "RM1,250.00", ".50". Rejects (never rounds) more than 2 decimals.
    static func parse(_ input: String) -> Result<Int, MoneyParseError> {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.lowercased().hasPrefix("rm") {
            text = String(text.dropFirst(2)).trimmingCharacters(in: .whitespaces)
        }
        if text.isEmpty { return .failure(.empty) }

        let parts = text.split(separator: ".", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count <= 2 else { return .failure(.invalid) }

        let intPart = String(parts[0])
        let fracPart = parts.count == 2 ? String(parts[1]) : ""
        if parts.count == 2, fracPart.isEmpty { return .failure(.invalid) }
        if intPart.isEmpty, parts.count == 1 { return .failure(.invalid) }

        guard let intDigits = digitsRemovingGrouping(intPart) else { return .failure(.invalid) }
        guard fracPart.allSatisfy(isASCIIDigit) else { return .failure(.invalid) }
        if fracPart.count > 2 { return .failure(.tooManyDecimals) }

        let significant = intDigits.drop(while: { $0 == "0" })
        if significant.count > 10 { return .failure(.tooLarge) }  // avoids Int overflow

        let ringgit = Int(significant.isEmpty ? "0" : String(significant)) ?? 0
        let senPart = Int(fracPart.padding(toLength: 2, withPad: "0", startingAt: 0)) ?? 0
        let sen = ringgit * 100 + senPart

        if sen <= 0 { return .failure(.notPositive) }
        if sen > maxSen { return .failure(.tooLarge) }
        return .success(sen)
    }

    /// Parses a balance, which may be zero or negative. Transaction amounts remain positive.
    static func parseBalance(_ input: String) -> Result<Int, MoneyParseError> {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let negative = text.hasPrefix("-")
        let magnitude = negative ? String(text.dropFirst()) : text
        switch parse(magnitude) {
        case .success(let sen): return .success(negative ? -sen : sen)
        case .failure(.notPositive): return .success(0)
        case .failure(let error): return .failure(error)
        }
    }

    /// Typing guard for every amount and rate field: only a number can be typed or pasted, with at most two decimals
    /// ("12.345" → "12.34", "RM 5a" → "5"). `parse` still decides whether it is a valid amount.
    static func limitDecimals(_ input: String) -> String {
        var text = "", decimals: Int?
        for ch in input {
            if isDigit(ch) {
                if let count = decimals {
                    if count == 2 { break }
                    decimals = count + 1
                }
            } else if ch == "." {
                if decimals != nil { break }
                decimals = 0
            } else if !(ch == "," && decimals == nil) && !(ch == "-" && text.isEmpty) {
                continue
            }
            text.append(ch)
        }
        return text
    }

    /// The same for a whole number, such as a percentage.
    static func wholeNumber(_ input: String) -> String { input.filter(isDigit) }

    private static func isDigit(_ ch: Character) -> Bool { ("0"..."9").contains(ch) && ch.isASCII }

    /// "RM1,250.50". Negative values (e.g. a net-negative month) print as "-RM12.00".
    static func format(_ sen: Int) -> String {
        (sen < 0 ? "-" : "") + "RM" + grouped(sen.magnitude)
    }

    /// Editable form without the "RM" prefix or grouping: "1250.50".
    static func plain(_ sen: Int) -> String {
        let m = sen.magnitude
        return (sen < 0 ? "-" : "") + "\(m / 100)." + twoDigits(m % 100)
    }

    private static func grouped(_ magnitude: UInt) -> String {
        var ringgit = String(magnitude / 100)
        var out = ""
        while ringgit.count > 3 {
            out = "," + ringgit.suffix(3) + out
            ringgit = String(ringgit.dropLast(3))
        }
        return ringgit + out + "." + twoDigits(magnitude % 100)
    }

    private static func twoDigits(_ n: UInt) -> String { n < 10 ? "0\(n)" : "\(n)" }

    private static func isASCIIDigit(_ c: Character) -> Bool { ("0"..."9").contains(c) }

    /// Digits of an integer part; commas allowed only as correct thousands grouping ("1,250" ok, "1,2" not).
    private static func digitsRemovingGrouping(_ s: String) -> String? {
        if s.isEmpty { return "" }
        if !s.contains(",") { return s.allSatisfy(isASCIIDigit) ? s : nil }
        let groups = s.split(separator: ",", omittingEmptySubsequences: false)
        guard let first = groups.first, (1...3).contains(first.count),
              groups.dropFirst().allSatisfy({ $0.count == 3 }),
              groups.allSatisfy({ $0.allSatisfy(isASCIIDigit) })
        else { return nil }
        return groups.joined()
    }
}
