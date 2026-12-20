import Foundation

enum NotificationFilter {
    // ponytail: keyword match, not regex. Add patterns when real samples show edge cases.
    private static let otpKeywords: [String] = [
        "verification code", "verify your",
        "pengesahan", "kod pengesahan", "kata laluan sekali"
    ]

    /// True when the text looks like an OTP, TAC or verification message. Must be checked before any parsing or storage.
    static func isOTP(_ text: String) -> Bool {
        let lower = text.lowercased()
        // Not followed by a letter: "TAC123", "mTAC" and "OTPs" match; "TACO BELL" and "contact us" don't.
        return lower.contains(/(?:otp|tac)s?(?![a-z])/) || otpKeywords.contains { lower.contains($0) }
    }

    /// True when the body is just a bare currency amount (e.g. "RM 11.80").
    /// Apple Wallet fires this alongside the bank's own notification, causing duplicates.
    static func isBareAmount(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .wholeMatch(of: /(?i)RM\s*\d[\d,]*(?:\.\d{1,2})?/) != nil
    }
}
