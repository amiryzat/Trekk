import Foundation
import SwiftData
import Testing
@testable import Trekk

/// The same cases as AlertNoiseTest.kt. Every text is made up: none is a bank's real wording.
@Suite("Alerts that are no payments")
struct AlertNoiseTests {
    private func row(_ text: String, _ status: TransactionStatus, _ reason: String? = "Unrecognised Test notification") -> Trekk.Transaction {
        let at = Date(timeIntervalSince1970: 1)
        return Transaction(id: UUID(), accountID: UUID(), source: .notification, status: status, rawNotificationText: text, reviewReason: reason, createdAt: at, updatedAt: at)
    }
    private func reason(_ text: String, _ past: Trekk.Transaction...) -> String? { AlertNoise.reason(text, past: past) }

    private let payments = [
        "You spent RM5.00 at KEDAI UJIAN", "RM5.00 was debited from your account for FREE GIFT SHOP", "Payment of RM5.00 to WIN WIN MART",
        "Purchase of RM5.00 at KEDAI UJIAN with your card", "Your card was charged RM5.00 by OFFER HOUSE", "You've withdrawn RM50.00. Tap to see your balance", "RM5.00 received from ALI UJIAN",
        "You have received RM5.00 cashback", "Refund of RM5.00 from KEDAI UJIAN", "Reload of RM10.00 completed", "Your payment of RM5.00 was declined", "Transfer unsuccessful: RM5.00 to ALI UJIAN",
        "Money in: RM5.00 credited. Earn more with us", "Bayaran RM5.00 kepada KEDAI PERCUMA berjaya", "Anda telah menerima RM5.00", "RM5.00 dikreditkan ke akaun anda", "Pengeluaran sebanyak RM50.00",
        "Duit masuk RM5.00", "RM5.00 to KEDAI UJIAN", "Your bill of RM50.00 is due tomorrow", "Transaction amounting to RM5.00 on 1 Jan", "RM5.00 paid with DuitNow at KEDAI UJIAN", "Paid RM5.00 at GIFT SHOP", "Payment RM5.00 to GIFT SHOP", "RM5.00 was used at GIFT SHOP", "Card purchase RM5.00, FREE MARKET"]

