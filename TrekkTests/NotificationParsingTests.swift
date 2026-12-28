import Foundation
import SwiftData
import Testing
@testable import Trekk

// All notification text below is synthetic test data, not from real notifications.
// Patterns are based on real anonymised samples but names and amounts are fictional.

@Suite("Ryt Bank Parser")
struct RytBankParserTests {
    @Test func sentTransfer() {
        let result = RytBankParser.parse(
            "You've sent RM25.00 to ALI BIN ABU on 01/01/2026, 12:00 PM (GMT+8) using your Main Account.")
        #expect(result == .parsed(.init(type: .expense, amountSen: 2500, merchant: "ALI BIN ABU", paymentMethod: .bankTransfer)))
    }

    @Test func payment() {
        let result = RytBankParser.parse(
            "You've paid RM8.00 to Kedai Makan Test on 01/01/2026, 10:30 AM (GMT+8) using your Main Account.")
        #expect(result == .parsed(.init(type: .expense, amountSen: 800, merchant: "Kedai Makan Test")))
    }

    @Test func cardPayment() {
        let result = RytBankParser.parse(
            "RM6.47 paid at STATION UJIAN using your Main Account.")
        #expect(result == .parsed(.init(type: .expense, amountSen: 647, merchant: "STATION UJIAN", paymentMethod: .card)))
    }

    @Test func received() {
        let result = RytBankParser.parse(
            "You've received RM100.00 from AHMAD BIN TESTING on 01/01/2026, 2:00 PM (GMT+8).")
        #expect(result == .parsed(.init(type: .income, amountSen: 10000, merchant: "AHMAD BIN TESTING", paymentMethod: .bankTransfer)))
    }

    @Test func largeAmount() {
        let result = RytBankParser.parse(
            "You've sent RM1,250.50 to SITI BINTI TEST on 15/06/2026, 3:45 PM (GMT+8) using your Main Account.")
        #expect(result == .parsed(.init(type: .expense, amountSen: 125050, merchant: "SITI BINTI TEST", paymentMethod: .bankTransfer)))
    }

    @Test func dailyInterestSkipped() {
        #expect(RytBankParser.parse("Check your account to see your new balance!") == .skip)
    }

    @Test func cashInInterestSkipped() {
        #expect(RytBankParser.parse("Cash in! Your daily interest is here! Check your account to see your new balance!") == .skip)
    }

    @Test func onHoldSkipped() {
        #expect(RytBankParser.parse("RM50.00 is on hold with KEDAI TEST from your Main Account.") == .skip)
    }

    @Test func unknownFormat() {
        #expect(RytBankParser.parse("Some completely unknown notification.") == .unrecognised)
    }

    @Test func titlePrependedStillParses() {
        let result = RytBankParser.parse(
            "Nice! Payment successful! You've paid RM12.00 to Kedai Test on 01/01/2026, 5:00 PM (GMT+8) using your Main Account.")
        #expect(result == .parsed(.init(type: .expense, amountSen: 1200, merchant: "Kedai Test")))
    }
}

@Suite("GXBank Parser")
struct GXBankParserTests {
    @Test func received() {
        let result = GXBankParser.parse("You've received RM1.00 from AHMAD BIN TESTING.")
        #expect(result == .parsed(.init(
            type: .income, amountSen: 100, merchant: "AHMAD BIN TESTING", paymentMethod: .bankTransfer)))
    }

    @Test func sentTransfer() {
        let result = GXBankParser.parse("Your transaction RM3.00 to TEST USER is successful.")
        #expect(result == .parsed(.init(
            type: .expense, amountSen: 300, merchant: "TEST USER", paymentMethod: .bankTransfer)))
    }

    @Test func unknownFormat() {
        #expect(GXBankParser.parse("Some unknown GXBank notification.") == .unrecognised)
    }
}

@Suite("Touch 'n Go Parser")
struct TNGParserTests {
    @Test func receivedTransfer() {
        let result = TNGParser.parse(
            "You've received money! TEST USER has transferred RM 1.00 to you. Tap here to check the transaction details.")
        #expect(result == .parsed(.init(
            type: .income, amountSen: 100, merchant: "TEST USER", paymentMethod: .bankTransfer)))
    }

    @Test func sentTransfer() {
        let result = TNGParser.parse("You have successfully transferred RM 1.00 to TEST USER.")
        #expect(result == .parsed(.init(
            type: .expense, amountSen: 100, merchant: "TEST USER", paymentMethod: .bankTransfer)))
    }

    @Test func unknownFormat() {
        #expect(TNGParser.parse("Some unknown TNG notification.") == .unrecognised)
    }
}

