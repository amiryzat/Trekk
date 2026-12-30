import Foundation
import Observation
import UserNotifications

@MainActor @Observable final class NoticeRoute {
    static let shared = NoticeRoute()
    var pending: String?
}

/// Says when spending passes 80%, 100% or when the limit is exceeded of a budget. The rules are `BudgetPlan.check`; what was already said is kept
/// on this phone only.
@MainActor enum BudgetAlerts {
    static let enabledKey = "trekk.budgetAlerts"
    static let memoryKey = "trekk.budgetAlerts.seen"
    private static var isWaiting = false

    /// After a save. Waits a moment, because one alert can be saved as an expense and then become a transfer, and for the page to
    /// stop moving.
    static func checkSoon(_ repository: Repository) {
        guard !isWaiting else { return }
        isWaiting = true
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            isWaiting = false
            check(repository)
        }
    }

    static func check(_ repository: Repository, post: @MainActor (_ id: UUID, _ title: String, _ body: String) -> Void = notify) {
        guard !repository.isSignedOut, let budgets = try? repository.budgets(), !budgets.isEmpty,
              let transactions = try? repository.transactions(), let categories = try? repository.categories() else { return }
        let defaults = repository.defaults, now = repository.now()
        let isOn = defaults.object(forKey: enabledKey) as? Bool ?? true
        let seen = defaults.data(forKey: memoryKey).flatMap { try? JSONDecoder().decode([UUID: BudgetMemory].self, from: $0) } ?? [:]
        var memory: [UUID: BudgetMemory] = [:]
        for budget in budgets {
            let status = BudgetPlan.status(of: budget, on: now, transactions: transactions)
            let result = BudgetPlan.check(budget, status, seen[budget.id], now: now)
            memory[budget.id] = result.memory
            // Also remembered while switched off, so switching it on doesn't bring up old warnings.
            guard isOn, result.warns else { continue }
            let name = budget.categoryID.map { id in categories.first { $0.id == id }?.name ?? "Category" } ?? "Overall"
            let text = BudgetPlan.warning(name, status)
            post(budget.id, text.title, text.body)
        }
        if memory != seen { defaults.set(try? JSONEncoder().encode(memory), forKey: memoryKey) }
    }

    /// The same id for each budget, so a higher level replaces the lower one.
    static func notify(_ id: UUID, _ title: String, _ body: String) {
        TrekkNotification.post(title: title, body: body, identifier: BudgetAlertPresenter.prefix + id.uuidString)
    }
}

/// iOS hides an app's own notifications while it is open, and a payment typed in by hand can pass a level too.
final class BudgetAlertPresenter: NSObject, UNUserNotificationCenterDelegate, Sendable {
    static let prefix = "trekk.budget."
    static let shared = BudgetAlertPresenter()

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completion: @escaping @Sendable () -> Void) {
        let id = response.notification.request.identifier
        // UIKit updates the scene snapshot when the notification response completes.
        DispatchQueue.main.async {
            if id.hasPrefix(Self.prefix) || id.hasPrefix(PayLaterReminders.prefix) {
                NoticeRoute.shared.pending = id
            }
            completion()
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [Self.prefix, RenewReminder.prefix, "trekk.updated"].contains { notification.request.identifier.hasPrefix($0) } ? [.banner, .list, .sound] : []
    }
}
