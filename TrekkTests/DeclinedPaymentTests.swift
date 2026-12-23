import Foundation
import Testing
@testable import Trekk

/// Wallet's wording is real; shops and amounts are made up.
@MainActor @Suite("Declined payment") struct DeclinedPaymentTests {
    enum Step { case tap, otherCard, declined, bank }

    @Test func onlyWalletsDeclinedAlert() {
        #expect(DeclinedPayment.amount("Declined • RM 3.00") == 300)
        #expect(DeclinedPayment.amount("Ryt Bank\nKedai Ujian, Ipoh, Perak\nDeclined • RM 1,250.50") == 125_050)
        for text in ["RM 3.00", "RM3.00 paid at DECLINED CAFE using your Main Account.", "Your payment of RM3.00 was declined"] {
            #expect(DeclinedPayment.amount(text) == nil, "\(text)")
        }
    }

    /// Two declined taps, then one that worked. Shortcuts can run these in any order.
    @Test(arguments: [
        [.tap, .declined, .tap, .declined, .tap, .bank],
        [.declined, .tap, .declined, .tap, .bank, .tap],
        [.tap, .tap, .bank, .tap, .declined, .declined],
        [.tap, .tap, .tap, .bank, .declined, .declined],
        [.bank, .tap, .tap, .tap, .declined, .declined],
        [.declined, .declined, .bank, .tap, .tap, .tap],
    ] as [[Step]]) func countsTheOneThatWorked(steps: [Step]) throws {
        #expect(try spent(steps) == [300])
    }

    /// The bank's alert is skipped as a repeat of a tap, so that tap must survive a late "Declined".
    @Test func whatTheBankConfirmedStays() throws {
        #expect(try spent([.tap, .bank, .declined]) == [300], "declined, then paid with the physical card")
        #expect(try spent([.tap, .otherCard, .declined, .bank]) == [300], "declined on one card, paid with another")
    }

    @Test func otherPaymentsStay() throws {
        #expect(try spent([.tap, .declined]) == [])
        #expect(try spent([.declined, .tap]) == [])
        #expect(try spent([.tap, .bank, .tap, .bank]).count == 2, "two real purchases")
        #expect(try spent([.declined, .tap], other: 400) == [400])
        #expect(try spent([.tap, .declined], gap: 400) == [300], "too far apart")
    }

    private func spent(_ steps: [Step], other: Int = 300, gap: TimeInterval = 10) throws -> [Int] {
        let container = try Store.container(inMemory: true)
        var time = Date(timeIntervalSince1970: 1_800_000_000)
        let repo = Repository(context: container.mainContext, now: { time })
        _ = try repo.createAccount(name: "Cash", provider: .cash)
        let ryt = try repo.createAccount(name: "Ryt", provider: .ryt)
        for step in steps {
            time += gap
            switch step {
            case .tap: _ = try LogApplePayIntent.handle(amount: Money.plain(other), merchant: "Kedai Ujian", card: steps.contains(.otherCard) ? "Cash" : "Ryt Bank", repository: repo, now: time)
            case .otherCard: _ = try LogApplePayIntent.handle(amount: "3.00", merchant: "Kedai Ujian", card: "Ryt Bank", repository: repo, now: time)
            case .declined: _ = try LogTransactionHandler.handle(appName: "Wallet", notificationText: "Declined • RM 3.00", repository: repo, now: time)
            case .bank: _ = try LogTransactionHandler.handle(appName: "Ryt Bank", notificationText: "RM3.00 paid at KEDAI UJIAN using your Main Account.", repository: repo, now: time)
            }
        }
        let rows = try repo.transactions()
        #expect(!rows.contains { $0.status == .needsReview })
        let counted = rows.filter { $0.status == .confirmed }
        #expect(try repo.balanceSen(for: ryt.id) == -counted.compactMap(\.amountSen).reduce(0, +))
        return counted.compactMap(\.amountSen)
    }
}
