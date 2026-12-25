import Charts
import SwiftData
import SwiftUI

/// What the form opens with: a saved transaction, or a copy to save as a new one.
struct TxFormTarget: Identifiable {
    var transaction: Transaction?
    var copy: TransactionDraft?
    let id = UUID()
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var form: TxFormTarget?
    @State private var errorMessage: String?
    @State private var searchText = ""
    @State private var showDateFilter = false
    @State private var filterStart = Ledger.startOfMonth(containing: .now)
    @State private var filterEnd = Date.now
    @State private var activeScrollDate: Date?
    @State private var sort: TransactionSort = .newest
    @State private var filter: TransactionFilter
    @State private var showFilters = false
    @State private var showCalendar = false

    init(repository: Repository, accountID: UUID? = nil) {
        self.repository = repository
        _filter = State(initialValue: TransactionFilter(accountID: accountID))
    }

    private var transactions: [Transaction] { txModels.map(\.value) }
    private var accounts: [Account] { accountModels.map(\.value).inOrder }
    private var categories: [Category] { categoryModels.map(\.value).sorted { $0.name < $1.name } }

    private var activeRange: ClosedRange<Date>? {
        guard showDateFilter else { return nil }
        return min(filterStart, filterEnd)...max(filterStart, filterEnd)
    }

    var body: some View {
        let range = activeRange
        let now = Date.now
        let categories = categories
        let filter = filter.without(missingFrom: accounts, categories)
        let found = Ledger.filter(transactions, query: searchText, dateRange: range, accounts: accounts, categories: categories)
        let filtered = filter.isOn ? found.filter(filter.matches) : found
        let summary = Ledger.categorySpending(for: filtered, categories: categories, inMonthOf: range == nil ? now : nil)

        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    searchRow
                        .padding(.horizontal, 20)
                        .padding(.top, 4)
                        .padding(.bottom, 8)

                    if filter.isOn {
                        activeFilter(filter.summary(accounts: accounts, categories: categories))
                            .padding(.horizontal, 20)
                            .padding(.bottom, 5)
                    }

                    // Date range filter, opened from the calendar button. The rows below slide off it and back over it,
                    // so it only fades: moving it as well would carry it across the title and the search field.
                    if showDateFilter {
                        dateRangeCard
                            .padding(.horizontal, 20)
                            .padding(.vertical, 5)
                            .transition(.opacity)
                            .zIndex(-1)
                    }

                    spendingCard(summary, period: spendingPeriod(range: range, now: now))
                        .geometryGroup()  // moves in one piece; without it the ring and the new date appear at the end of the slide at once
                        .padding(.horizontal, 20)
                        .padding(.vertical, 5)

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

                            TransactionDayCard(transactions: group.transactions, accounts: accounts, categories: categories,
                                               repository: repository, form: $form, errorMessage: $errorMessage)
                                .padding(.horizontal, 20)
                                .padding(.vertical, 5)
                        }
                        .modifier(TrackTransactionDate(day: group.day))
                    }

                    if filtered.isEmpty {
                        ContentUnavailableView(
                            "No transactions found",
                            systemImage: "magnifyingglass",
                            description: Text(filter.isOn ? "Try adjusting your filters."
                                : searchText.isEmpty && !showDateFilter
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
            .mainTabBackground()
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
                    Button("Calendar", systemImage: "calendar") { showCalendar = true }
                }
                ToolbarItem(placement: .secondaryAction) {
                    Button("Filters", systemImage: "line.3.horizontal.decrease") { showFilters = true }
                }
                ToolbarItem(placement: .secondaryAction) {
                    Menu {
                        Picker("Sort", selection: $sort) {
                            ForEach(TransactionSort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                    } label: { Label("Sort transactions", systemImage: "arrow.up.arrow.down") }
                }
            }
            .modifier(TransactionForms(repository: repository, accounts: accounts, categories: categories, form: $form, errorMessage: $errorMessage))
            .sheet(isPresented: $showFilters) {
                TransactionFilterView(repository: repository, accounts: accounts, categories: categories, filter: wholeFilter)
            }
            .navigationDestination(isPresented: $showCalendar) {
                TransactionCalendarView(repository: repository, filter: wholeFilter.wrappedValue)
            }
        }
    }

    /// Type, category and account, together with the search and dates that have their own controls on this screen.
    private var wholeFilter: Binding<TransactionFilter> {
        Binding {
            var all = filter.without(missingFrom: accounts, categories)
            let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            all.query = query.isEmpty ? nil : query
            all.from = activeRange.map { Ledger.calendar.startOfDay(for: $0.lowerBound) }
            all.to = activeRange.map { Ledger.calendar.startOfDay(for: $0.upperBound) }
            return all
        } set: { all in
            filter = all
            searchText = all.query ?? ""
            if let from = all.from {
                filterStart = from
                filterEnd = all.to ?? from
            }
            showDateFilter = all.from != nil
        }
    }

    private func activeFilter(_ summary: String) -> some View {
        HStack(spacing: 8) {
            Button { showFilters = true } label: {
                Label(summary, systemImage: "line.3.horizontal.decrease").lineLimit(1)
            }
            Button { filter = TransactionFilter() } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.muted)
            }
            .accessibilityLabel("Clear filters")
        }
        .buttonStyle(.press)
        .font(Theme.font(.subheadline, weight: .medium))
        .foregroundStyle(Theme.amber)
        .padding(.horizontal, 14)
        .frame(minHeight: 36)
        .background(Theme.card, in: .capsule)
    }

    /// Search field with the date-range toggle beside it.
    private var searchRow: some View {
        HStack(spacing: 10) {
            SearchField(text: $searchText)

            Button {
                withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .snappy) { showDateFilter.toggle() }
            } label: {
                Image(systemName: showDateFilter ? "calendar.badge.checkmark" : "calendar")
                    .font(.body.weight(.medium))
                    .foregroundStyle(showDateFilter ? Theme.amber : Theme.text)
                    .frame(width: 44, height: 44)
                    .background(Theme.card, in: .circle)
            }
            .buttonStyle(.press)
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
                    withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .snappy) {
                        showDateFilter = false
                        filterStart = Ledger.startOfMonth(containing: .now)
                        filterEnd = .now
                    }
                }
                .buttonStyle(.press)  // a default-style Button in a List row fires when the whole row is tapped
                .font(Theme.font(.subheadline))
                .foregroundStyle(Theme.amber)
            }
            VStack(spacing: 12) {
                DatePicker("From", selection: $filterStart, in: ...filterEnd, displayedComponents: .date)
                Rectangle().fill(Theme.divider).frame(height: 1)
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

    private func spendingPeriod(range: ClosedRange<Date>?, now: Date) -> String {
        let style = Date.FormatStyle(timeZone: Ledger.timeZone)
        guard let range else { return now.formatted(style.month(.wide).year()) }
        let day = style.day().month(.abbreviated).year()
        return "\(range.lowerBound.formatted(day)) – \(range.upperBound.formatted(day))"
    }

    private func spendingCard(_ summary: (slices: [CategorySpend], totalNetSen: Int), period: String) -> some View {
        let total = max(summary.slices.reduce(0) { $0 + $1.amountSen }, 1)

        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Spending by Category")
                    .font(Theme.font(.headline, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text(period)
                    .font(Theme.font(.caption))
                    .foregroundStyle(Theme.muted)
                    .contentTransition(.identity)  // fading, the old and the new one are read through each other
            }

            HStack(spacing: 18) {
                Chart {
                    ForEach(Array(summary.slices.enumerated()), id: \.element.id) { index, item in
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
                .transaction { $0.animation = nil }  // data and layout changes snap; no sector re-animation or flicker
                .overlay {
                    if summary.slices.isEmpty {
                        Circle().strokeBorder(Theme.hairline, lineWidth: 12)
                    }
                    VStack(spacing: 2) {
                        Text("Spent")
                            .font(Theme.font(.caption2))
                            .foregroundStyle(Theme.muted)
                        Text(Money.format(summary.totalNetSen))
                            .font(Theme.font(.caption, weight: .bold))
                            .foregroundStyle(Theme.text)
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                    }
                    .padding(8)
                }
                .frame(width: 126, height: 126)

                VStack(alignment: .leading, spacing: 11) {
                    if summary.slices.isEmpty {
                        Text("No spending to show")
                            .font(Theme.font(.caption))
                            .foregroundStyle(Theme.muted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ForEach(Array(summary.slices.enumerated()), id: \.element.id) { index, item in
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Theme.chartColors[index % Theme.chartColors.count])
                                .frame(width: 10, height: 10)
                            Text(item.name)
                                .font(Theme.font(.caption))
                                .foregroundStyle(Theme.text)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text("\(Int((Double(item.amountSen) / Double(total) * 100).rounded()))%")
                                .font(Theme.font(.caption, weight: .medium))
                                .foregroundStyle(Theme.muted)
                        }
                    }
                }
            }
        }
        .padding(18)
        .card(radius: 22)
    }
}

struct SearchField: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.muted)
            ClearableTextField(title: "Search", text: $text)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
        .background(Theme.card, in: .capsule)
    }
}

