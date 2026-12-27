import SwiftData
import SwiftUI
import UserNotifications

@main struct TrekkApp: App {
    init() {
        let repository = Spaces.shared.current
        // Someone new is asked when the sign-in page closes.
        if repository.linkedUserID != nil {
            TrekkNotification.requestPermission()
            TrekkNotification.saysUpdated(on: repository.device)
        }
        UNUserNotificationCenter.current().delegate = BudgetAlertPresenter.shared
        Repository.willSave = { PaymentChange.shared.willSave($0) }
        RenewReminder.plan()
        AppLock.shared.start()
        _ = SyncEngine.shared  // also when Shortcuts starts Trekk in the background, so logged payments go up
    }

    var body: some Scene {
        WindowGroup {
            AppView()
        }
    }
}