    @Test func aPaymentAlwaysReachesReview() { for text in payments { #expect(reason(text) == nil, "\(text)") } }

    @Test func advertsAndNoticesDoNot() {
        for text in [
        "Get RM3 OFF your next ride", "Spend min RM30 and win a phone", "Just RM9 with code: UJIAN9", "Save from RM100 at 3.5% p.a. Tap to learn more", "Refer a friend, earn RM10",
        "Buy now with a min purchase of RM50 and claim your voucher", "Baucar RM5 percuma untuk anda", "Menang hadiah sehingga RM1,000", "Upgrade now, plans from RM5 a month", "Coffee for just RM5 today", "Ride home, code:UJIAN RM5"] { #expect(reason(text) == AlertNoise.advert, "\(text)") }
        for text in ["Your statement is ready", "Never share your password", "Up to 70% off everything", "Pay easily with your phone"] { #expect(reason(text) == AlertNoise.noAmount, "\(text)") }
        for text in ["Confirm card payment of RM5.00 to KEDAI UJIAN?", "Test Bank\nApprove RM5.00 to KEDAI UJIAN?", "Sahkan pembayaran RM5.00 kepada KEDAI UJIAN?"] { #expect(reason(text) == AlertNoise.question, "\(text)") }
    }

    @Test func learnsFromWhatTheUserDismisses() {
        let news = "Your plan renews on 3 May for RM5.00 a month", next = "Your plan renews on 9 June for RM7.00 a month"
        #expect(reason(next) == nil)
        #expect(reason(next, row(news, .discarded)) == AlertNoise.dismissed)
        #expect(reason(next, row(news, .discarded, OwnTransfers.aiReason)) == AlertNoise.dismissed)
        #expect(reason(next, row(news, .needsReview)) == nil)
        #expect(reason(next, row(news, .discarded, "Other half of a transfer")) == nil)
        for text in payments where text != "RM5.00 to KEDAI UJIAN" && !text.contains("due") && !text.contains("Duit") {
            #expect(reason(text, row(text, .discarded)) == nil, "\(text)")
        }
    }

    @Test func whatTheUserKeepsStays() {
        let points = "You could earn RM5.00 from your savings pot this week"
        #expect(reason(points) == AlertNoise.advert)
        #expect(reason(points.replacingOccurrences(of: "5.00", with: "9.00"), row(points, .needsReview, AlertNoise.kept)) == nil)
        #expect(reason(points, row(points, .confirmed)) == nil)
    }

    @MainActor @Test func advertsArePutAwayAndDismissingTeaches() throws {
        let container = try Store.container(inMemory: true)
        let repo = Repository(context: container.mainContext, defaults: try #require(UserDefaults(suiteName: "trekk.noise.\(UUID())")))
        try repo.createAccount(name: "Synthetic", provider: .bankIslam)
        func post(_ text: String) throws -> String { try LogTransactionHandler.handle(appName: "Bank Islam", notificationText: text, repository: repo) }
        func row(_ text: String) throws -> Trekk.Transaction? { try repo.transactions().first { $0.rawNotificationText == text } }

        #expect(try post("Get RM3 OFF your next ride") == "Skipped: not a payment")
        #expect(try post("Your statement is ready") == "Skipped: not a payment")
        #expect(try repo.transactions().count == 1)  // a notice without an amount isn't stored
        #expect(try row("Get RM3 OFF your next ride")?.reviewReason == AlertNoise.advert)

        for text in ["RM5.00 was debited at KEDAI UJIAN. Balance RM9.00", "Your plan renews on 3 May for RM5.00 a month", "Your plan renews on 1 April for RM5.00 a month"] {
            #expect(try post(text).hasPrefix("Logged for review"))
        }
        try repo.discardReviewItem(id: #require(try row("Your plan renews on 3 May for RM5.00 a month")).id)
        #expect(try repo.reviewItems().map(\.rawNotificationText) == ["RM5.00 was debited at KEDAI UJIAN. Balance RM9.00"])  // ones like it go too
        #expect(try post("Your plan renews on 9 June for RM7.00 a month") == "Skipped: not a payment")

        let advert = try #require(try row("Get RM3 OFF your next ride"))
        try repo.keepAlert(id: advert.id)
        try repo.filterReview()
        #expect(try repo.reviewItems().contains { $0.id == advert.id })  // the user has the last word
        #expect(try post("Get RM4 OFF your next ride").hasPrefix("Logged for review"))
        #expect(try repo.transactions().allSatisfy { $0.status != .confirmed })
        withExtendedLifetime(container) {}
    }

    /// An alert that waited until an update knew its wording. Rows are put there as an older version left them.
    @MainActor @Test func waitingAlertsAreRecordedOnceTheirWordingIsKnown() throws {
        let container = try Store.container(inMemory: true)
        let repo = Repository(context: container.mainContext, defaults: try #require(UserDefaults(suiteName: "trekk.waiting.\(UUID())")))
        try repo.seedDefaultCategoriesIfNeeded()
        let mae = try repo.createAccount(name: "Synthetic", provider: .maybank)
        let ryt = try repo.createAccount(name: "Synthetic two", provider: .ryt)
        func wait(_ amount: String, said: String = "Successful", reason: String = "Unrecognised Maybank notification") throws -> UUID {
            try repo.addReviewItem(accountID: mae.id, source: .notification, reason: reason, rawText: "Maybank2u: FPX Payments\n\(said) payment of RM\(amount) to GSC UJIAN on 01 Jan 2026 12:00:00. Did not perform this transaction? FPX ID: 0000000000000000").id
        }
        let new = try wait("11.10"), twins = [try wait("2.00"), try wait("2.00")], ai = try wait("3.00", reason: OwnTransfers.aiReason)
        let typed = try wait("4.00"), failed = try wait("5.00", said: "Unsuccessful")
        // Money that came in for it isn't the payment.
        try repo.addTransaction(TransactionDraft(type: .transfer, amountSen: 1110, occurredAt: .now, accountID: ryt.id, destinationAccountID: mae.id))
        try repo.addTransaction(TransactionDraft(type: .expense, amountSen: 400, occurredAt: .now, accountID: mae.id))
        for _ in 1...2 {
            try repo.pairOwnTransfers()
            try repo.readReview()
            try repo.filterReview()
        }

        #expect(Set(try repo.reviewItems().map(\.id)) == [typed, failed])
        for (id, sen) in [(new, 1110), (twins[0], 200), (twins[1], 200), (ai, 300)] {
            let t = try #require(try repo.transactions().first { $0.id == id })
            #expect(t.status == .confirmed && t.type == .expense && t.amountSen == sen && t.extra.detected == "GSC UJIAN")
            #expect(t.paymentMethod == .webPayment && t.accountID == mae.id && t.reviewReason == nil)
            #expect(try repo.categories().first { $0.id == t.categoryID }?.name == "Life & Entertainment")
        }
        #expect(try repo.transactions().filter { $0.type == .transfer }.count == 1)
        withExtendedLifetime(container) {}
    }
}