@Suite("Notification Parser")
struct NotificationParserTests {
    @Test func amountExtraction() {
        #expect(NotificationParser.extractAmountSen(from: "You paid RM12.50 at shop") == 1250)
        #expect(NotificationParser.extractAmountSen(from: "RM1,250.00 sent") == 125000)
        #expect(NotificationParser.extractAmountSen(from: "No amount here") == nil)
    }

    @Test func dispatchesToRyt() {
        let result = NotificationParser.parse(provider: .ryt,
            text: "You've sent RM10.00 to TEST PERSON on 01/01/2026, 12:00 PM (GMT+8) using your Main Account.")
        #expect(result == .parsed(.init(type: .expense, amountSen: 1000, merchant: "TEST PERSON", paymentMethod: .bankTransfer)))
    }

    @Test func unsupportedProviderReturnsUnrecognised() {
        #expect(NotificationParser.parse(provider: .tng, text: "Some text") == .unrecognised)
    }

    @Test func curlyApostropheAndSpaceAfterRM() {
        let result = RytBankParser.parse(
            "You\u{2019}ve paid RM 15.00 to Kedai Kopi Test on 01/01/2026, 10:30 AM (GMT+8) using your Main Account.")
        #expect(result == .parsed(.init(type: .expense, amountSen: 1500, merchant: "Kedai Kopi Test")))
    }

