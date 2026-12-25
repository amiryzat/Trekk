import SwiftData
import SwiftUI
import UserNotifications

@main struct TrekkApp: App {
    private let container: ModelContainer
    private let repository: Repository

    init() {
        container = Store.shared
        repository = Repository(context: container.mainContext)
        // A first-time user is asked when the welcome page closes. Everyone else never sees that page, even after
        // logging out or deleting everything.
        if !repository.isFirstTime {
            repository.defaults.set(true, forKey: Repository.welcomedKey)
            TrekkNotification.requestPermission()
        }
        UNUserNotificationCenter.current().delegate = BudgetAlertPresenter.shared
        RenewReminder.plan()
        AppLock.shared.start()
        _ = SyncEngine.shared  // also when Shortcuts starts Trekk in the background, so logged payments go up
    }

    var body: some Scene {
        WindowGroup {
            RootView(repository: repository)
        }
        .modelContainer(container)
    }
}
