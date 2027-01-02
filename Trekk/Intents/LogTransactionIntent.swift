import AppIntents
import SwiftData
import UserNotifications

struct LogTransactionIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Bank Alert"
    static let description = IntentDescription("Log a bank notification as a transaction in Trekk.")

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$notificationText) from \(\.$appName)")
    }

    @Parameter(title: "App", default: "")
    var appName: String

    @Parameter(title: "Notification Text", default: "")
    var notificationText: String

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let repo = Spaces.shared.current
        let result = try LogTransactionHandler.handle(
            appName: appName,
            notificationText: notificationText,
            repository: repo
        )
        // The transaction is already saved and confirmed; this only fills in its category.
        BudgetAlerts.check(repo)
        await AICategorizer.run(repo, limit: 3)
        BudgetAlerts.check(repo)  // the category may have its own budget
        return .result(value: result)
    }
}

@MainActor
enum LogTransactionHandler {
    static func handle(
        appName: String,
        notificationText: String,
        repository: Repository,
        now: Date = Date()
    ) throws -> String {
        let receivedApp = appName.trimmingCharacters(in: .whitespacesAndNewlines)
        let receivedText = notificationText.trimmingCharacters(in: .whitespacesAndNewlines)

        // Security gate: always check for OTP/TAC before any parsing, logging, or error output.
        if !receivedText.isEmpty && NotificationFilter.isOTP(receivedText) {
            return "Discarded: OTP/verification message"
        }

        if receivedText.isEmpty {
            return "No notification text received."
        }

        if NotificationFilter.isBareAmount(receivedText) {
            return "Skipped: Wallet duplicate"
        }

        if let sen = DeclinedPayment.amount(receivedText) { return try declined(sen, receivedText, repository) }

        if FuelHold.isSetel(appName: receivedApp) { return try fuel(receivedText, repository) }

        let provider: Provider
        if let fromApp = Provider.from(appName: receivedApp) {
            provider = fromApp
        } else if receivedApp.isEmpty, let inferred = Provider.infer(fromNotificationText: receivedText) {
            provider = inferred
        } else {
            return receivedApp.isEmpty ? "Unknown bank app." : "Unknown app: \(receivedApp)"
        }

        let accounts = try repository.accounts()
        guard let account = accounts.first(where: { $0.provider == provider })
                ?? accounts.first(where: { Provider.from(appName: $0.name) == provider }) else {
            return "No \(provider.displayName) account in Trekk. Create one first."
        }

        let paidAt = AlertReader.time(receivedText, arrived: now)
        switch NotificationParser.parse(provider: provider, text: receivedText) {
        case .skip:
            return "Skipped: not a transaction"

        case .unrecognised:
            let noise = AlertNoise.reason(receivedText, past: try repository.transactions())
            if noise == AlertNoise.noAmount { return "Skipped: not a payment" }  // no payment alert comes without one, so it isn't kept either
            let item = try repository.addReviewItem(
                accountID: account.id, source: .notification,
                reason: noise ?? "Unrecognised \(provider.displayName) notification",
                rawText: receivedText, status: noise == nil ? .needsReview : .discarded, occurredAt: paidAt)
            if noise != nil { return "Skipped: not a payment" }
            if let transfer = pairedTransfer(item.id, repository) { return transfer }
            if let read = try? repository.readReview(only: item.id).first {
                if let settled = settledFuel(read.id, repository) { return settled }
                return confirm(read, account.name, ticked: tick(read.id, repository), isPayback: isPayback(read.id, repository))
            }
            return "Logged for review (\(provider.displayName))"

        case .parsed(let parsed):
            let draft = TransactionDraft(
                type: parsed.type, amountSen: parsed.amountSen,
                occurredAt: paidAt, accountID: account.id,
                merchant: parsed.merchant, source: .notification,
                paymentMethod: parsed.paymentMethod)
            if try repository.isDuplicateCardPayment(draft) { return "Skipped: duplicate of an Apple Pay log" }
            let transaction = try repository.addNotificationTransaction(draft, rawText: receivedText)
            if transaction.status == .needsReview {
                return "Logged for review (possible transfer)"
            }
            if transaction.type == .transfer { return confirmTransfer(transaction, repository) }
            if let transfer = pairedTransfer(transaction.id, repository) { return transfer }
            if let settled = settledFuel(transaction.id, repository) { return settled }
            return confirm(transaction, account.name, provider, ticked: tick(transaction.id, repository), isPayback: isPayback(transaction.id, repository))
        }
    }

