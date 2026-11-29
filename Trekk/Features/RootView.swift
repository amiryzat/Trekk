import SwiftData
import SwiftUI

private enum AppTab: Hashable {
    case home, transactions, add, categories, more
}

struct RootView: View {
    let repository: Repository
    @Query private var accountModels: [AccountModel]
    @Query private var categoryModels: [CategoryModel]
    @State private var selection: AppTab = .home
    @State private var showingAdd = false
    @State private var errorMessage: String?

    private var accounts: [Account] { accountModels.map(\.value).sorted { $0.name < $1.name } }
    private var categories: [Category] { categoryModels.map(\.value).sorted { $0.name < $1.name } }

    var body: some View {
        TabView(selection: $selection) {
            Tab("Home", systemImage: "house.fill", value: AppTab.home) {
                HomeView(
                    repository: repository,
                    onSeeAll: { selection = .transactions },
                    onProfile: { selection = .more }
                )
            }
            Tab("Transactions", systemImage: "list.bullet.rectangle", value: AppTab.transactions) {
                TransactionsView(repository: repository)
            }
            // Centre "+" tab: selecting it opens the add form and returns to the previous tab.
            Tab("Add", systemImage: "plus", value: AppTab.add) {
                Color.clear
            }
            Tab("Categories", systemImage: "tag", value: AppTab.categories) {
                CategoriesView(repository: repository)
            }
            Tab("More", systemImage: "ellipsis", value: AppTab.more) {
                MoreView(repository: repository)
            }
        }
        .font(Theme.font(.body))
        .tint(Theme.amber)
        .toolbarBackground(Theme.secondaryBackground, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        .onChange(of: selection) { old, new in
            guard new == .add else { return }
            selection = old
            // Add needs an account; the Home tab already explains this when there are none.
            if !accounts.isEmpty { showingAdd = true }
        }
        .sheet(isPresented: $showingAdd) {
            TransactionFormView(repository: repository, accounts: accounts, categories: categories, editing: nil)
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
