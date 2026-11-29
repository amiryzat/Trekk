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

// MARK: - Dispatcher

enum NotificationParser {
    static func parse(provider: Provider, text: String) -> NotificationParseResult {
        switch provider {
        case .ryt: RytBankParser.parse(text)
        case .gxbank: GXBankParser.parse(text)
        default: .unrecognised
        }
    }

    static func extractAmountSen(from text: String) -> Int? {
        guard let match = text.firstMatch(of: /RM(\d[\d,]*(?:\.\d{1,2})?)/) else { return nil }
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
        let lower = text.lowercased()
        if lower.contains("daily interest") || lower.contains("new balance") { return .skip }
        if lower.contains("on hold") { return .skip }

        guard let sen = NotificationParser.extractAmountSen(from: text) else { return .unrecognised }

        if let m = text.firstMatch(of: /You've sent RM\d[\d,]*(?:\.\d{1,2})? to (.+?) on \d/) {
            return .parsed(.init(type: .expense, amountSen: sen, merchant: trimmed(m.1)))
        }
        if let m = text.firstMatch(of: /You've paid RM\d[\d,]*(?:\.\d{1,2})? to (.+?) on \d/) {
            return .parsed(.init(type: .expense, amountSen: sen, merchant: trimmed(m.1)))
        }
        if let m = text.firstMatch(of: /RM\d[\d,]*(?:\.\d{1,2})? paid at (.+?) using/) {
            return .parsed(.init(type: .expense, amountSen: sen, merchant: trimmed(m.1)))
        }
        if let m = text.firstMatch(of: /You've received RM\d[\d,]*(?:\.\d{1,2})? from (.+?) on \d/) {
            return .parsed(.init(type: .income, amountSen: sen, merchant: trimmed(m.1)))
        }

        return .unrecognised
    }
}

// MARK: - GXBank
// Patterns from real anonymised samples.

enum GXBankParser {
    static func parse(_ text: String) -> NotificationParseResult {
        guard let sen = NotificationParser.extractAmountSen(from: text) else { return .unrecognised }

        if let m = text.firstMatch(of: /You've received RM\d[\d,]*(?:\.\d{1,2})? from (.+?)\./) {
            return .parsed(.init(type: .income, amountSen: sen, merchant: trimmed(m.1)))
        }

        return .unrecognised
    }
}

// MARK: - Helpers

private func trimmed(_ s: Substring) -> String {
    String(s).trimmingCharacters(in: .whitespacesAndNewlines)
}
