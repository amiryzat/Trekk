import Foundation

/// Setel holds a round amount on the card before fuelling, and the bank reports that hold as the payment. Setel's own
/// alert afterwards has what was really charged, so it corrects the bank's row. Either alert can arrive first, so
/// Setel's waits in Review until the payment is there.
/// Ported to Android in `domain/FuelHold.kt`; change both.
enum FuelHold {
    static let waitingReason = "Setel payment. Waiting for your bank's alert."
    static let doneReason = "Final amount of a Setel payment"
    static let window: TimeInterval = 30 * 60

    struct Match: Equatable {
        /// The bank's row, which gets `amountSen`.
        var payment: UUID
        /// Setel's waiting alert.
        var alert: UUID
        var amountSen: Int
    }

    static func isSetel(appName: String) -> Bool { appName.lowercased().contains("setel") }

    /// What was charged, or nil for holds, offers and other news. From a real alert.
    static func charged(_ text: String) -> Int? {
        let text = text.replacingOccurrences(of: "\u{2019}", with: "'")
        guard let match = text.firstMatch(of: /(?i)You've paid RM\s*(\d[\d,]*(?:\.\d{1,2})?) using your bank card/),
              case .success(let sen) = Money.parse(String(match.1)), sen > 0 else { return nil }
        return sen
    }

    static func isFuel(_ t: Transaction) -> Bool {
        t.type == .expense && CategoryRules.normalizedName(t.detectedName ?? "").hasPrefix("setel")
    }

    static func find(_ transactions: [Transaction]) -> [Match] {
        var used = Set<UUID>()
        return transactions
            .filter { $0.status == .needsReview && $0.reviewReason == waitingReason && $0.occurredAt != nil }
            .sorted { ($0.occurredAt!, $0.id.uuidString) < ($1.occurredAt!, $1.id.uuidString) }
            .compactMap { alert in
                guard let sen = alert.rawNotificationText.flatMap(charged) else { return nil }
                func gap(_ t: Transaction) -> TimeInterval {
                    t.occurredAt.map { abs($0.timeIntervalSince(alert.occurredAt!)) } ?? .infinity
                }
                let payment = transactions.filter {
                    $0.status == .confirmed && !$0.extra.isBetweenPeople && isFuel($0) && ($0.source == .notification || $0.source == .wallet)
                        // One that is already corrected only matches the same alert from another phone.
                        && ($0.reviewReason == doneReason ? $0.amountSen == sen : ($0.amountSen ?? 0) >= sen) && gap($0) <= window && !used.contains($0.id)
                }.min { (gap($0), $0.id.uuidString) < (gap($1), $1.id.uuidString) }
                guard let payment else { return nil }
                used.insert(payment.id)
                return Match(payment: payment.id, alert: alert.id, amountSen: sen)
            }
    }
}