/// One card per day, with faint inset dividers between rows.
struct TransactionDayCard: View {
    let transactions: [Transaction]
    let accounts: [Account]
    let categories: [Category]
    let repository: Repository
    var showDate = false
    @Binding var form: TxFormTarget?
    @Binding var errorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(transactions.enumerated()), id: \.element.id) { index, transaction in
                if index > 0 {
                    Rectangle()
                        .fill(Theme.divider)
                        .frame(height: 0.5)
                        .padding(.leading, 52)  // aligns with the text, past the icon tile
                }
                Button { form = TxFormTarget(transaction: transaction) } label: {
                    TransactionRow(transaction: transaction, accounts: accounts, categories: categories,
                                   showDate: showDate, grouped: true, compact: true, smallText: true)
                }
                .buttonStyle(.press)
                // Keep deletion one long-press away on each transaction.
                .contextMenu {
                    if transaction.type?.isBalanceAdjustment != true {
                        Button("Duplicate", systemImage: "plus.square.on.square") { form = TxFormTarget(copy: transaction.duplicate(at: .now)) }
                    }
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        do { try repository.deleteTransaction(id: transaction.id) } catch { errorMessage = userMessage(for: error) }
                    }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 6)
        .card(radius: 24)
    }
}

/// The form a day card opens, and what it says when a delete is refused.
struct TransactionForms: ViewModifier {
    let repository: Repository
    let accounts: [Account]
    let categories: [Category]
    @Binding var form: TxFormTarget?
    @Binding var errorMessage: String?

    func body(content: Content) -> some View {
        content
            .sheet(item: $form) { target in
                if let transaction = target.transaction, transaction.type?.isBalanceAdjustment == true {
                    BalanceAdjustmentDetailView(transaction: transaction, accounts: accounts)
                } else {
                    TransactionFormView(repository: repository, accounts: accounts, categories: categories,
                                        editing: target.transaction, captureDraft: target.copy)
                }
            }
            .alert("Couldn't delete", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
    }
}