    /// Ticks what the payment covered, and says how many instalments that was.
    private static func tick(_ id: UUID, _ repository: Repository) -> Int {
        (try? repository.combinePlanPayments())?.first { $0.payment == id }?.parts.count ?? 0
    }

    /// Links what surely paid somebody back, and says whether this payment did.
    private static func isPayback(_ id: UUID, _ repository: Repository) -> Bool { (try? repository.matchPaybacks())?.contains(id) == true }

    private static func confirm(_ payment: Transaction, _ account: String, _ provider: Provider? = nil, ticked: Int = 0, isPayback: Bool = false) -> String {
        let who = payment.merchant ?? provider?.displayName ?? account
        TrekkNotification.post(amountSen: payment.amountSen ?? 0, counterparty: who, accountName: account, ticked: ticked, isPayback: isPayback)
        return "Logged \(Money.format(payment.amountSen ?? 0)) — \(who)"
    }

    /// Right after an update, which may have taught Trekk new wordings: the alerts it couldn't read are read again.
    static func lookBack(_ repository: Repository) {
        _ = try? repository.pairOwnTransfers()
        let read = (try? repository.readReview()) ?? []
        _ = try? repository.settleFuelHolds()
        _ = try? repository.combinePlanPayments()
        let paybacks = (try? repository.matchPaybacks()) ?? []
        for id in read.map(\.id) {
            guard let t = (try? repository.transactions())?.first(where: { $0.id == id }) else { continue }
            _ = confirm(t, (try? repository.accounts())?.first { $0.id == t.accountID }?.name ?? "", isPayback: paybacks.contains(id))
        }
        if !read.isEmpty { BudgetAlerts.check(repository) }
    }

    /// Wallet's notification for a tap that didn't go through. Its Apple Pay log may come before or after.
    private static func declined(_ sen: Int, _ text: String, _ repository: Repository) throws -> String {
        guard let accountID = try repository.accounts().first?.id else { return "No account in Trekk. Create one first." }
        let alert = try repository.addReviewItem(accountID: accountID, source: .notification, reason: DeclinedPayment.waitingReason,
                                                 rawText: text, status: .discarded)
        if let match = try repository.removeDeclinedPayments().first(where: { $0.alert == alert.id }),
           let payment = try repository.transactions().first(where: { $0.id == match.payment }) {
            let account = try repository.accounts().first { $0.id == payment.accountID }?.name
            TrekkNotification.post(title: "Declined, removed RM \(Money.format(sen).dropFirst(2))",
                                   body: [payment.merchant, account].compactMap { $0 }.joined(separator: " · "))
        }
        return "Skipped: declined payment"
    }

    /// Setel's alert has the final price; the bank's had the amount on hold. See `FuelHold`.
    private static func fuel(_ text: String, _ repository: Repository) throws -> String {
        guard let sen = FuelHold.charged(text) else { return "Skipped: not a transaction" }
        // Which card Setel charged isn't in the alert. The bank's row knows; until then, the account used last time.
        let last = try repository.transactions().filter { CategoryRules.merchantKey($0.detectedName) == CategoryRules.merchantKey("Setel") && $0.accountID != nil }
            .max { $0.createdAt < $1.createdAt }?.accountID
        guard let accountID = try last ?? repository.accounts().first?.id else { return "No account in Trekk. Create one first." }
        let item = try repository.addReviewItem(accountID: accountID, source: .notification, reason: FuelHold.waitingReason,
                                                rawText: text, type: .expense, amountSen: sen, merchant: "Setel")
        return settledFuel(item.id, repository) ?? "Logged for review (Setel)"
    }

    /// Says so when the row or alert just saved was one half of a fuel payment.
    private static func settledFuel(_ id: UUID, _ repository: Repository) -> String? {
        guard let match = try? repository.settleFuelHolds().first(where: { $0.payment == id || $0.alert == id }),
              let payment = try? repository.transactions().first(where: { $0.id == match.payment }) else { return nil }
        TrekkNotification.post(amountSen: match.amountSen, counterparty: payment.merchant ?? "Setel",
                               accountName: (try? repository.accounts())?.first { $0.id == payment.accountID }?.name ?? "")
        return "Logged \(Money.format(match.amountSen)) — \(payment.merchant ?? "Setel")"
    }

    /// The alert is saved by now, so a failure here only means pairing happens later.
    private static func pairedTransfer(_ id: UUID, _ repository: Repository) -> String? {
        guard let pair = try? repository.pairOwnTransfers().first(where: { $0.keep == id || $0.remove == id }),
              let transfer = try? repository.transactions().first(where: { $0.id == pair.keep }) else { return nil }
        return confirmTransfer(transfer, repository)
    }

