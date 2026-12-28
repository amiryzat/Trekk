import SwiftData
import SwiftUI
import UserNotifications

@main struct TrekkApp: App {
    init() {
        UNUserNotificationCenter.current().delegate = BudgetAlertPresenter.shared
        let repository = Spaces.shared.current
        ReleaseNotes.seedAcknowledgement(repository.device)
        // Someone new is asked when the sign-in page closes.
        if repository.linkedUserID != nil {
            TrekkNotification.requestPermission()
            if TrekkNotification.saysUpdated(on: repository.device) { Task { LogTransactionHandler.lookBack(repository) } }
        }
        Repository.willSave = { PaymentChange.shared.willSave($0) }
        RenewReminder.plan()
        PlannedAlerts.set([], for: "trekk.reminder.")  // Reminders was removed in build 152; what it had planned must not come
        AppLock.shared.start()
        _ = SyncEngine.shared  // also when Shortcuts starts Trekk in the background, so logged payments go up
    }

    var body: some Scene {
        WindowGroup {
            AppView()
        }
    }
}
