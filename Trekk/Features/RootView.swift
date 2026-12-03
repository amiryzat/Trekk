import SwiftData
import SwiftUI

private enum AppTab: Hashable {
    case home, transactions, add, goals, more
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
            Tab(value: AppTab.home) {
                HomeView(
                    repository: repository,
                    onSeeAll: { selection = .transactions },
                    onProfile: { selection = .more }
                )
            } label: {
                Label("Home", systemImage: "house.fill").labelStyle(.iconOnly)  // icon only; label kept for VoiceOver
            }
            Tab(value: AppTab.transactions) {
                TransactionsView(repository: repository)
            } label: {
                Label("Transactions", systemImage: "list.bullet.rectangle").labelStyle(.iconOnly)  // icon only; label kept for VoiceOver
            }
            // Centre "+" tab: selecting it opens the add form and returns to the previous tab.
            Tab(value: AppTab.add) {
                Color.clear
            } label: {
                Label("Add", systemImage: "plus").labelStyle(.iconOnly)  // icon only; label kept for VoiceOver
            }
            Tab(value: AppTab.goals) {
                GoalsView(repository: repository)
            } label: {
                Label("Goals", systemImage: "target").labelStyle(.iconOnly)  // icon only; label kept for VoiceOver
            }
            Tab(value: AppTab.more) {
                MoreView(repository: repository)
            } label: {
                Label("More", systemImage: "ellipsis").labelStyle(.iconOnly)  // icon only; label kept for VoiceOver
            }
        }
        .font(Theme.font(.body))
        .tint(Theme.amber)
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
            do {
                try repository.seedDefaultCategoriesIfNeeded()
                try repository.mergeDuplicateCategories()
                try repository.generateDueRecurringTransactions()
            } catch { errorMessage = userMessage(for: error) }
        }
        .alert("Couldn't set up", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }
}