    private static func confirmTransfer(_ transfer: Transaction, _ repository: Repository) -> String {
        let accounts = (try? repository.accounts()) ?? []
        func name(_ id: UUID?) -> String { accounts.first { $0.id == id }?.name ?? "" }
        let amount = Money.format(transfer.amountSen ?? 0)
        TrekkNotification.post(title: "Saved as a transfer ✓ RM \(amount.dropFirst(2))",
                               body: "\(name(transfer.accountID)) → \(name(transfer.destinationAccountID))")
        return "Transfer \(amount) between your own accounts"
    }
}

enum TrekkNotification {
    static func post(amountSen: Int, counterparty: String, accountName: String, ticked: Int = 0, isPayback: Bool = false) {
        let paid = ticked == 0 ? "" : " · \(ticked) instalment\(ticked == 1 ? "" : "s") marked paid"
        post(title: "Logged RM \(Money.format(amountSen).dropFirst(2))", body: "\(counterparty) · \(accountName)\(paid)\(isPayback ? " · added to Paybacks" : "")")
    }

    static func post(title: String, body: String, identifier: String = UUID().uuidString) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    /// Once for each new build. iOS doesn't tell an app that it was updated, so `install-iphone.sh` starts Trekk in the background.
    /// iOS shows nothing when the user has already opened it. A renewal installs the same build and stays quiet.
    /// Returns whether there is a new build.
    static func saysUpdated(on device: UserDefaults) -> Bool {
        let key = "trekk.build"
        guard let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String,
              let number = Int(build), number > (device.string(forKey: key).flatMap(Int.init) ?? 0) else { return false }
        device.set(build, forKey: key)
        post(title: "Trekk updated", body: "Build \(build) is ready to use.", identifier: "trekk.updated")
        return true
    }

    static func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }
}

struct LogApplePayIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Expense"
    static let description = IntentDescription("Log an Apple Pay expense in Trekk.")

    static var parameterSummary: some ParameterSummary {
        Summary("Log expense of RM \(\.$amount) at \(\.$merchant)")
    }

    @Parameter(title: "Amount (RM)", default: "")
    var amount: String

    @Parameter(title: "Name / Shop", default: "")
    var merchant: String

    @Parameter(title: "Card", default: "")
    var card: String

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let repo = Spaces.shared.current
        let result = try Self.handle(amount: amount, merchant: merchant, card: card, repository: repo)
        BudgetAlerts.check(repo)
        await AICategorizer.run(repo, limit: 3)
        BudgetAlerts.check(repo)  // the category may have its own budget
        return .result(value: result)
    }

    @MainActor
    static func handle(amount: String, merchant: String, card: String, repository: Repository, now: Date = Date()) throws -> String {
        let trimmedAmount = amount.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedMerchant = merchant.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmedAmount.isEmpty else { return "No amount received." }

        guard case .success(let sen) = Money.parse(trimmedAmount), sen > 0 else {
            return "Could not parse amount: \(trimmedAmount)"
        }

        let accounts = try repository.accounts()
        let account: Account
        let trimmedCard = card.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedCard.isEmpty,
           let matched = accounts.first(where: { trimmedCard.localizedCaseInsensitiveContains($0.name) }) {
            account = matched
        } else if let first = accounts.first {
            account = first
        } else {
            return "No account in Trekk. Create one first."
        }

        let draft = TransactionDraft(
            type: .expense, amountSen: sen,
            occurredAt: now, accountID: account.id,
            merchant: trimmedMerchant.isEmpty ? nil : trimmedMerchant,
            source: .wallet)
        if try repository.isDuplicateCardPayment(draft) { return "Skipped: duplicate of a bank notification" }
        let transaction = try repository.addTransaction(draft, automaticallyCategorize: true)
        if (try? repository.removeDeclinedPayments())?.contains(where: { $0.payment == transaction.id }) == true { return "Skipped: declined payment" }
        let msg = "Logged \(Money.format(sen)) — \(transaction.merchant ?? account.name)"
        TrekkNotification.post(
            amountSen: sen,
            counterparty: transaction.merchant ?? account.name,
            accountName: account.name)
        return msg
    }
}

struct TrekkShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogTransactionIntent(),
            phrases: ["Log bank alert in \(.applicationName)"],
            shortTitle: "Log Bank Alert",
            systemImageName: "bell.badge"
        )
        AppShortcut(
            intent: LogApplePayIntent(),
            phrases: ["Log expense in \(.applicationName)"],
            shortTitle: "Log Expense",
            systemImageName: "creditcard"
        )
    }
}
