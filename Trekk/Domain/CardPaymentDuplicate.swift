import Foundation

/// One Apple Pay purchase on a bank card fires two automations: the Wallet trigger and the bank's own
/// "card payment" notification. Whichever is logged first wins; the other is dropped here.
enum CardPaymentDuplicate {
    // Shortcuts can delay each automation by a minute or two, independently.
    static let window: TimeInterval = 5 * 60

    /// The already-logged expense that `draft` repeats, if any.
    /// ponytail: merchant is ignored on purpose. Wallet and the bank spell it differently
    /// ("Mcdonald's-R&r Tapah" vs "MCDONALD'S-R&R TAPAH"), so account + amount + channel + time decide.
    static func find(_ draft: TransactionDraft, in transactions: [Transaction]) -> Transaction? {
        guard draft.type == .expense,
              let amount = draft.amountSen,
              let occurredAt = draft.occurredAt,
              let accountID = draft.accountID,
              isCardChannel(source: draft.source, method: draft.paymentMethod) else { return nil }

        let logged = transactions.filter {
            $0.status == .confirmed &&
            $0.type == .expense &&
            $0.accountID == accountID &&
            $0.amountSen == amount &&
            $0.source != draft.source &&
            (isCardChannel(source: $0.source, method: $0.paymentMethod) || isUnsaid($0)) &&
            $0.occurredAt.map { abs($0.timeIntervalSince(occurredAt)) <= window } == true
        }
        // One tap the bank hasn't confirmed yet, so two equal purchases use up two taps. See `DeclinedPayment`.
        return logged.first { $0.source == .wallet && $0.paymentMethod != .card } ?? logged.first
    }

    /// A payment `AlertReader` read, whose alert doesn't say how it was paid. Only those keep their text.
    private static func isUnsaid(_ t: Transaction) -> Bool {
        t.source == .notification && t.paymentMethod == nil && t.rawNotificationText != nil
    }

    /// Wallet logs, or a bank notification that says "card payment".
    private static func isCardChannel(source: TransactionSource, method: PaymentMethod?) -> Bool {
        source == .wallet || (source == .notification && method == .card)
    }
}
