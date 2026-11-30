import Charts
import SwiftData
import SwiftUI

private struct TxFormTarget: Identifiable {
    let transaction: Transaction
    var id: UUID { transaction.id }
}

private struct TransactionActiveDateKey: PreferenceKey {
    static var defaultValue: Date? { nil }

    static func reduce(value: inout Date?, nextValue: () -> Date?) {
        value = nextValue() ?? value
    }
}

enum TransactionScrollDate {
    static func containsTop(_ frame: CGRect) -> Bool {
        frame.minY <= 0 && frame.maxY > 0
    }
}

private struct TrackTransactionDate: ViewModifier {
    let day: Date
    @State private var containsTop = false

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: Bool.self) { geometry in
                TransactionScrollDate.containsTop(geometry.frame(in: .named("transactionScroll")))
            } action: { containsTop = $0 }
            .preference(key: TransactionActiveDateKey.self, value: containsTop ? day : nil)
    }
}

private enum TransactionSort: String, CaseIterable {
    case newest = "Newest first"
    case oldest = "Oldest first"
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
    @State private var dateRangeHeight: CGFloat = 0
    @State private var filterStart = Ledger.calendar.date(byAdding: .month, value: -1, to: .now) ?? .now
    @State private var filterEnd = Date.now
    @State private var categoriesExpanded = false
    @State private var remainingCategoriesHeight: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var activeScrollDate: Date?
    @State private var sort: TransactionSort = .newest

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

    var body: some View {
        let filtered = filteredTransactions
        let summary = Ledger.categorySpending(for: filtered, categories: categories)
        let cashflow = Ledger.cashflow(for: filtered)

        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    searchRow
                        .padding(.horizontal, 20)
                        .padding(.top, 4)
                        .padding(.bottom, 8)

                    // Keep the controls mounted and reveal only their height below Search.
                    dateRangeCard
                        .padding(.horizontal, 20)
                        .padding(.vertical, 5)
                        .fixedSize(horizontal: false, vertical: true)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { dateRangeHeight = $0 }
                        .frame(height: showDateFilter ? dateRangeHeight : 0, alignment: .top)
                        .clipped()
                        .allowsHitTesting(showDateFilter)
                        .accessibilityHidden(!showDateFilter)

                    if !filtered.isEmpty {
                        spendingCard(summary, cashflow: cashflow)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 5)
                    }

                    // Day-grouped transaction list
                    ForEach(Ledger.groupedByDay(filtered, newestFirst: sort == .newest)) { group in
                        VStack(alignment: .leading, spacing: 0) {
                            Text(group.day.formatted(Date.FormatStyle(timeZone: Ledger.timeZone).weekday(.wide).day().month(.wide)))
                                .font(Theme.font(.headline, weight: .semibold))
                                .foregroundStyle(Theme.text)
                                .textCase(nil)
                                .cardAlignedHeader()
                                .padding(.horizontal, 20)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            dayCard(group)
                                .padding(.horizontal, 20)
                                .padding(.vertical, 5)
                        }
                        .modifier(TrackTransactionDate(day: group.day))
                    }

