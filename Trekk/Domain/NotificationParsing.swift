import Foundation

// MARK: - Parse Result

enum NotificationParseResult: Equatable, Sendable {
    case parsed(ParsedNotification)
    case skip
    case unrecognised
}

struct ParsedNotification: Equatable, Sendable {
    var type: TransactionType
    var amountSen: Int
    var merchant: String?
}

// MARK: - Provider Detection

extension Provider {
    static func from(appName: String) -> Provider? {
        let lower = appName.lowercased()
        if lower.contains("ryt") { return .ryt }
        if lower.contains("gxbank") || lower.contains("gx bank") { return .gxbank }
        if lower.contains("touch") && lower.contains("go") { return .tng }
        if lower.contains("tng") { return .tng }
        if lower.contains("mae") || lower.contains("maybank") { return .maybank }
        return nil
    }

    /// Best-effort fallback when Shortcuts does not pass the app name parameter.
    static func infer(fromNotificationText text: String) -> Provider? {
        let lower = text.lowercased()
        if lower.contains("ryt bank") { return .ryt }
        if lower.contains("gxbank") || lower.contains("gx bank") { return .gxbank }
        if lower.contains("touch 'n go") || lower.contains("touch n go") || lower.contains("tng ewallet") { return .tng }
        if lower.contains("maybank") || lower.contains("mae") { return .maybank }
        return nil
    }
}

// MARK: - Dispatcher

enum NotificationParser {
    static func parse(provider: Provider, text: String) -> NotificationParseResult {
        let normalized = text.replacingOccurrences(of: "\u{2019}", with: "'")
        switch provider {
        case .ryt: return RytBankParser.parse(normalized)
        case .gxbank: return GXBankParser.parse(normalized)
        case .tng: return TNGParser.parse(normalized)
        case .maybank: return MaybankParser.parse(normalized)
        case .cash, .other: return .unrecognised
        }
    }

    static func extractAmountSen(from text: String) -> Int? {
        guard let match = text.firstMatch(of: /(?i)RM\s*(\d[\d,]*(?:\.\d{1,2})?)/) else { return nil }
        switch Money.parse(String(match.1)) {
        case .success(let sen) where sen > 0: return sen
        case .success, .failure: return nil
        }
    }
}

// MARK: - Ryt Bank
// Patterns from real anonymised samples. Synthetic fixtures cannot prove format.

enum RytBankParser {
    static func parse(_ text: String) -> NotificationParseResult {
        let normalized = text.replacingOccurrences(of: "\u{2019}", with: "'")
        let lower = normalized.lowercased()
        if lower.contains("daily interest") || lower.contains("new balance") { return .skip }
        if lower.contains("on hold") { return .skip }

        guard let sen = NotificationParser.extractAmountSen(from: normalized) else { return .unrecognised }

        if let m = normalized.firstMatch(of: /You've sent (?i)RM(?-i)\s*\d[\d,]*(?:\.\d{1,2})? to (.+?) on \d/) {
            return .parsed(.init(type: .expense, amountSen: sen, merchant: trimmed(m.1)))
        }
        if let m = normalized.firstMatch(of: /You've paid (?i)RM(?-i)\s*\d[\d,]*(?:\.\d{1,2})? to (.+?) on \d/) {
            return .parsed(.init(type: .expense, amountSen: sen, merchant: trimmed(m.1)))
        }
        if let m = normalized.firstMatch(of: /(?i)RM(?-i)\s*\d[\d,]*(?:\.\d{1,2})? paid at (.+?) using/) {
            return .parsed(.init(type: .expense, amountSen: sen, merchant: trimmed(m.1)))
        }
        if let m = normalized.firstMatch(of: /You've received (?i)RM(?-i)\s*\d[\d,]*(?:\.\d{1,2})? from (.+?) on \d/) {
            return .parsed(.init(type: .income, amountSen: sen, merchant: trimmed(m.1)))
        }

        return .unrecognised
    }
}

// MARK: - GXBank
// Patterns from real anonymised samples.

enum GXBankParser {
    static func parse(_ text: String) -> NotificationParseResult {
        let normalized = text.replacingOccurrences(of: "\u{2019}", with: "'")
        guard let sen = NotificationParser.extractAmountSen(from: normalized) else { return .unrecognised }

        if let m = normalized.firstMatch(of: /You've received (?i)RM(?-i)\s*\d[\d,]*(?:\.\d{1,2})? from (.+?)\./) {
            return .parsed(.init(type: .income, amountSen: sen, merchant: trimmed(m.1)))
        }

        return .unrecognised
    }
}

// MARK: - Touch 'n Go
// No real anonymised samples yet. Cannot invent formats (PRD §9, CLAUDE.md).
// Unrecognised notifications create a review item so the user can confirm manually.

enum TNGParser {
    static func parse(_ text: String) -> NotificationParseResult {
        .unrecognised
    }
}

// MARK: - Maybank
// No real anonymised samples yet.

enum MaybankParser {
    static func parse(_ text: String) -> NotificationParseResult {
        .unrecognised
    }
}

// MARK: - Helpers

private func trimmed(_ s: Substring) -> String {
    String(s).trimmingCharacters(in: .whitespacesAndNewlines)
}
