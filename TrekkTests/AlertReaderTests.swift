import Foundation
import SwiftData
import Testing
@testable import Trekk

/// Alerts in a wording no parser knows, and when they were paid. Every text is made up: none is a bank's real wording.
/// `AlertReaderTest.kt` has the same cases.
struct AlertReaderTests {
    @Test func readsWhatPlainlySaysAPaymentWentThrough() {
        let cases: [(String, TransactionType, Int, String, PaymentMethod?)] = [
            ("You spent RM5.00 at KEDAI UJIAN", .expense, 500, "KEDAI UJIAN", nil),
            ("Payment successful\nRM1,234.50 to KEDAI UJIAN", .expense, 123450, "KEDAI UJIAN", nil),
            ("Successful payment of RM11.10 to GSC UJIAN on 01 Jan 2026 12:00:00. Did not perform this transaction? Please call 03-00000000. FPX ID: 0000000000000000", .expense, 1110, "GSC UJIAN", .webPayment),
            ("Paid RM9.90 at 99 KEDAI-2027 with your card. Not you? Call us", .expense, 990, "99 KEDAI-2027", .card),
            ("Purchase of MYR 5.00 at THE KEDAI UJIAN using your Visa was successful", .expense, 500, "THE KEDAI UJIAN", nil),
            ("DuitNow QR\nYou've paid RM5 to WARUNG UJIAN.", .expense, 500, "WARUNG UJIAN", .qr),
            ("Transfer of RM5.00 to ALI UJIAN is successful.", .expense, 500, "ALI UJIAN", .bankTransfer),
            ("RM5.00 successfully transferred to ALI UJIAN via DuitNow", .expense, 500, "ALI UJIAN", .bankTransfer),
            ("RM5.00 has been debited for a payment to KEDAI UJIAN, Ref 123", .expense, 500, "KEDAI UJIAN", nil),
            ("Bayaran RM5.00 kepada KEDAI UJIAN berjaya", .expense, 500, "KEDAI UJIAN", nil),
            ("Pindahan RM5.00 kepada ALI UJIAN telah berjaya", .expense, 500, "ALI UJIAN", .bankTransfer),
            ("You\u{2019}ve received RM5.00 from ALI UJIAN", .income, 500, "ALI UJIAN", .bankTransfer),
            ("DuitNow Transfer\nRM5.00 from ALI UJIAN has been credited to your account", .income, 500, "ALI UJIAN", .bankTransfer),
            ("Anda telah menerima RM5.00 daripada ALI UJIAN", .income, 500, "ALI UJIAN", .bankTransfer),
            ("You have received a payment of RM5.00 from ALI UJIAN. We will never ask for your password.", .income, 500, "ALI UJIAN", .bankTransfer),
        ]
        for (text, type, sen, name, method) in cases {
            #expect(AlertReader.read(text) == .init(type: type, amountSen: sen, merchant: name, paymentMethod: method), "\(text)")
        }
    }

