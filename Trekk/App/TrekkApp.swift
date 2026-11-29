import SwiftData
import SwiftUI

@main struct TrekkApp: App {
    private let container: ModelContainer
    private let repository: Repository

    init() {
        container = Store.shared
        repository = Repository(context: container.mainContext)
        TrekkNotification.requestPermission()
    }

    var body: some Scene {
        WindowGroup {
            RootView(repository: repository)
        }
        .modelContainer(container)
    }
}
