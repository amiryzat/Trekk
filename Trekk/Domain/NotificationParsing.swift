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
    var paymentMethod: PaymentMethod?
}

// MARK: - Provider Detection

extension Provider {
    static func from(appName: String) -> Provider? {
        let lower = appName.lowercased()
        // Whole words for the short names, or "Everything" is Ryt and "Maestro" is Maybank.
        let words = lower.split { !$0.isLetter && !$0.isNumber }
        if words.contains("ryt") || words.joined().contains("rytbank") { return .ryt }
        if lower.contains("gxbank") || lower.contains("gx bank") { return .gxbank }
        if words.contains("touch") && words.contains("go") { return .tng }
        if words.contains(where: { $0.hasPrefix("tng") }) || words.joined().contains("touchngo") { return .tng }
        if words.contains("mae") || lower.contains("maybank") { return .maybank }
        if words.joined().contains("bankislam") || words.contains("bimb") { return .bankIslam }
        if words.joined().contains("aeonbank") { return .aeon }
        return nil
    }

    /// For an account's name in a file. Only a bank's plain name: "Maybank Savings" could be another account.
    static func named(_ name: String) -> Provider? {
        let plain = String(name.lowercased().filter { $0.isLetter || $0.isNumber })
        return names.first { $0.value.contains(plain) }?.key
            ?? allCases.first { $0.displayName.caseInsensitiveCompare(name) == .orderedSame }
    }

    private static let names: [Provider: Set<String>] = [
        .ryt: ["ryt", "rytbank"],
        .gxbank: ["gx", "gxbank"],
        .tng: ["tng", "tngewallet", "touchngo", "touchngoewallet"],
        .maybank: ["mae", "maybank", "maybank2u"],
        .bankIslam: ["bimb", "bankislam"],
        .aeon: ["aeonbank"],
    ]

    /// Best-effort fallback when Shortcuts does not pass the app name parameter.
    static func infer(fromNotificationText text: String) -> Provider? {
        let lower = text.lowercased()
        if lower.contains("ryt bank") { return .ryt }
        if lower.contains("gxbank") || lower.contains("gx bank") { return .gxbank }
        if lower.contains("touch 'n go") || lower.contains("touch n go") || lower.contains("tng ewallet") { return .tng }
        if lower.contains("maybank") || lower.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains("mae") { return .maybank }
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
        case .aeon: return AEONParser.parse(normalized)
        // No real anonymised samples yet for Bank Islam.
        case .bankIslam, .cash, .creditCard, .paylater, .other: return .unrecognised
        }
    }

    static func extractAmountSen(from text: String) -> Int? {
        guard let match = text.firstMatch(of: /(?i)RM\s*(\d[\d,]*(?:\.\d{1,2})?)/) else { return nil }
        return amountSen(match.1)
    }

    /// The amount a parser's own wording captured. A text can name another one first, such as the balance.
    static func amountSen(_ digits: Substring) -> Int? { try? Money.parse(String(digits)).get() }
}

// MARK: - Ryt Bank
// Patterns from real anonymised samples. Synthetic fixtures cannot prove format.

enum RytBankParser {
    static func parse(_ text: String) -> NotificationParseResult {
        let normalized = text.replacingOccurrences(of: "\u{2019}", with: "'")
        let lower = normalized.lowercased()
        if lower.contains("daily interest") || lower.contains("new balance") { return .skip }
        if lower.contains("on hold") { return .skip }

        let method = PaymentMethodDetector.detect(normalized)

        if let m = normalized.firstMatch(of: /You've sent (?i)RM(?-i)\s*(\d[\d,]*(?:\.\d{1,2})?) to (.+?) on \d/), let sen = NotificationParser.amountSen(m.1) {
            return .parsed(.init(type: .expense, amountSen: sen, merchant: trimmed(m.2), paymentMethod: method ?? .bankTransfer))
        }
        if let m = normalized.firstMatch(of: /You've paid (?i)RM(?-i)\s*(\d[\d,]*(?:\.\d{1,2})?) to (.+?) on \d/), let sen = NotificationParser.amountSen(m.1) {
            return .parsed(.init(type: .expense, amountSen: sen, merchant: trimmed(m.2), paymentMethod: method))
        }
        if let m = normalized.firstMatch(of: /(?i)RM(?-i)\s*(\d[\d,]*(?:\.\d{1,2})?) paid at (.+?) using/), let sen = NotificationParser.amountSen(m.1) {
            return .parsed(.init(type: .expense, amountSen: sen, merchant: trimmed(m.2), paymentMethod: method ?? .card))
        }
        if let m = normalized.firstMatch(of: /You've received (?i)RM(?-i)\s*(\d[\d,]*(?:\.\d{1,2})?) from (.+?) on \d/), let sen = NotificationParser.amountSen(m.1) {
            return .parsed(.init(type: .income, amountSen: sen, merchant: trimmed(m.2), paymentMethod: method ?? .bankTransfer))
        }

        return .unrecognised
    }
}

// MARK: - GXBank
// Patterns from real anonymised samples.

