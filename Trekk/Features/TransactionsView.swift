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

/// Every payment, on a page over the tabs (`PageOverTabs`). Opened from Home, More and an account.
struct TransactionsView: View {
    let repository: Repository
    @Query private var txModels: [TransactionModel]
    @Query private var accountModels: [AccountModel]
    @Query private var categoryModels: [CategoryModel]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var form: TxFormTarget?
    @State private var errorMessage: String?
    @State private var activeScrollDate: Date?
    /// Everything the list is narrowed by, with the search, the dates and the order.
    @State private var filter: TransactionFilter
    @State private var showCalendar = false
    /// The panel comes up once the page is nearly there.
    @State private var panelIsDown = true

    init(repository: Repository, filter: TransactionFilter = .dates(.thisMonth)) {
        self.repository = repository
        _filter = State(initialValue: filter)
    }

    private var transactions: [Transaction] { txModels.map(\.value) }
    private var accounts: [Account] { accountModels.map(\.value).inOrder }
    private var categories: [Category] { categoryModels.map(\.value).sorted { $0.name < $1.name } }

    private var motion: Animation { reduceMotion ? .easeOut(duration: 0.15) : .snappy }

    var body: some View {
        let now = Date.now
        let accounts = accounts
        let categories = categories
        let filter = filter.without(missingFrom: accounts, categories)
        let filtered = filter.apply(to: transactions, accounts: accounts, categories: categories, now: now)
        let parts = filter.parts(accounts: accounts, categories: categories)
            .filter { $0.part != .query && $0.part != .dates }  // the search field and the panel show those
        let isNarrowed = filter.removing(.dates).isOn
        let result = isNarrowed && !filtered.isEmpty ? filter.result(filtered) : nil

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                SearchField(text: Binding { filter.query ?? "" } set: { self.filter.query = $0.isEmpty ? nil : $0 })
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                    .padding(.bottom, 8)

                if !parts.isEmpty {
                    ActiveFilters(filter: $filter, parts: parts, motion: motion)
                        .padding(.bottom, 5)
                        .transition(.opacity)
                }

                if let breakdown = filter.breakdown {
                    spendingCard(Ledger.categorySpending(for: filtered, categories: categories, of: breakdown),
                                 of: breakdown, period: filter.span(at: now)?.title ?? "All time", result: result)
                        .geometryGroup()  // moves in one piece when the chips above it come and go
                        .padding(.horizontal, 20)
                        .padding(.vertical, 5)
                } else if let result {
                    note(result)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(18)
                        .card(radius: 22)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 5)
                }

                if filter.sort.isByAmount {
                    let ranked = Ledger.byAmount(filtered, highestFirst: filter.sort == .highest)
                    // In portions, so a long list still builds only what is on screen.
                    ForEach(Array(stride(from: 0, to: ranked.count, by: 20)), id: \.self) { start in
                        let rows = Array(ranked[start..<min(start + 20, ranked.count)])
                        group(rows.count == 1 ? "\(start + 1)" : "\(start + 1) – \(start + rows.count)", rows, accounts: accounts, categories: categories, showDate: true)
                    }
                } else {
                    ForEach(Ledger.groupedByDay(filtered, newestFirst: filter.sort == .newest)) { day in
                        group(day.day.formatted(Date.FormatStyle(timeZone: Ledger.timeZone).weekday(.wide).day().month(.wide)),
                              day.transactions, accounts: accounts, categories: categories)
                            .modifier(TrackTransactionDate(day: day.day))
                    }
                }

                if filtered.isEmpty {
                    ContentUnavailableView {
                        Label("No transactions found", systemImage: "magnifyingglass")
                    } description: {
                        Text(isNarrowed ? "Nothing matches all of your filters." : "")
                    } actions: {
                        Group {
                            if isNarrowed { Button("Clear All") { change { $0 = TransactionFilter().withDates(of: $0) } } }
                            if filter.span(at: now) != nil { Button("Show All Time") { change { $0 = $0.removing(.dates) } } }
                        }
                        .buttonStyle(.press).foregroundStyle(Theme.amber)
                    }
                    .padding(.horizontal, 20)
                    .belowCards()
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
        .navigationBarTitleDisplayMode(.large)
        .periodPanel(repository: repository, filter: $filter, accounts: accounts, categories: categories, count: filtered.count,
                     latest: transactions.compactMap { $0.status == .confirmed ? $0.occurredAt : nil }.max() ?? now, showsSort: true)
        .environment(\.panelIsDown, panelIsDown)
        .task {
            guard (try? await Task.sleep(for: .milliseconds(250))) != nil else { return }
            panelIsDown = false
        }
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

            ToolbarItem(placement: .primaryAction) {
                Button("Add transaction", systemImage: "plus") { form = TxFormTarget() }.disabled(accounts.isEmpty)
            }
            ToolbarItem(placement: .secondaryAction) {
                Button("Calendar", systemImage: "calendar") { showCalendar = true }
            }
            ToolbarItem(placement: .secondaryAction) {
                Menu {
                    Picker("Sort", selection: $filter.sort) {
                        ForEach(TransactionSort.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                } label: { Label("Sort transactions", systemImage: "arrow.up.arrow.down") }
            }
        }
        .modifier(TransactionForms(repository: repository, accounts: accounts, categories: categories, form: $form, errorMessage: $errorMessage))
        .navigationDestination(isPresented: $showCalendar) {
            TransactionCalendarView(repository: repository, filter: filter)
        }
    }

    private func change(_ edit: (inout TransactionFilter) -> Void) { withAnimation(motion) { edit(&filter) } }

    private func group(_ title: String, _ rows: [Transaction], accounts: [Account], categories: [Category], showDate: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(Theme.font(.headline, weight: .semibold))
                .foregroundStyle(Theme.text)
                .textCase(nil)
                .cardAlignedHeader()
                .padding(.horizontal, 20)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)

            TransactionDayCard(transactions: rows, accounts: accounts, categories: categories,
                               repository: repository, showDate: showDate, form: $form, errorMessage: $errorMessage)
                .padding(.horizontal, 20)
                .padding(.vertical, 5)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(Theme.font(.caption))
            .foregroundStyle(Theme.muted)
            .contentTransition(.identity)  // fading, the old and the new one are read through each other
    }

    /// Narrows the list to the tapped part of the ring.
    private func show(_ slice: CategorySpend) {
        change {
            $0.categoryIDs = Set(slice.categoryIDs.compactMap(\.self))
            $0.noCategory = slice.categoryIDs.contains(nil)
        }
    }

    private func spendingCard(_ summary: (slices: [CategorySpend], totalNetSen: Int), of breakdown: TransactionFilter.Breakdown, period: String, result: String?) -> some View {
        let total = max(summary.slices.reduce(0) { $0 + $1.amountSen }, 1)

        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(breakdown == .income ? "Income by Category" : "Spending by Category")
                    .font(Theme.font(.headline, weight: .semibold))
                    .foregroundStyle(Theme.text)
                note(period)
                if let result { note(result) }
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
                        Text(breakdown == .income ? "Received" : "Spent")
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

                VStack(alignment: .leading, spacing: 0) {
                    if summary.slices.isEmpty {
                        Text(breakdown == .income ? "No income to show" : "No spending to show")
                            .font(Theme.font(.caption))
                            .foregroundStyle(Theme.muted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ForEach(Array(summary.slices.enumerated()), id: \.element.id) { index, item in
                        Button { show(item) } label: {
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
                            .padding(.vertical, 5.5)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.press)
                        .accessibilityHint("Shows only these transactions")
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