    @Test func providerDetection() {
        #expect(Provider.from(appName: "Ryt Bank") == .ryt)
        #expect(Provider.from(appName: "Touch 'n Go eWallet") == .tng)
        #expect(Provider.from(appName: "MAE") == .maybank)
        #expect(Provider.from(appName: "GXBank") == .gxbank)
        for name in ["Bank Islam", "BankIslam", "GO by Bank Islam", "BIMB"] { #expect(Provider.from(appName: name) == .bankIslam) }
        for name in ["AEON Bank", "AEONBank"] { #expect(Provider.from(appName: name) == .aeon) }
        for name in ["AEON", "AEON Wallet", "Bimba"] { #expect(Provider.from(appName: name) == nil) }
        #expect(Provider.bankIslam.rawValue == "bankIslam" && Provider.aeon.rawValue == "aeon")
        for provider in [Provider.bankIslam, .aeon] { #expect(NotificationParser.parse(provider: provider, text: "RM5.00 synthetic") == .unrecognised) }
        #expect(Provider.infer(fromNotificationText: "Your GXBank transfer...") == .gxbank)
    }
}

@Suite("Bare Amount Filter")
struct BareAmountFilterTests {
    @Test func bareAmountIsDetected() {
        #expect(NotificationFilter.isBareAmount("RM 11.80"))
        #expect(NotificationFilter.isBareAmount("RM11.80"))
        #expect(NotificationFilter.isBareAmount("RM1,250.00"))
        #expect(NotificationFilter.isBareAmount("  RM 5.00  "))
    }

    @Test func nonBareAmountPassesThrough() {
        #expect(!NotificationFilter.isBareAmount("RM11.80 paid at 99 SPEEDMART using your Main Account."))
        #expect(!NotificationFilter.isBareAmount("You've sent RM25.00 to ALI on 01/01/2026"))
        #expect(!NotificationFilter.isBareAmount(""))
        #expect(!NotificationFilter.isBareAmount("No amount here"))
    }
}

@Suite("Payment Method Detection")
struct PaymentMethodDetectorTests {
    @Test func cardDetected() {
        #expect(PaymentMethodDetector.detect("RM11.80 paid at 99 SPEEDMART using your Main Account.") == .card)
        #expect(PaymentMethodDetector.detect("Card payment completed") == .card)
    }

    @Test func qrDetected() {
        #expect(PaymentMethodDetector.detect("DuitNow QR payment RM5.00 to Kedai Test") == .qr)
        #expect(PaymentMethodDetector.detect("QR payment successful") == .qr)
    }

    @Test func bankTransferDetected() {
        #expect(PaymentMethodDetector.detect("DuitNow Transfer RM100.00 to Ali") == .bankTransfer)
        #expect(PaymentMethodDetector.detect("Instant Transfer completed") == .bankTransfer)
        #expect(PaymentMethodDetector.detect("Fund transfer to savings") == .bankTransfer)
    }

    @Test func unknownReturnsNil() {
        #expect(PaymentMethodDetector.detect("You've paid RM8.00 to Kedai Test on 01/01/2026") == nil)
    }
}

@MainActor
@Suite("Auto-Logging Handler")
struct LogTransactionHandlerTests {
    func makeRepo() throws -> Repository {
        let container = try Store.container(inMemory: true)
        let suite = "trekk.intent.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        retainedIntentContainers.append(container)
        return Repository(context: container.mainContext, defaults: defaults)
    }

    @Test func bankCardNotificationAfterApplePayLogIsSkipped() throws {
        let repo = try makeRepo()
        let acct = try repo.createAccount(name: "Ryt", provider: .ryt)
        let at = Date(timeIntervalSince1970: 1_800_000_000)
        _ = try repo.addTransaction(TransactionDraft(
            type: .expense, amountSen: 1500, occurredAt: at, accountID: acct.id,
            merchant: "Test Shop Title Case", source: .wallet))
        let text = "RM15.00 paid at TEST SHOP TITLE CASE using your Main Account."

        let msg = try LogTransactionHandler.handle(appName: "Ryt Bank", notificationText: text,
                                                   repository: repo, now: at.addingTimeInterval(30))
        #expect(msg.hasPrefix("Skipped"))
        #expect(try repo.transactions().count == 1)

        // The same purchase repeated well outside the window is a new transaction.
        _ = try LogTransactionHandler.handle(appName: "Ryt Bank", notificationText: text,
                                             repository: repo, now: at.addingTimeInterval(3600))
        #expect(try repo.transactions().count == 2)
    }

    @Test func otpIsDiscardedBeforeAnyLogging() throws {
        let repo = try makeRepo()
        _ = try repo.createAccount(name: "Ryt", provider: .ryt)
        let msg = try LogTransactionHandler.handle(
            appName: "",
            notificationText: "Your OTP code is 123456. Do not share.",
            repository: repo
        )
        #expect(msg == "Discarded: OTP/verification message")
        #expect(try repo.transactions().isEmpty)
    }

    @Test func bareAmountIsSkipped() throws {
        let repo = try makeRepo()
        _ = try repo.createAccount(name: "Ryt", provider: .ryt)
        let msg = try LogTransactionHandler.handle(
            appName: "Ryt Bank",
            notificationText: "RM 11.80",
            repository: repo
        )
        #expect(msg == "Skipped: Wallet duplicate")
        #expect(try repo.transactions().isEmpty)
    }

    @Test func parsedRytNotificationCreatesConfirmedTransaction() throws {
        let repo = try makeRepo()
        let acct = try repo.createAccount(name: "My Ryt", provider: .ryt)
        let msg = try LogTransactionHandler.handle(
            appName: "Ryt Bank",
            notificationText: "You've paid RM12.50 to Kedai Test on 01/01/2026, 10:30 AM (GMT+8) using your Main Account.",
            repository: repo
        )
        #expect(msg.contains("RM12.50"))
        let txs = try repo.transactions()
        #expect(txs.count == 1)
        #expect(txs[0].status == .confirmed)
        #expect(txs[0].source == .notification)
        #expect(txs[0].accountID == acct.id)
        #expect(txs[0].amountSen == 1250)
        #expect(txs[0].merchant == "Kedai Test")
    }

    @Test func cardPaymentHasPaymentMethod() throws {
        let repo = try makeRepo()
        _ = try repo.createAccount(name: "Ryt", provider: .ryt)
        let msg = try LogTransactionHandler.handle(
            appName: "Ryt Bank",
            notificationText: "RM11.80 paid at 99 SPEEDMART-2027 using your Main Account.",
            repository: repo
        )
        #expect(msg.contains("RM11.80"))
        let txs = try repo.transactions()
        #expect(txs.count == 1)
        #expect(txs[0].paymentMethod == .card)
    }

    @Test func fallsBackToAccountNameWhenProviderLeftAsOther() throws {
        let repo = try makeRepo()
        let acct = try repo.createAccount(name: "GXBank", provider: .other)
        let msg = try LogTransactionHandler.handle(
            appName: "GXBank",
            notificationText: "You've received RM10.00 from TEST SENDER.",
            repository: repo
        )
        #expect(msg.contains("RM10.00"))
        let txs = try repo.transactions()
        #expect(txs.count == 1)
        #expect(txs[0].accountID == acct.id)
        #expect(txs[0].type == .income)
    }

    @Test func unrecognisedNotificationCreatesReviewItem() throws {
        let repo = try makeRepo()
        let acct = try repo.createAccount(name: "TNG", provider: .tng)
        let msg = try LogTransactionHandler.handle(
            appName: "Touch 'n Go eWallet",
            notificationText: "Paid RM9.90 at Merchant Test",
            repository: repo
        )
        #expect(msg == "Logged for review (Touch 'n Go)")
        let txs = try repo.transactions()
        #expect(txs.count == 1)
        #expect(txs[0].status == .needsReview)
        #expect(txs[0].accountID == acct.id)
    }

    @Test func skippedNotificationLogsNothing() throws {
        let repo = try makeRepo()
        _ = try repo.createAccount(name: "Ryt", provider: .ryt)
        let msg = try LogTransactionHandler.handle(
            appName: "Ryt Bank",
            notificationText: "Check your account to see your new balance!",
            repository: repo
        )
        #expect(msg == "Skipped: not a transaction")
        #expect(try repo.transactions().isEmpty)
    }

    @Test func oppositeNotificationLegsBecomeOneTransfer() throws {
        let repo = try makeRepo()
        let ryt = try repo.createAccount(name: "Ryt", provider: .ryt)
        let tng = try repo.createAccount(name: "TNG", provider: .tng)
        let first = Date(timeIntervalSince1970: 1_800_000_000)

        _ = try LogTransactionHandler.handle(
            appName: "Ryt Bank",
            notificationText: "You've sent RM1.00 to TEST USER on 01/01/2026, 12:00 PM (GMT+8) using your Main Account.",
            repository: repo,
            now: first)
        _ = try LogTransactionHandler.handle(
            appName: "Touch 'n Go eWallet",
            notificationText: "You've received money! TEST USER has transferred RM 1.00 to you. Tap here to check the transaction details.",
            repository: repo,
            now: first.addingTimeInterval(60))

        let transactions = try repo.transactions()
        #expect(transactions.count == 1)
        #expect(transactions[0].type == .transfer)
        #expect(transactions[0].accountID == ryt.id)
        #expect(transactions[0].destinationAccountID == tng.id)
        #expect(Ledger.balanceSen(for: ryt, transactions: transactions) == -100)
        #expect(Ledger.balanceSen(for: tng, transactions: transactions) == 100)
        #expect(Ledger.totals(for: transactions, inMonthOf: first) == MonthTotals(spendingSen: 0, incomeSen: 0))
    }

    /// Synthetic wording: not claimed to be Bank Islam's.
    @Test(arguments: [true, false]) func anUnreadAlertAndAReadOneBecomeOneTransfer(unreadFirst: Bool) throws {
        let repo = try makeRepo()
        let ryt = try repo.createAccount(name: "Ryt", provider: .ryt)
        let islam = try repo.createAccount(name: "Bank Islam", provider: .other)
        let sent = { try LogTransactionHandler.handle(appName: "Ryt Bank",
            notificationText: "You've sent RM100.00 to TEST USER on 01/01/2026, 12:00 PM (GMT+8) using your Main Account.", repository: repo) }
        let came = { try LogTransactionHandler.handle(appName: "Bank Islam",
            notificationText: "RM100.00 has been credited to your account", repository: repo) }
        let messages = unreadFirst ? [try came(), try sent()] : [try sent(), try came()]
        #expect(messages[1] == "Transfer RM100.00 between your own accounts")

        let confirmed = try repo.transactions().filter { $0.status == .confirmed }
        #expect(confirmed.count == 1)
        #expect(confirmed.first?.type == .transfer && confirmed.first?.accountID == ryt.id && confirmed.first?.destinationAccountID == islam.id)
        #expect(try repo.reviewItems().isEmpty)
        #expect(try repo.accounts().first { $0.id == islam.id }?.provider == .other)  // left as the user set it
    }

    /// Real wording from the Android apps, with made-up names and numbers.
    @Test func maybankAndTngWording() {
        func mae(_ text: String) -> NotificationParseResult { NotificationParser.parse(provider: .maybank, text: text) }
        #expect(mae("You\u{2019}ve just received RM 1.00 in your account ending ***0000. REF: 20260101TESTMYKL010ORM00000000")
            == .parsed(.init(type: .income, amountSen: 100, merchant: nil, paymentMethod: .bankTransfer)))
        #expect(mae("Maybank2u: Scan & Pay\nSuccessful payment of RM 1,250.50 to KEDAI UJIAN SDN. BHD. REF: QR00000000.")
            == .parsed(.init(type: .expense, amountSen: 125_050, merchant: "KEDAI UJIAN SDN. BHD", paymentMethod: .qr)))
        let fpx = "Successful payment of RM1,013.50 to KEDAI UJIAN on 28 Dec 2026 10:02:55. Did not perform this transaction? Please call 03-00000000. FPX ID: 0000000000000000"
        for text in [fpx, "Maybank2u: FPX Payments\n" + fpx] {
            #expect(mae(text) == .parsed(.init(type: .expense, amountSen: 101_350, merchant: "KEDAI UJIAN", paymentMethod: .webPayment)))
        }
        for text in ["The more you transact, the more you can earn.", "Successful payment of RM 1.00 to KEDAI UJIAN.",
                     "RM 1.00 payment failed. REF: QR00000000", "Uns" + fpx.dropFirst(), "Unsuccessful payment of RM 1.00 to KEDAI UJIAN. REF: QR00000000."] { #expect(mae(text) == .unrecognised, "\(text)") }
        #expect(TNGParser.parse("RM1.00 received for AHMAD AMIRUL TESTING BIN UJIAN.")
            == .parsed(.init(type: .income, amountSen: 100, merchant: nil, paymentMethod: .qr)))
    }

    /// Scan & Pay to the user's own e-wallet is a transfer. The same payment to a shop is spending, whatever else comes in.
    @Test func qrToMyselfIsATransfer() throws {
        let repo = try makeRepo()
        let ryt = try repo.createAccount(name: "Ryt", provider: .ryt)
        let mae = try repo.createAccount(name: "Maybank", provider: .maybank)
        let tng = try repo.createAccount(name: "TNG", provider: .tng)
        var time = Date(timeIntervalSince1970: 1_800_000_000)
        func log(_ app: String, _ text: String, after seconds: TimeInterval = 5) throws {
            time += seconds
            _ = try LogTransactionHandler.handle(appName: app, notificationText: text, repository: repo, now: time)
        }
        func pay(_ who: String) throws { try log("MAE", "Successful payment of RM 1.00 to \(who). REF: QR00000000.", after: 3600) }
        let paid = "RM1.00 received for AHMAD AMIRUL TESTING BIN UJIAN."
        let received = "You\u{2019}ve just received RM 1.00 in your account ending ***0000. REF: 20260101TEST"
        func moves() throws -> [[UUID?]] {
            try repo.transactions().filter { $0.type == .transfer }.sorted { $0.occurredAt! < $1.occurredAt! }.map { [$0.accountID, $0.destinationAccountID] }
        }
        // This one teaches the user's own name.
        try log("Ryt Bank", "You've sent RM1.00 to AHMAD AMIRUL TESTING B on 01/01/2026, 12:00 PM (GMT+8) using your Main Account.")
        try log("MAE", received)
        try pay("AHMADAMIRULTESTINGBINUJIAN")
        try log("TNG eWallet", paid)
        try log("TNG eWallet", "You have successfully transferred RM 1.00 to AHMAD AMIRUL TESTING B.", after: 3600)
        try log("MAE", received)
        let expected = [[ryt.id, mae.id], [mae.id, tng.id], [tng.id, mae.id]]
        #expect(try moves() == expected)
        #expect(try repo.transactions().count == 3)
        for shop in ["KEDAI UJIAN", "AHMADAMIRUL", "AHMAD ZAKI TESTING BIN UJIAN"] {
            try pay(shop)
            try log("TNG eWallet", paid)
        }
        #expect(try moves() == expected)
        #expect(try repo.transactions().filter { $0.type == .expense && $0.paymentMethod == .qr }.count == 3)
    }
}

@MainActor private var retainedIntentContainers: [ModelContainer] = []