enum GXBankParser {
    static func parse(_ text: String) -> NotificationParseResult {
        let normalized = text.replacingOccurrences(of: "\u{2019}", with: "'")
        if let m = normalized.firstMatch(of: /You've received (?i)RM(?-i)\s*(\d[\d,]*(?:\.\d{1,2})?) from (.+?)\./), let sen = NotificationParser.amountSen(m.1) {
            return .parsed(.init(
                type: .income,
                amountSen: sen,
                merchant: trimmed(m.2),
                paymentMethod: .bankTransfer))
        }
        if let m = normalized.firstMatch(of: /(?i)Your transaction RM\s*(\d[\d,]*(?:\.\d{1,2})?) to (.+?) is successful\.?\s*$/), let sen = NotificationParser.amountSen(m.1) {
            return .parsed(.init(type: .expense, amountSen: sen, merchant: trimmed(m.2), paymentMethod: .bankTransfer))
        }

        return .unrecognised
    }
}

// MARK: - Touch 'n Go
// Patterns from real anonymised samples.

enum TNGParser {
    static func parse(_ text: String) -> NotificationParseResult {
        let normalized = text.replacingOccurrences(of: "\u{2019}", with: "'")
        if let m = normalized.firstMatch(of: /(?i)(?:you've received money!\s*)?(.+?) has transferred rm\s*(\d[\d,]*(?:\.\d{1,2})?) to you\./), let sen = NotificationParser.amountSen(m.2) {
            return .parsed(.init(
                type: .income,
                amountSen: sen,
                merchant: trimmed(m.1),
                paymentMethod: .bankTransfer))
        }

        if let m = normalized.firstMatch(of: /(?i)You have successfully transferred rm\s*(\d[\d,]*(?:\.\d{1,2})?) to (.+?)\.?\s*$/), let sen = NotificationParser.amountSen(m.1) {
            return .parsed(.init(type: .expense, amountSen: sen, merchant: trimmed(m.2), paymentMethod: .bankTransfer))
        }
        // Names the user, not who paid.
        if let m = normalized.firstMatch(of: /(?i)rm\s*(\d[\d,]*(?:\.\d{1,2})?) received for\b/), let sen = NotificationParser.amountSen(m.1) {
            return .parsed(.init(type: .income, amountSen: sen, merchant: nil, paymentMethod: .qr))
        }

        return .unrecognised
    }
}

// MARK: - Maybank
// Patterns from real anonymised samples: money received, Scan & Pay and FPX. Other alerts go to Review.

enum MaybankParser {
    static func parse(_ text: String) -> NotificationParseResult {
        let normalized = text.replacingOccurrences(of: "\u{2019}", with: "'")
        if let m = normalized.firstMatch(of: /(?i)You've just received rm\s*(\d[\d,]*(?:\.\d{1,2})?) in your account/), let sen = NotificationParser.amountSen(m.1) {
            return .parsed(.init(type: .income, amountSen: sen, merchant: nil, paymentMethod: .bankTransfer))
        }
        // \b, or "Unsuccessful payment of" would match too.
        if let m = normalized.firstMatch(of: /(?i)\bSuccessful payment of rm\s*(\d[\d,]*(?:\.\d{1,2})?) to (.+?)\.?\s*REF:\s*QR/), let sen = NotificationParser.amountSen(m.1) {
            return .parsed(.init(type: .expense, amountSen: sen, merchant: trimmed(m.2), paymentMethod: .qr))
        }
        // FPX: an online shop, so never one half of a transfer.
        if let m = normalized.firstMatch(of: /(?i)\bSuccessful payment of rm\s*(\d[\d,]*(?:\.\d{1,2})?) to (.+?) on \d{1,2} [a-z]{3,9} \d{4}\b/), let sen = NotificationParser.amountSen(m.1) {
            return .parsed(.init(type: .expense, amountSen: sen, merchant: trimmed(m.2), paymentMethod: .webPayment))
        }
        return .unrecognised
    }
}

// MARK: - AEON Bank

enum AEONParser {
    static func parse(_ text: String) -> NotificationParseResult {
        if let m = text.firstMatch(of: /(?i)You have received a DuitNow Transfer of rm\s*(\d[\d,]*(?:\.\d{1,2})?)/), let sen = NotificationParser.amountSen(m.1) {
            return .parsed(.init(type: .income, amountSen: sen, merchant: nil, paymentMethod: .bankTransfer))
        }
        // Says neither how nor to whom. A transfer to another bank reads like this.
        if let m = text.firstMatch(of: /(?i)You have performed a transaction amounting to rm\s*(\d[\d,]*(?:\.\d{1,2})?)/), let sen = NotificationParser.amountSen(m.1) {
            return .parsed(.init(type: .expense, amountSen: sen, merchant: nil, paymentMethod: nil))
        }
        return .unrecognised
    }
}

// MARK: - Helpers

enum PaymentMethodDetector {
    static func detect(_ text: String) -> PaymentMethod? {
        let lower = text.lowercased()
        if lower.contains("paid at") && lower.contains("using") { return .card }
        if lower.contains("card payment") { return .card }
        if lower.contains("duitnow qr") || lower.contains("qr payment") { return .qr }
        if lower.contains("duitnow transfer") || lower.contains("instant transfer") || lower.contains("fund transfer") { return .bankTransfer }
        return nil
    }
}

private func trimmed(_ s: Substring) -> String {
    String(s).trimmingCharacters(in: .whitespacesAndNewlines)
}
