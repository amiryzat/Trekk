import SwiftData
import SwiftUI

private struct HomeFormTarget: Identifiable {
    let transaction: Transaction
    var id: UUID { transaction.id }
}

struct HomeView: View {
    let repository: Repository
    let onSeeAll: () -> Void
    @Query private var txModels: [TransactionModel]
    @Query private var accountModels: [AccountModel]
    @Query private var categoryModels: [CategoryModel]
    @State private var form: HomeFormTarget?
    @State private var errorMessage: String?

    private var transactions: [Transaction] { txModels.map(\.value) }
    private var confirmedTransactions: [Transaction] { transactions.filter { $0.status == .confirmed } }
    private var reviewItems: [Transaction] { transactions.filter { $0.status == .needsReview } }
    private var accounts: [Account] { accountModels.map(\.value).sorted { $0.name < $1.name } }
    private var categories: [Category] { categoryModels.map(\.value).sorted { $0.name < $1.name } }

    private var recentTransactions: [Transaction] {
        Array(confirmedTransactions
            .sorted { ($0.occurredAt ?? .distantPast) > ($1.occurredAt ?? .distantPast) }
            .prefix(5))
    }

    var body: some View {
        NavigationStack {
            List {
                if !accounts.isEmpty { cardCarousel }
                if !reviewItems.isEmpty { reviewSection }
                if confirmedTransactions.isEmpty && reviewItems.isEmpty {
                    ContentUnavailableView(
                        accounts.isEmpty ? "Add an account first" : "No transactions yet",
                        systemImage: accounts.isEmpty ? "building.columns" : "tray",
                        description: Text(accounts.isEmpty
                            ? "Open More → Accounts and add one, then come back to log a transaction."
                            : "Tap + to log your first one."))
                    .cardListRow()
                }
                if !recentTransactions.isEmpty {
                    Section {
                        ForEach(recentTransactions) { t in
                            Button { form = HomeFormTarget(transaction: t) } label: {
                                TransactionRow(transaction: t, accounts: accounts, categories: categories, showDate: true)
                            }
                            .buttonStyle(.plain)
                            .cardListRow()
                        }
                        .onDelete { offsets in delete(offsets.map { recentTransactions[$0] }) }

                        Button(action: onSeeAll) {
                            HStack {
                                Text("See All Transactions")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Theme.amber)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Theme.muted)
                            }
                            .padding(14)
                            .card()
                        }
                        .buttonStyle(.plain)
                        .cardListRow()
                    } header: {
                        Text("Recent")
                            .font(.headline)
                            .foregroundStyle(Theme.text)
                    }
                }
            }
            .listStyle(.plain)
            .themedScroll()
            .navigationTitle("Home")
            .sheet(item: $form) { target in
                if target.transaction.type?.isBalanceAdjustment == true {
                    BalanceAdjustmentDetailView(transaction: target.transaction, accounts: accounts)
                } else {
                    TransactionFormView(repository: repository, accounts: accounts, categories: categories, editing: target.transaction)
                }
            }
            .alert("Error", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    // MARK: - Card Carousel

    private var cardCarousel: some View {
        let month = Date.now.formatted(Date.FormatStyle(timeZone: Ledger.timeZone).month(.wide).year())
        let totals = Ledger.totals(for: confirmedTransactions, inMonthOf: .now)
        let totalBalance = accounts.reduce(0) {
            $0 + Ledger.balanceSen(for: $1, transactions: confirmedTransactions)
        }
        return TabView {
            AccountCard(
                title: "All Accounts", subtitle: month,
                icon: "wallet.bifold", gradient: Theme.allAccountsGradient,
                balance: totalBalance, spending: totals.spendingSen, income: totals.incomeSen
            ).padding(.horizontal, 20)

            ForEach(accounts) { account in
                let txs = confirmedTransactions.filter { $0.accountID == account.id }
                let t = Ledger.totals(for: txs, inMonthOf: .now)
                AccountCard(
                    title: account.name, subtitle: account.provider.displayName,
                    icon: account.provider == .cash ? "banknote" : "building.columns",
                    gradient: Theme.providerGradient(account.provider),
                    balance: Ledger.balanceSen(for: account, transactions: confirmedTransactions),
                    spending: t.spendingSen, income: t.incomeSen
                ).padding(.horizontal, 20)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .always))
        .frame(height: 250)
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .onAppear {
            UIPageControl.appearance().currentPageIndicatorTintColor = UIColor(Theme.amber)
            UIPageControl.appearance().pageIndicatorTintColor = UIColor(Theme.muted.opacity(0.3))
        }
    }

    // MARK: - Review Section

    private var reviewSection: some View {
        Section {
            ForEach(reviewItems) { t in
                Button { form = HomeFormTarget(transaction: t) } label: { reviewRow(t) }
                    .buttonStyle(.plain)
                    .cardListRow()
            }
            .onDelete { offsets in delete(offsets.map { reviewItems[$0] }) }
        } header: {
            HStack {
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Theme.amber)
                Text("Needs Review").font(.headline).foregroundStyle(Theme.amber)
                Spacer()
                Text("\(reviewItems.count)").font(.caption.weight(.bold))
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(Theme.amberWash, in: .capsule)
                    .foregroundStyle(Theme.amber)
            }
        }
    }

    private func reviewRow(_ t: Transaction) -> some View {
        let account = accounts.first { $0.id == t.accountID }?.name ?? "Unknown"
        let time = t.occurredAt?.formatted(
            Date.FormatStyle(date: .abbreviated, time: .shortened, timeZone: Ledger.timeZone))
        return CardRow(
            symbol: "exclamationmark.circle", highlighted: true,
            title: t.reviewReason ?? "Unrecognised notification",
            subtitle: [account, time].compactMap { $0 }.joined(separator: " · "))
    }

    private func delete(_ items: [Transaction]) {
        do { for t in items { try repository.deleteTransaction(id: t.id) } } catch { errorMessage = userMessage(for: error) }
    }
}
