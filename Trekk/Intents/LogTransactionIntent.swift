import AppIntents
import SwiftData

enum ProviderParam: String, AppEnum {
    case tng, ryt, maybank, gxbank

    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Provider" }
    static var caseDisplayRepresentations: [ProviderParam: DisplayRepresentation] {
        [.tng: "Touch 'n Go", .ryt: "Ryt Bank", .maybank: "Maybank", .gxbank: "GXBank"]
    }

    var domainProvider: Provider {
        Provider(rawValue: rawValue) ?? .other
    }
}

struct LogTransactionIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Transaction"
    static let description = IntentDescription("Log a payment notification for review in Trekk.")

    @Parameter(title: "Provider")
    var provider: ProviderParam

    @Parameter(title: "Notification Text")
    var notificationText: String

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        if NotificationFilter.isOTP(notificationText) {
            return .result(value: "Discarded: OTP/verification message")
        }

        let message = try await MainActor.run {
            let repo = Repository(context: Store.shared.mainContext)
            let accounts = try repo.accounts()
            let dp = provider.domainProvider
            guard let account = accounts.first(where: { $0.provider == dp }) else {
                return "No \(dp.displayName) account in Trekk. Create one first."
            }
            try repo.addReviewItem(
                accountID: account.id, source: .notification,
                reason: "Unrecognised \(dp.displayName) notification")
            return "Logged for review (\(dp.displayName))"
        }
        return .result(value: message)
    }
}

struct TrekkShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogTransactionIntent(),
            phrases: ["Log transaction in \(.applicationName)"],
            shortTitle: "Log Transaction",
            systemImageName: "plus.circle"
        )
    }
}
