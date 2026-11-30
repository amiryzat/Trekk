import Charts
import SwiftData
import SwiftUI

private struct TxFormTarget: Identifiable {
    let transaction: Transaction
    var id: UUID { transaction.id }
}

struct TransactionsView: View {
    let repository: Repository
    @Query private var txModels: [TransactionModel]
    @Query private var accountModels: [AccountModel]
    @Query private var categoryModels: [CategoryModel]
    @State private var form: TxFormTarget?
    @State private var errorMessage: String?
    @State private var searchText = ""
    @State private var showDateFilter = false
    @State private var filterStart = Ledger.calendar.date(byAdding: .month, value: -1, to: .now) ?? .now
    @State private var filterEnd = Date.now

    private var transactions: [Transaction] { txModels.map(\.value) }
    private var accounts: [Account] { accountModels.map(\.value).sorted { $0.name < $1.name } }
    private var categories: [Category] { categoryModels.map(\.value).sorted { $0.name < $1.name } }

    private var activeRange: ClosedRange<Date>? {
        guard showDateFilter else { return nil }
        return min(filterStart, filterEnd)...max(filterStart, filterEnd)
    }

    private var filteredTransactions: [Transaction] {
        Ledger.filter(transactions, query: searchText, dateRange: activeRange, accounts: accounts, categories: categories)
    }

    private var spendingSummary: (slices: [CategorySpend], totalNetSen: Int) {
        Ledger.categorySpending(for: filteredTransactions, categories: categories)
    }

    var body: some View {
        NavigationStack {
            List {
                // Spending-by-category donut chart
                let summary = spendingSummary
                if !summary.slices.isEmpty {
                    Section {
                        Chart(summary.slices) { item in
                            SectorMark(
                                angle: .value("Amount", item.amountSen),
                                innerRadius: .ratio(0.618),
                                angularInset: 1.5
                            )
                            .foregroundStyle(by: .value("Category", item.name))
                            .cornerRadius(4)
                        }
                        .overlay {
                            VStack(spacing: 2) {
                                Text("Spent")
                                    .font(.caption2)
                                    .foregroundStyle(Theme.muted)
                                Text(Money.format(summary.totalNetSen))
                                    .font(.system(.callout, design: .monospaced, weight: .bold))
                                    .foregroundStyle(Theme.text)
                            }
                        }
                        .chartLegend(position: .bottom, spacing: 12)
                        .frame(height: 260)
                        .padding(.vertical, 8)
                    } header: {
                        Text("Spending by Category")
                            .font(.headline)
                            .foregroundStyle(Theme.text)
                    }
                    .listRowBackground(Theme.card)
                }

                // Date range filter (toggled from toolbar)
                if showDateFilter {
                    Section {
                        DatePicker("From", selection: $filterStart, in: ...filterEnd, displayedComponents: .date)
                            .environment(\.calendar, Ledger.calendar)
                            .environment(\.timeZone, Ledger.timeZone)
                        DatePicker("To", selection: $filterEnd, in: filterStart..., displayedComponents: .date)
                            .environment(\.calendar, Ledger.calendar)
                            .environment(\.timeZone, Ledger.timeZone)
                    } header: {
                        HStack {
                            Text("Date Range")
                                .font(.headline)
                                .foregroundStyle(Theme.text)
                            Spacer()
                            Button("Clear") {
                                withAnimation {
                                    showDateFilter = false
                                    filterStart = Ledger.calendar.date(byAdding: .month, value: -1, to: .now) ?? .now
                                    filterEnd = .now
                                }
                            }
                            .font(.subheadline)
                            .foregroundStyle(Theme.amber)
                        }
                    }
                    .listRowBackground(Theme.card)
                }

                // Day-grouped transaction list
                ForEach(Ledger.groupedByDay(filteredTransactions)) { group in
                    Section {
                        ForEach(group.transactions) { t in
                            Button { form = TxFormTarget(transaction: t) } label: {
                                TransactionRow(transaction: t, accounts: accounts, categories: categories)
                            }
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

                if filteredTransactions.isEmpty {
                    ContentUnavailableView(
                        "No transactions found",
                        systemImage: "magnifyingglass",
                        description: Text(searchText.isEmpty && !showDateFilter
                            ? "No confirmed transactions yet."
                            : "Try adjusting your search or date range."))
                    .cardListRow()
                }
            }
            .listStyle(.plain)
            .themedScroll()
            .navigationTitle("Transactions")
            .searchable(text: $searchText, prompt: "Search merchant, note, category, amount…")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        withAnimation { showDateFilter.toggle() }
                    } label: {
                        Image(systemName: showDateFilter
                            ? "line.3.horizontal.decrease.circle.fill"
                            : "line.3.horizontal.decrease.circle")
                    }
                    .tint(Theme.amber)
                }
            }
            .sheet(item: $form) { target in
                if target.transaction.type?.isBalanceAdjustment == true {
                    BalanceAdjustmentDetailView(transaction: target.transaction, accounts: accounts)
                } else {
                    TransactionFormView(repository: repository, accounts: accounts, categories: categories, editing: target.transaction)
                }
            }
            .alert("Couldn't delete", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private func delete(_ items: [Transaction]) {
        do { for t in items { try repository.deleteTransaction(id: t.id) } } catch { errorMessage = userMessage(for: error) }
    }
}
