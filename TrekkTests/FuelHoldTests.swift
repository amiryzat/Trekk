import Foundation
import Testing
@testable import Trekk

/// Setel's wording is from real alerts; amounts and the bank's rows are made up.
@MainActor @Suite("Fuel hold") struct FuelHoldTests {
    let at = Date(timeIntervalSince1970: 1_800_000_000)
    static let paid = "You\u{2019}ve paid RM7.1 using your bank card and earned 6 Mesra Rewards points based on litres pumped and your membership tier. ➡️"
    static let hold = "You'll only be charged for the actual fuel you pump. Any unused amount will be returned to your debit or credit card. 😊"
    static let bank = "RM8.00 paid at SETEL using your Main Account."

    @Test func onlyTheFinalAlertHasAnAmount() {
        #expect(FuelHold.charged(Self.paid) == 710)
        #expect(FuelHold.charged("Fuelling completed! 🚀\n" + Self.paid.replacingOccurrences(of: "RM7.1", with: "RM1,250.50")) == 125_050)
        for text in [Self.hold, "RM8 is temporarily on hold\n" + Self.hold, "Celebrate with RM70 EXTRA Cashback", Self.bank] {
            #expect(FuelHold.charged(text) == nil, "\(text)")
        }
    }

    @Test(arguments: [true, false]) func eitherAlertCanComeFirst(holdFirst: Bool) throws {
        let container = try Store.container(inMemory: true)
        var time = at
        let repo = Repository(context: container.mainContext, now: { time })
        _ = try repo.createAccount(name: "Other", provider: .cash)
        let ryt = try repo.createAccount(name: "Ryt", provider: .ryt)
        func log(_ app: String, _ text: String) throws -> String {
            time += 60
            return try LogTransactionHandler.handle(appName: app, notificationText: text, repository: repo, now: time)
        }
        #expect(try log("Setel", Self.hold).hasPrefix("Skipped"))
        #expect(try repo.transactions().isEmpty)
        let steps = holdFirst ? [("Ryt Bank", Self.bank), ("Setel", Self.paid)] : [("Setel", Self.paid), ("Ryt Bank", Self.bank)]
        for (app, text) in steps { _ = try log(app, text) }

        let rows = try repo.transactions()
        let payment = try #require(rows.first { $0.status == .confirmed })
        #expect(rows.count == 2 && payment.amountSen == 710 && payment.accountID == ryt.id && payment.merchant == "Setel" && payment.extra.detected == "SETEL")
        #expect(rows.first { $0.id != payment.id }?.status == .discarded)
        #expect(try repo.balanceSen(for: ryt.id) == -710)

        // Without the bank's alert it waits, filled in, and touches nothing else.
        time += 3600
        _ = try log("Setel", Self.paid)
        let waiting = try repo.transactions().filter { $0.status == .needsReview }
        #expect(waiting.map(\.amountSen) == [710] && waiting.first?.accountID == ryt.id)
        #expect(try repo.balanceSen(for: ryt.id) == -710)
    }

    @Test func matchesOnlyItsOwnPayment() {
        func row(_ name: String, _ sen: Int, after minutes: Double, merchant: String = "SETEL") -> Trekk.Transaction {
            let t = at + minutes * 60
            return Transaction(id: UUID(stable: name), type: .expense, amountSen: sen, occurredAt: t, accountID: UUID(stable: "a"), merchant: merchant,
                               source: .notification, status: .confirmed, paymentMethod: .card, createdAt: t, updatedAt: t)
        }
        func alert(_ name: String, _ amount: String, after minutes: Double) -> Trekk.Transaction {
            let t = at + minutes * 60
            return Transaction(id: UUID(stable: name), occurredAt: t, accountID: UUID(stable: "a"), source: .notification, status: .needsReview,
                               rawNotificationText: "You've paid RM\(amount) using your bank card", reviewReason: FuelHold.waitingReason, createdAt: t, updatedAt: t)
        }
        func pairs(_ rows: [Trekk.Transaction]) -> [UUID: Int] {
            Dictionary(uniqueKeysWithValues: FuelHold.find(rows).map { ($0.payment, $0.amountSen) })
        }
        // Once corrected, a later and smaller one leaves it alone; the same alert from another phone still finds it.
        var done = row("a", 710, after: 0)
        done.reviewReason = FuelHold.doneReason
        #expect(pairs([done, alert("f", "5.00", after: 2)]).isEmpty)
        #expect(pairs([done, alert("f", "7.10", after: 2)]) == [UUID(stable: "a"): 710])
        // The bank's alert reached two phones and one of them already has the final price.
        var held = row("b", 800, after: 0)
        (done.loggedBy, held.loggedBy) = ("A", "B")
        #expect(CrossPhone.resolve(incoming: [held], existing: [done]).discard == [held.id])
        #expect(CrossPhone.resolve(incoming: [done], existing: [held]).discard == [held.id])
        held.merchant = "KEDAI UJIAN"
        #expect(CrossPhone.resolve(incoming: [held], existing: [done]).discard.isEmpty)

        let fill = alert("f", "7.10", after: 2)
        #expect(pairs([row("a", 800, after: 0), fill]) == [UUID(stable: "a"): 710])
        #expect(pairs([row("a", 800, after: 0, merchant: "KEDAI UJIAN"), fill]).isEmpty)
        #expect(pairs([row("a", 700, after: 0), fill]).isEmpty)
        #expect(pairs([row("a", 800, after: -29), fill]).isEmpty)
        #expect(pairs([row("a", 800, after: 0), fill, row("b", 5000, after: 20), alert("g", "43.21", after: 22)])
            == [UUID(stable: "a"): 710, UUID(stable: "b"): 4321])
    }
}
