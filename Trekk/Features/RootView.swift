import SwiftUI

struct RootView: View {
    let repository: Repository
    @State private var errorMessage: String?

    var body: some View {
        TabView {
            Tab("Transactions", systemImage: "list.bullet.rectangle") {
                TransactionsView(repository: repository)
            }
            Tab("Accounts", systemImage: "building.columns") {
                AccountsView(repository: repository)
            }
            Tab("Categories", systemImage: "tag") {
                CategoriesView(repository: repository)
            }
        }
        .preferredColorScheme(.dark)  // the design is dark only
        .task {
            do { try repository.seedDefaultCategoriesIfNeeded() } catch { errorMessage = userMessage(for: error) }
        }
        .alert("Couldn't set up", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }
}
