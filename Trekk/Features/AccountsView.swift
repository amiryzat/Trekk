import SwiftData
import SwiftUI

private enum AccountForm: Identifiable {
    case add
    case edit(Account)
    var id: String {
        switch self {
        case .add: "add"
        case .edit(let a): a.id.uuidString
        }
    }
}

private struct PendingDelete: Identifiable {
    let account: Account
    let count: Int
    var id: UUID { account.id }
}

struct AccountsView: View {
    let repository: Repository
    @Query private var models: [AccountModel]
    @Query private var transactionModels: [TransactionModel]
    @State private var form: AccountForm?
    @State private var newExtra = AccountExtra()
    @State private var pending: PendingDelete?
    @State private var errorMessage: String?

    private var accounts: [Account] { models.map(\.value).inOrder }

    var body: some View {
        NavigationStack {
            List {
                if accounts.isEmpty {
                    ContentUnavailableView("No accounts", systemImage: "building.columns", description: Text("Tap + to add your first account."))
                        .cardListRow()
                }
                ForEach(accounts) { a in
                    Button { form = .edit(a) } label: {
                        CardRow(symbol: a.provider.symbolName,
                                title: a.name, subtitle: balanceLabel(for: a))
                    }
                    .buttonStyle(.plain)
                    .cardListRow()
                }
                .onDelete { offsets in offsets.map { accounts[$0] }.forEach(delete) }
                .onMove { from, to in
                    var ids = accounts.map(\.id)
                    ids.move(fromOffsets: from, toOffset: to)
                    do { try repository.arrangeAccounts(ids) } catch { errorMessage = userMessage(for: error) }
                }
                if accounts.count > 1 {
                    Text("Home shows your cards in this order. Tap Edit, or hold an account and drag it.")
                        .font(Theme.font(.caption))
                        .foregroundStyle(Theme.muted)
                        .cardListRow()
                }
            }
            .listStyle(.plain)
            .themedScroll()
            .navigationTitle("Accounts")
            .toolbar {
                if accounts.count > 1 { ToolbarItem(placement: .topBarTrailing) { EditButton() } }
                ToolbarItem(placement: .primaryAction) {
                    Button { newExtra = AccountExtra(); form = .add } label: { Label("Add account", systemImage: "plus") }
                }
            }
            .sheet(item: $form) { target in
                switch target {
                case .add: NameFormView(title: "New account", initialName: "", initialProvider: .cash, showsProvider: true, initialBalanceSen: 0, extra: $newExtra) { name, provider, balance in
                    try repository.createAccount(name: name, provider: provider ?? .other, startingBalanceSen: balance ?? 0, extra: newExtra)
                }
                case .edit(let a): AccountEditView(repository: repository, account: a)
                }
            }
            .confirmationDialog(
                pending.map { "\($0.account.name) is used by \($0.count) transaction\($0.count == 1 ? "" : "s")" } ?? "",
                isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                titleVisibility: .visible, presenting: pending
            ) { p in
                ForEach(accounts.filter { $0.id != p.account.id }) { target in
                    Button("Move them to \(target.name) and delete") { delete(p.account, reassignTo: target.id) }
                }
                Button("Cancel", role: .cancel) {}
            } message: { p in
                if accounts.count < 2 { Text("Add another account first, then move the transactions to it.") }
            }
            .alert("Couldn't save", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private func balanceLabel(for account: Account) -> String {
        let bal = Ledger.balanceSen(for: account, transactions: transactionModels.map(\.value))
        return "\(account.provider.displayName) · \(Money.format(bal))"
    }

    private func delete(_ account: Account) { delete(account, reassignTo: nil) }

    private func delete(_ account: Account, reassignTo: UUID?) {
        do {
            try repository.deleteAccount(id: account.id, reassignTo: reassignTo)
        } catch RepositoryError.inUse(let n) {
            pending = PendingDelete(account: account, count: n)
        } catch {
            errorMessage = userMessage(for: error)
        }
    }
}
