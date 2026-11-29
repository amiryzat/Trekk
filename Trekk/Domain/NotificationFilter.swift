import Foundation

enum NotificationFilter {
    // ponytail: keyword match, not regex. Add patterns when real samples show edge cases.
    private static let otpKeywords: [String] = [
        "otp", "tac", "verification code", "verify your",
        "pengesahan", "kod pengesahan", "kata laluan sekali"
    ]

    /// True when the text looks like an OTP, TAC or verification message. Must be checked before any parsing or storage.
    static func isOTP(_ text: String) -> Bool {
        let lower = text.lowercased()
        return otpKeywords.contains { lower.contains($0) }
    }
}
