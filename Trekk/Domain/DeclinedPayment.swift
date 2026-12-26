import Foundation

/// The Shortcuts Wallet trigger also runs for a declined tap, with the same card, shop and amount as a real one, and
/// says nothing about it. Wallet's own notification does ("Declined • RM 3.00"), so each of those cancels one tap.
/// Either can arrive first. iPhone only: Android has no Wallet trigger.
enum DeclinedPayment {
    /// Wallet's alert while its tap isn't logged yet. Hidden, because there is nothing for the user to do.
    static let waitingReason = "Declined payment"
    static let usedReason = "Declined payment, already removed"
    static let removedReason = "The card was declined"
    // As for `CardPaymentDuplicate`: Shortcuts can delay each automation by a minute or two.
    static let window = CardPaymentDuplicate.window

    struct Match: Equatable {
        var payment: UUID
        var alert: UUID
    }

    /// The amount in Wallet's notification, from a real one. Nil for everything else.
    static func amount(_ text: String) -> Int? {
        guard let match = text.firstMatch(of: /(?i)\bdeclined\s*[•·]\s*RM\s*(\d[\d,]*(?:\.\d{1,2})?)/),
              case .success(let sen) = Money.parse(String(match.1)), sen > 0 else { return nil }
        return sen
    }

    /// Wallet's alert may not name the card, so amount and time decide. Of several equal taps the first goes, because
    /// the one that worked comes last. Never one the bank has confirmed (`Repository.isDuplicateCardPayment`).
    static func find(_ transactions: [Transaction]) -> [Match] {
        var used = Set<UUID>()
        return transactions
            .filter { $0.status == .discarded && $0.reviewReason == waitingReason && $0.occurredAt != nil }
            .sorted { ($0.occurredAt!, $0.id.uuidString) < ($1.occurredAt!, $1.id.uuidString) }
            .compactMap { alert in
                guard let sen = alert.rawNotificationText.flatMap(amount) else { return nil }
                func gap(_ t: Transaction) -> TimeInterval {
                    t.occurredAt.map { abs($0.timeIntervalSince(alert.occurredAt!)) } ?? .infinity
                }
                let payment = transactions.filter {
                    $0.status == .confirmed && $0.extra.groupID == nil && $0.type == .expense && $0.source == .wallet && $0.paymentMethod != .card && $0.amountSen == sen
                        && $0.payLaterPurchaseID == nil && $0.subscriptionPayment == nil && gap($0) <= window && !used.contains($0.id)
                }.min { ($0.occurredAt!, $0.id.uuidString) < ($1.occurredAt!, $1.id.uuidString) }
                guard let payment else { return nil }
                used.insert(payment.id)
                return Match(payment: payment.id, alert: alert.id)
            }
    }
}
