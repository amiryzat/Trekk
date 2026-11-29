import AppIntents
import SwiftData

struct LogTransactionIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Bank Alert"
    static let description = IntentDescription("Log a bank notification as a transaction in Trekk.")

    static var parameterSummary: some ParameterSummary {
        Summary("Log bank alert from \(\.$appName)")
    }

    @Parameter(title: "App")
    var appName: String

    @Parameter(title: "Notification Text")
    var notificationText: String

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        if NotificationFilter.isOTP(notificationText) {
            return .result(value: "Discarded: OTP/verification message")
        }

        guard let provider = Provider(appName: appName) else {
            return .result(value: "Unknown app: \(appName)")
        }

        let parseResult = NotificationParser.parse(provider: provider, text: notificationText)

        switch parseResult {
        case .skip:
            return .result(value: "Skipped: not a transaction")

        case .unrecognised:
            let msg = try await MainActor.run {
                let repo = Repository(context: Store.shared.mainContext)
                guard let account = try repo.accounts().first(where: { $0.provider == provider }) else {
                    return "No \(provider.displayName) account in Trekk. Create one first."
                }
                try repo.addReviewItem(
                    accountID: account.id, source: .notification,
                    reason: "Unrecognised \(provider.displayName) notification")
                return "Logged for review (\(provider.displayName))"
            }
            return .result(value: msg)

        case .parsed(let parsed):
            let msg = try await MainActor.run {
                let repo = Repository(context: Store.shared.mainContext)
                guard let account = try repo.accounts().first(where: { $0.provider == provider }) else {
                    return "No \(provider.displayName) account in Trekk. Create one first."
                }
                let draft = TransactionDraft(
                    type: parsed.type, amountSen: parsed.amountSen,
                    occurredAt: Date(), accountID: account.id,
                    merchant: parsed.merchant, source: .notification)
                try repo.addTransaction(draft)
                return "Logged \(Money.format(parsed.amountSen)) — \(parsed.merchant ?? provider.displayName)"
            }
            return .result(value: msg)
        }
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
    }
}

private extension Provider {
    init?(appName: String) {
        let lower = appName.lowercased()
        if lower.contains("ryt") { self = .ryt }
        else if lower.contains("gxbank") || lower.contains("gx bank") { self = .gxbank }
        else if lower.contains("touch") && lower.contains("go") { self = .tng }
        else if lower.contains("tng") { self = .tng }
        else if lower.contains("mae") || lower.contains("maybank") { self = .maybank }
        else { return nil }
    }
}
