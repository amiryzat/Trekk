import SwiftData
import SwiftUI

private struct FormTarget: Identifiable {
    let transaction: Transaction
    var id: UUID { transaction.id }
}

struct TransactionsView: View {
    let repository: Repository
    @Query private var txModels: [TransactionModel]
    @Query private var accountModels: [AccountModel]
    @Query private var categoryModels: [CategoryModel]
    @State private var form: FormTarget?
    @State private var errorMessage: String?

    private var transactions: [Transaction] { txModels.map(\.value) }
    private var confirmedTransactions: [Transaction] { transactions.filter { $0.status == .confirmed } }
    private var reviewItems: [Transaction] { transactions.filter { $0.status == .needsReview } }
    private var accounts: [Account] { accountModels.map(\.value).sorted { $0.name < $1.name } }
    private var categories: [Category] { categoryModels.map(\.value).sorted { $0.name < $1.name } }

    var body: some View {
        NavigationStack {
            List {
                if !accounts.isEmpty { cardCarousel }
                if !reviewItems.isEmpty {
                    reviewSection
                }
                if confirmedTransactions.isEmpty && reviewItems.isEmpty {
                    ContentUnavailableView(
                        accounts.isEmpty ? "Add an account first" : "No transactions yet",
                        systemImage: accounts.isEmpty ? "building.columns" : "tray",
                        description: Text(accounts.isEmpty
                            ? "Open the Accounts tab and add one, then come back to log a transaction."
                            : "Tap + to log your first one."))
                    .cardListRow()
                }
                ForEach(Ledger.groupedByDay(confirmedTransactions)) { group in
                    Section {
                        ForEach(group.transactions) { t in
                            Button { form = FormTarget(transaction: t) } label: { row(t) }
                                .buttonStyle(.plain)
                                .cardListRow()
                        }
                        .onDelete { offsets in delete(offsets.map { group.transactions[$0] }) }
                    } header: {
                        Text(group.day.formatted(Date.FormatStyle(timeZone: Ledger.timeZone).weekday(.wide).day().month(.wide)))
                            .font(.headline)
                            .foregroundStyle(Theme.text)
                    }
                }
            }
            .listStyle(.plain)
            .themedScroll()
            .navigationTitle("Transactions")
            .sheet(item: $form) { target in
                TransactionFormView(repository: repository, accounts: accounts, categories: categories, editing: target.transaction)
            }
            .alert("Couldn't delete", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private var reviewSection: some View {
        Section {
            ForEach(reviewItems) { t in
                Button { form = FormTarget(transaction: t) } label: { reviewRow(t) }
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

    private var cardCarousel: some View {
        let month = Date.now.formatted(Date.FormatStyle(timeZone: Ledger.timeZone).month(.wide).year())
        let totals = Ledger.totals(for: confirmedTransactions, inMonthOf: .now)
        return TabView {
            AccountCard(
                title: "All Accounts", subtitle: month,
                icon: "wallet.bifold", gradient: Theme.allAccountsGradient,
                spending: totals.spendingSen, income: totals.incomeSen
            ).padding(.horizontal, 20)

            ForEach(accounts) { account in
                let txs = confirmedTransactions.filter { $0.accountID == account.id }
                let t = Ledger.totals(for: txs, inMonthOf: .now)
                AccountCard(
                    title: account.name, subtitle: account.provider.displayName,
                    icon: account.provider == .cash ? "banknote" : "building.columns",
                    gradient: Theme.providerGradient(account.provider),
                    spending: t.spendingSen, income: t.incomeSen
                ).padding(.horizontal, 20)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .always))
        .frame(height: 220)
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .onAppear {
            UIPageControl.appearance().currentPageIndicatorTintColor = UIColor(Theme.amber)
            UIPageControl.appearance().pageIndicatorTintColor = UIColor(Theme.muted.opacity(0.3))
        }
    }

    private func row(_ t: Transaction) -> some View {
        let account = accounts.first { $0.id == t.accountID }?.name ?? "Unknown account"
        let destination = accounts.first { $0.id == t.destinationAccountID }?.name
        let category = categories.first { $0.id == t.categoryID }?.name
        let typeName = t.type?.rawValue.capitalized ?? "Transaction"
        let title = t.merchant ?? category ?? typeName
        let time = t.occurredAt?.formatted(
            Date.FormatStyle(date: .omitted, time: .shortened, timeZone: Ledger.timeZone))
        let detail = t.type == .transfer
            ? "\(account) → \(destination ?? "Unknown account")"
            : category ?? typeName
        let incoming = t.type == .income || t.type == .refund
        // Don't repeat the title underneath (no merchant: the title is already the category or type).
        let subtitle = [detail == title ? nil : detail, time].compactMap { $0 }.joined(separator: " · ")
        return CardRow(
            symbol: symbol(type: t.type, category: category), highlighted: incoming,
            title: title, subtitle: subtitle,
            amount: amountText(t), amountColor: incoming ? Theme.apricot : t.type == .transfer ? Theme.muted : Theme.text,
            caption: t.type == .transfer ? "Transfer" : account)
    }

    private func symbol(type: TransactionType?, category: String?) -> String {
        switch type {
        case .transfer: "arrow.left.arrow.right"
        case .income: "building.columns"
        case .refund: "arrow.uturn.backward"
        default: categorySymbol(category)
        }
    }

    private func amountText(_ t: Transaction) -> String {
        guard let sen = t.amountSen else { return "—" }
        switch t.type {
        case .expense: return "-" + Money.format(sen)
        case .income, .refund: return "+" + Money.format(sen)
        default: return Money.format(sen)
        }
    }

    private func delete(_ items: [Transaction]) {
        do { for t in items { try repository.deleteTransaction(id: t.id) } } catch { errorMessage = userMessage(for: error) }
    }
}
