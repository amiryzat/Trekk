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

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let result = try await MainActor.run {
            let repo = Repository(context: Store.shared.mainContext)
            return try LogTransactionHandler.handle(
                appName: appName,
                notificationText: notificationText,
                repository: repo
            )
        }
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

        switch NotificationParser.parse(provider: provider, text: receivedText) {
        case .skip:
            return "Skipped: not a transaction"

        case .unrecognised:
            try repository.addReviewItem(
                accountID: account.id, source: .notification,
                reason: "Unrecognised \(provider.displayName) notification",
                rawText: receivedText)
            return "Logged for review (\(provider.displayName))"

        case .parsed(let parsed):
            let draft = TransactionDraft(
                type: parsed.type, amountSen: parsed.amountSen,
                occurredAt: now, accountID: account.id,
                categoryID: parsed.type == .expense ? try repository.categoryID(forMerchant: parsed.merchant) : nil,
                merchant: parsed.merchant, source: .notification,
                paymentMethod: parsed.paymentMethod)
            if try repository.isDuplicateCardPayment(draft) { return "Skipped: duplicate of an Apple Pay log" }
            let transaction = try repository.addNotificationTransaction(draft, rawText: receivedText)
            if transaction.status == .needsReview {
                return "Logged for review (possible transfer)"
            }
            let msg = "Logged \(Money.format(parsed.amountSen)) — \(parsed.merchant ?? provider.displayName)"
            TrekkNotification.post(
                amountSen: parsed.amountSen,
                counterparty: parsed.merchant ?? provider.displayName,
                accountName: account.name)
            return msg
        }
    }
}

enum TrekkNotification {
    static func post(amountSen: Int, counterparty: String, accountName: String) {
        let content = UNMutableNotificationContent()
        content.title = "Logged RM \(Money.format(amountSen).dropFirst(2))"
        content.body = "\(counterparty) · \(accountName)"
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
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

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let result = try await MainActor.run {
            let repo = Repository(context: Store.shared.mainContext)
            return try handleApplePay(amount: amount, merchant: merchant, card: card, repository: repo)
        }
        return .result(value: result)
    }

    @MainActor
    private func handleApplePay(amount: String, merchant: String, card: String, repository: Repository) throws -> String {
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
            occurredAt: Date(), accountID: account.id,
            categoryID: try repository.categoryID(forMerchant: trimmedMerchant),
            merchant: trimmedMerchant.isEmpty ? nil : trimmedMerchant,
            source: .wallet)
        if try repository.isDuplicateCardPayment(draft) { return "Skipped: duplicate of a bank notification" }
        try repository.addTransaction(draft)
        let msg = "Logged \(Money.format(sen)) — \(trimmedMerchant.isEmpty ? account.name : trimmedMerchant)"
        TrekkNotification.post(
            amountSen: sen,
            counterparty: trimmedMerchant.isEmpty ? account.name : trimmedMerchant,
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