                    if filtered.isEmpty {
                        ContentUnavailableView(
                            "No transactions found",
                            systemImage: "magnifyingglass",
                            description: Text(searchText.isEmpty && !showDateFilter
                                ? "No confirmed transactions yet."
                                : "Try adjusting your search or date range."))
                        .padding(.horizontal, 20)
                        .padding(.vertical, 5)
                    }
                }
            }
            .coordinateSpace(name: "transactionScroll")
            .onPreferenceChange(TransactionActiveDateKey.self) { date in
                if activeScrollDate != date { activeScrollDate = date }
            }
            .scrollDismissesKeyboard(.immediately)
            .simultaneousGesture(TapGesture().onEnded {
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            })
            .themedScroll()
            .navigationTitle("Transactions")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Text(activeScrollDate.map {
                        $0.formatted(Date.FormatStyle(timeZone: Ledger.timeZone)
                            .day().month(.abbreviated).locale(Locale(identifier: "en_MY")))
                    } ?? "")
                    .font(Theme.font(.caption, weight: .medium))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(width: 52, alignment: .trailing)
                    .accessibilityLabel(activeScrollDate.map {
                        $0.formatted(Date.FormatStyle(timeZone: Ledger.timeZone).weekday(.wide).day().month(.wide).year())
                    } ?? "")
                    .accessibilityHidden(activeScrollDate == nil)
                    .transaction { $0.animation = nil }
                }
                .sharedBackgroundVisibility(.hidden)

                ToolbarItem(placement: .secondaryAction) {
                    Menu {
                        Picker("Sort", selection: $sort) {
                            ForEach(TransactionSort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                    } label: { Label("Sort transactions", systemImage: "arrow.up.arrow.down") }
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

    /// Search field with the date-range toggle beside it.
    private var searchRow: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.muted)
                ClearableTextField(title: "Search", text: $searchText)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
            .glassEffect(.regular, in: .capsule)

            Button {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.28)) { showDateFilter.toggle() }
            } label: {
                Image(systemName: showDateFilter ? "calendar.badge.checkmark" : "calendar")
                    .font(.body.weight(.medium))
                    .foregroundStyle(showDateFilter ? Theme.amber : Theme.text)
                    .frame(width: 44, height: 44)
                    .glassEffect(.regular, in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(showDateFilter ? "Hide date filter" : "Filter by date")
        }
    }

    /// Same card as "Spending by Category": 18pt padding, 22pt radius, headline title.
    private var dateRangeCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Date Range")
                    .font(Theme.font(.headline, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Spacer()
                Button("Clear") {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.28)) {
                        showDateFilter = false
                        filterStart = Ledger.calendar.date(byAdding: .month, value: -1, to: .now) ?? .now
                        filterEnd = .now
                    }
                }
                .buttonStyle(.plain)  // a default-style Button in a List row fires when the whole row is tapped
                .font(Theme.font(.subheadline))
                .foregroundStyle(Theme.amber)
            }
            VStack(spacing: 12) {
                DatePicker("From", selection: $filterStart, in: ...filterEnd, displayedComponents: .date)
                Rectangle().fill(.white.opacity(0.08)).frame(height: 1)
                DatePicker("To", selection: $filterEnd, in: filterStart..., displayedComponents: .date)
            }
            .font(Theme.font(.subheadline))
            .foregroundStyle(Theme.text)
            .environment(\.calendar, Ledger.calendar)
            .environment(\.timeZone, Ledger.timeZone)
        }
        .padding(18)
        .card(radius: 22)
    }

    private func spendingCard(_ summary: (slices: [CategorySpend], totalNetSen: Int), cashflow: CashflowTotals) -> some View {
        let total = max(summary.slices.reduce(0) { $0 + $1.amountSen }, 1)
        let remaining = Array(summary.slices.dropFirst(4))
        let remainingSen = remaining.reduce(0) { $0 + $1.amountSen }

        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 20) {
                Text("Spending by Category")
                    .font(Theme.font(.headline, weight: .semibold))
                    .foregroundStyle(Theme.text)

                HStack(alignment: .center, spacing: 16) {
                    SpendingDonut(slices: summary.slices, totalNetSen: summary.totalNetSen)
                        .equatable()

                    VStack(spacing: 12) {
                        ForEach(Array(summary.slices.prefix(4).enumerated()), id: \.element.id) { index, item in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                categoryDot(index)
                                Text(item.name)
                                    .font(Theme.font(.caption))
                                    .foregroundStyle(Theme.text)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 2)
                                Text(categoryPercentage(item.amountSen, total: total))
                                    .font(Theme.font(.caption, weight: .medium))
                                    .foregroundStyle(Theme.muted)
                                    .fixedSize()
                            }
                        }
                        if !remaining.isEmpty {
                            Button {
                                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.28)) {
                                    categoriesExpanded.toggle()
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    Circle().fill(Theme.muted).frame(width: 10, height: 10)
                                    Text("\(remaining.count) more")
                                    Image(systemName: "chevron.down")
                                        .font(Theme.font(.caption2, weight: .semibold))
                                        .rotationEffect(.degrees(categoriesExpanded ? 180 : 0))
                                    Spacer(minLength: 2)
                                    Text(categoryPercentage(remainingSen, total: total))
                                        .foregroundStyle(Theme.muted)
                                        .fixedSize()
                                }
                                .font(Theme.font(.caption, weight: .medium))
                                .foregroundStyle(Theme.text)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(categoriesExpanded ? "Collapse" : "Expand") \(remaining.count) more categories")
                            .accessibilityValue(categoriesExpanded ? "Expanded" : "Collapsed")
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }

            if !remaining.isEmpty {
                VStack(spacing: 16) {
                    Rectangle().fill(.white.opacity(0.08)).frame(height: 1)
                    ForEach(Array(remaining.enumerated()), id: \.element.id) { index, item in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            categoryDot(index + 4)
                            Text(item.name)
                                .font(Theme.font(.subheadline))
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 4)
                            Text(Money.format(item.amountSen))
                                .font(Theme.font(.subheadline, weight: .semibold))
                                .monospacedDigit()
                                .fixedSize()
                            Text(categoryPercentage(item.amountSen, total: total))
                                .font(Theme.font(.caption))
                                .foregroundStyle(Theme.muted)
                                .frame(width: 38, alignment: .trailing)
                        }
                        .foregroundStyle(Theme.text)
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.top, 20)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { remainingCategoriesHeight = $0 }
                .frame(height: categoriesExpanded ? remainingCategoriesHeight : 0, alignment: .top)
                .clipped()
                .allowsHitTesting(categoriesExpanded)
                .accessibilityHidden(!categoriesExpanded)
            }

            VStack(spacing: 20) {
                Rectangle().fill(.white.opacity(0.08)).frame(height: 1)
                HStack(alignment: .top, spacing: 8) {
                    cashflowColumn("In", amount: Money.format(cashflow.incomingSen), color: Theme.income)
                    cashflowColumn("Out", amount: Money.format(cashflow.outgoingSen), color: .red)
                    cashflowColumn("Net", amount: (cashflow.netSen >= 0 ? "+" : "") + Money.format(cashflow.netSen), color: Theme.text)
                }
            }
            .padding(.top, 20)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(18)
        .background { Color.clear.card(radius: 22) }
        .clipShape(.rect(cornerRadius: 22))
    }

    private func categoryDot(_ index: Int) -> some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(Theme.chartColors[index % Theme.chartColors.count])
            .frame(width: 10, height: 10)
    }

    private func categoryPercentage(_ amount: Int, total: Int) -> String {
        "\((amount * 100 + total / 2) / total)%"
    }

    private func cashflowColumn(_ title: String, amount: String, color: Color) -> some View {
        VStack(spacing: 6) {
            Text(title)
                .font(Theme.font(.caption))
                .foregroundStyle(Theme.muted)
            Text(amount)
                .font(Theme.font(.caption, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    /// One glass card per day. Rows are separated by a faint inset line, not by stacked row backgrounds.
    private func dayCard(_ group: DayGroup) -> some View {
        let accounts = accounts
        let categories = categories

        return VStack(spacing: 0) {
            ForEach(Array(group.transactions.enumerated()), id: \.element.id) { index, transaction in
                if index > 0 {
                    Rectangle()
                        .fill(.white.opacity(0.08))
                        .frame(height: 0.5)
                        .padding(.leading, 52)  // aligns with the text, past the icon tile
                }
                Button { form = TxFormTarget(transaction: transaction) } label: {
                    TransactionRow(transaction: transaction, accounts: accounts, categories: categories,
                                   grouped: true, compact: true, smallText: true)
                }
                .buttonStyle(.plain)
                // Keep deletion one long-press away on each transaction.
                .contextMenu {
                    Button("Delete", systemImage: "trash", role: .destructive) { delete([transaction]) }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 6)
        .card(radius: 24)
    }

    private func delete(_ items: [Transaction]) {
        do { for t in items { try repository.deleteTransaction(id: t.id) } } catch { errorMessage = userMessage(for: error) }
    }
}

private struct SpendingDonut: View, Equatable {
    let slices: [CategorySpend]
    let totalNetSen: Int

    var body: some View {
        ZStack {
            Chart {
                ForEach(Array(slices.enumerated()), id: \.element.id) { index, item in
                    SectorMark(
                        angle: .value("Amount", item.amountSen),
                        innerRadius: .ratio(0.74),
                        angularInset: 1.2
                    )
                    .foregroundStyle(Theme.chartColors[index % Theme.chartColors.count])
                    .cornerRadius(3)
                }
            }
            .chartLegend(.hidden)
            // Freeze mark changes while the outer box follows the card's layout animation.
            .transaction {
                $0.animation = nil
                $0.disablesAnimations = true
            }
        }
        .background {
            if slices.isEmpty {
                Circle().stroke(Theme.muted.opacity(0.2), lineWidth: 15).padding(8)
            }
        }
        .overlay {
            VStack(spacing: 2) {
                Text("Spent")
                    .font(Theme.font(.caption2))
                    .foregroundStyle(Theme.muted)
                Text(Money.format(totalNetSen))
                    .font(Theme.font(.caption, weight: .bold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
            }
            .padding(8)
        }
        .frame(width: 120, height: 120)
        .fixedSize()
        .compositingGroup()
    }
}