    @Test func leavesEverythingElseToTheUser() {
        for text in [
            "RM5.00 to KEDAI UJIAN",
            "Payment of RM5.00 to KEDAI UJIAN",
            "Your payment of RM5.00 to KEDAI UJIAN was declined",
            "Unsuccessful payment of RM5.00 to KEDAI UJIAN",
            "Payment of RM5.00 to KEDAI UJIAN was not successful",
            "Payment of RM5.00 to KEDAI UJIAN is being processed",
            "Payment of RM5.00 to KEDAI UJIAN is pending",
            "Bayaran RM5.00 kepada KEDAI UJIAN gagal",
            "Confirm card payment of RM5.00 to KEDAI UJIAN?",
            "You paid RM5.00 to KEDAI UJIAN?",
            "You will be charged RM5.00 at KEDAI UJIAN",
            "Once paid, RM5.00 to KEDAI UJIAN",
            "Your card was charged RM5.00 at KEDAI UJIAN. The amount is on hold",
            "You spent RM5.00 at KEDAI UJIAN. Balance RM10.00",
            "You spent RM5.00 at KEDAI UJIAN. Your balance is low",
            "You've spent RM500.00 at KEDAI UJIAN this month",
            "Spend RM30 at KEDAI UJIAN",
            "Spent RM30 at KEDAI UJIAN? Win a phone",
            "You've received RM5 cashback from KEDAI UJIAN",
            "Refund of RM5.00 from KEDAI UJIAN received",
            "RM5.00 has been debited from your account",
            "RM5.00 credited to your account",
            "You have received RM5.00",
            "ALI UJIAN has sent RM5.00 to you",
            "ALI UJIAN requested RM5.00 from you",
            "ALI UJIAN has sent you RM5.00 from UJIAN BANK",
            "Reload of RM10.00 to DOMPET UJIAN successful",
            "RM5.00 transferred to account 1234567890",
            "Payment of RM5.00 to 1234 successful",
            "You've withdrawn RM50.00 at ATM UJIAN",
            "You've paid RM5.00",
            "Your statement is ready",
            "Your OTP is 123456. RM5.00 paid at KEDAI UJIAN",
            "Your bill of RM5.00 to KEDAI UJIAN is due, not paid",
            "Your payment limit of RM5.00 to KEDAI UJIAN was successful",
        ] { #expect(AlertReader.read(text) == nil, "\(text)") }
    }

    /// An alert that comes after the phone was offline is filed at the time it says.
    @Test func aLateAlertKeepsItsOwnTime() throws {
        func at(_ day: Int, _ hour: Int, _ minute: Int, _ second: Int = 0) throws -> Date {
            try #require(Ledger.calendar.date(from: DateComponents(year: 2026, month: 1, day: day, hour: hour, minute: minute, second: second)))
        }
        let arrived = try at(3, 12, 0)
        #expect(AlertReader.time("You've paid RM5.00 to KEDAI UJIAN on 02/01/2026, 10:05 PM (GMT+8) using your Main Account.", arrived: arrived) == (try at(2, 22, 5, 0)))
        #expect(AlertReader.time("Payment on 02 Jan 2026 09:02:55. FPX ID: 0", arrived: arrived) == (try at(2, 9, 2, 55)))
        #expect(AlertReader.time("RM 1.00 on 02 Jan 2026, 12:38:36 AM.", arrived: arrived) == (try at(2, 0, 38, 36)))
        #expect(AlertReader.time("RM 1.00 on 2026-01-02T20:25:19.846.", arrived: arrived) == (try at(2, 20, 25, 19)))
        #expect(AlertReader.time("pada 2 Januari 2026 12:30 PM", arrived: arrived) == (try at(2, 12, 30, 0)))
        for text in [
            "You've paid RM5.00 to KEDAI UJIAN",
            "RM5.00 on 03/01/2026, 11:57 AM",
            "RM5.00 on 03/01/2026, 12:30 PM",
            "RM5.00 on 01/06/2025, 10:00 AM",
            "RM5.00 on 28/13/2025, 10:00 AM",
            "RM5.00 on 31/02/2026, 10:00 AM",
            "RM5.00 on 02/01/2026",
            "RM5.00 on 02/01/2026, 25:00",
        ] { #expect(AlertReader.time(text, arrived: arrived) == arrived, "\(text)") }
    }

    @MainActor private func repository() throws -> (ModelContainer, Repository) {
        let container = try Store.container(inMemory: true)
        let repo = Repository(context: container.mainContext, defaults: try #require(UserDefaults(suiteName: "trekk.reader.\(UUID())")))
        try repo.seedDefaultCategoriesIfNeeded()
        return (container, repo)
    }

    @MainActor @Test func aNewWordingIsRecordedAtOnceUntilTheUserDeletesOne() throws {
        let (container, repo) = try repository()
        let bank = try repo.createAccount(name: "Synthetic", provider: .bankIslam)
        func post(_ text: String) throws -> String { try LogTransactionHandler.handle(appName: "Bank Islam", notificationText: text, repository: repo) }

        #expect(try post("You spent RM5.00 at KEDAI UJIAN") == "Logged RM5.00 — Kedai Ujian")
        let row = try #require(try repo.transactions().first)
        #expect(row.status == .confirmed && row.type == .expense && row.amountSen == 500 && row.accountID == bank.id && row.reviewReason == nil)
        #expect(row.updatedAt == row.createdAt)  // the on-device model may still find its category
        #expect(try post("You spent RM5.00 at KEDAI UJIAN").hasPrefix("Logged for review"))  // perhaps the same one again
        try repo.discardReviewItem(id: #require(try repo.reviewItems().first).id)
        try repo.deleteTransaction(id: row.id)
        #expect(try post("You spent RM7.00 at KEDAI UJIAN").hasPrefix("Logged for review"))
        withExtendedLifetime(container) {}
    }

    @MainActor @Test func aNewWordingStillPairsAsATransfer() throws {
        let (container, repo) = try repository()
        let islam = try repo.createAccount(name: "Synthetic", provider: .bankIslam), gx = try repo.createAccount(name: "Synthetic two", provider: .gxbank)
        _ = try LogTransactionHandler.handle(appName: "Bank Islam", notificationText: "Transfer of RM5.00 to ALI UJIAN is successful.", repository: repo)
        _ = try LogTransactionHandler.handle(appName: "GXBank", notificationText: "You've received RM5.00 from ALI UJIAN.", repository: repo)
        let rows = try repo.transactions().filter { $0.status == .confirmed }
        #expect(rows.map(\.type) == [.transfer] && rows.first?.accountID == islam.id && rows.first?.destinationAccountID == gx.id)
        withExtendedLifetime(container) {}
    }

    @MainActor @Test func anApplePayTapIsNotCountedTwice() throws {
        let (container, repo) = try repository()
        try repo.createAccount(name: "Synthetic", provider: .gxbank)
        _ = try LogTransactionHandler.handle(appName: "GXBank", notificationText: "You spent RM5.00 at KEDAI UJIAN", repository: repo)
        #expect(try LogApplePayIntent.handle(amount: "5.00", merchant: "Kedai Ujian", card: "", repository: repo).hasPrefix("Skipped"))
        #expect(try repo.transactions().count == 1)
        withExtendedLifetime(container) {}
    }

    /// The other bank's alert was read hours ago; this one waited until the phone was online again.
    @MainActor @Test func aLateAlertIsFiledAndPairedAtItsOwnTime() throws {
        let (container, repo) = try repository()
        try repo.createAccount(name: "Synthetic", provider: .ryt)
        try repo.createAccount(name: "Synthetic two", provider: .gxbank)
        let paid = try #require(Ledger.calendar.date(from: DateComponents(year: 2026, month: 1, day: 2, hour: 22, minute: 5)))
        _ = try LogTransactionHandler.handle(appName: "GXBank", notificationText: "You've received RM5.00 from ALI UJIAN.", repository: repo, now: paid.addingTimeInterval(20))
        _ = try LogTransactionHandler.handle(appName: "Ryt Bank", notificationText: "You've sent RM5.00 to ALI UJIAN on 02/01/2026, 10:05 PM (GMT+8) using your Main Account.",
                                             repository: repo, now: paid.addingTimeInterval(4 * 3600))
        let rows = try repo.transactions()
        #expect(rows.map(\.type) == [.transfer] && rows.first?.occurredAt == paid)
        withExtendedLifetime(container) {}
    }

    /// What an older version put away as an advert counts once a parser knows the wording. Only then.
    @MainActor @Test func alertsThatWerePutAwayAreReadAgain() throws {
        let (container, repo) = try repository()
        let mae = try repo.createAccount(name: "Synthetic", provider: .maybank)
        func putAway(_ text: String, _ reason: String) throws { try repo.addReviewItem(accountID: mae.id, source: .notification, reason: reason, rawText: text, status: .discarded) }
        try putAway("Successful payment of RM11.10 to GSC UJIAN on 01 Jan 2026 12:00:00.", AlertNoise.advert)
        try putAway("Successful payment of RM12.10 to GSC UJIAN on 01 Jan 2026 12:00:00.", "Unrecognised Maybank notification")  // dismissed by the user
        try putAway("You spent RM13.10 at KEDAI UJIAN", AlertNoise.dismissed)
        LogTransactionHandler.lookBack(repo)
        #expect(try repo.transactions().filter { $0.status == .confirmed }.map(\.amountSen) == [1110])
        withExtendedLifetime(container) {}
    }
}
