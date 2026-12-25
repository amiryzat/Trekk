import SwiftData
import SwiftUI

/// Filters for the Transactions tab, and the ones saved with a name. Every choice shows in the list behind at once.
struct TransactionFilterView: View {
    let repository: Repository
    let accounts: [Account]
    let categories: [Category]
    /// How many transactions it finds now.
    let count: Int
    @Binding var filter: TransactionFilter

    @Environment(\.dismiss) private var dismiss
    @Query private var items: [ItemModel]
    @State private var name = ""
    @State private var errorMessage: String?
    @State private var least: String
    @State private var most: String

    init(repository: Repository, accounts: [Account], categories: [Category], count: Int, filter: Binding<TransactionFilter>) {
        self.repository = repository
        self.accounts = accounts
        self.categories = categories
        self.count = count
        _filter = filter
        _least = State(initialValue: filter.wrappedValue.minSen.map(Money.plain) ?? "")
        _most = State(initialValue: filter.wrappedValue.maxSen.map(Money.plain) ?? "")
    }

    var body: some View {
        let saved = items.values(TransactionFilter.self).sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        let summary = filter.summary(accounts: accounts, categories: categories)

        NavigationStack {
            Form {
                if !saved.isEmpty {
                    Section("Saved filters") {
                        ForEach(saved) { item in
                            let usable = item.without(missingFrom: accounts, categories)
                            Button {
                                filter = usable
                                dismiss()
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.name).foregroundStyle(Theme.text)
                                    Text(usable.summary(accounts: accounts, categories: categories))
                                        .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.press)
                        }
                        .onDelete { offsets in
                            for id in offsets.map({ saved[$0].id }) { attempt { try repository.deleteItem(id) } }
                        }
                    }
                    .listRowBackground(Theme.card)
                }

                chips("Type", TransactionFilter.types, \.self, title: \.rawValue.capitalized, isOn: filter.types.contains) { filter.types.formSymmetricDifference([$0]) }
                Section("Dates") { DateRangePicker(filter: $filter) }
                    .listRowInsets(EdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 14))
                    .listRowBackground(Theme.card)
                if !accounts.isEmpty {
                    chips("Accounts", accounts, \.id, title: \.name, isOn: { filter.accountIDs.contains($0.id) }) { filter.accountIDs.formSymmetricDifference([$0.id]) }
                }
                Section("Categories") {
                    FlowLayout {
                        ForEach(categories) { category in
                            ToggleChip(title: category.name, symbol: category.displaySymbol, isOn: filter.categoryIDs.contains(category.id)) {
                                filter.categoryIDs.formSymmetricDifference([category.id])
                            }
                        }
                        ToggleChip(title: "No category", symbol: "questionmark", isOn: filter.noCategory) { filter.noCategory.toggle() }
                    }
                    .padding(.vertical, 6)
                }
                .listRowInsets(EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14))
                .listRowBackground(Theme.card)
                Section("Amount") {
                    MoneyField(title: "Lowest", text: $least)
                    MoneyField(title: "Highest", text: $most)
                }
                .listRowBackground(Theme.card)
                chips("Sort", TransactionSort.allCases, \.self, title: \.title, isOn: { filter.sort == $0 }) { filter.sort = $0 }

                if !summary.isEmpty {
                    Section {
                        ClearableTextField(title: "Name (optional)", text: $name)
                        Button("Save Filter") { save(summary, over: saved) }
                    } header: {
                        Text("Save for later")
                    } footer: {
                        Text("Keeps \(summary). Using a name again replaces that filter.")
                    }
                    .listRowBackground(Theme.card)
                }

                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(Theme.error) }.listRowBackground(Theme.card)
                }
            }
            .font(Theme.font(.body))
            .tint(Theme.amber)
            .themedForm()
            .navigationTitle("Filters")
            .navigationSubtitle(count == 1 ? "1 transaction" : "\(count) transactions")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Clear") {
                        filter = TransactionFilter()
                        (least, most) = ("", "")
                    }
                    .disabled(summary.isEmpty)
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .onChange(of: least) { filter.minSen = sen(least) }
            .onChange(of: most) { filter.maxSen = sen(most) }
        }
    }

    private func chips<Item, ID: Hashable>(_ title: String, _ items: [Item], _ id: KeyPath<Item, ID>, title name: @escaping (Item) -> String,
                                           isOn: @escaping (Item) -> Bool, tap: @escaping (Item) -> Void) -> some View {
        Section(title) {
            FlowLayout {
                ForEach(items, id: id) { item in ToggleChip(title: name(item), isOn: isOn(item)) { tap(item) } }
            }
            .padding(.vertical, 6)
        }
        .listRowInsets(EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14))
        .listRowBackground(Theme.card)
    }

    /// "12." on the way to "12.50" is 12.
    private func sen(_ text: String) -> Int? {
        try? Money.parse(text.hasSuffix(".") ? String(text.dropLast()) : text).get()
    }

    private func save(_ summary: String, over saved: [TransactionFilter]) {
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var item = filter
        item.name = typed.isEmpty ? summary : typed
        item.id = saved.first { $0.name.caseInsensitiveCompare(item.name) == .orderedSame }?.id ?? UUID()
        if attempt({ try repository.save(item) }) { name = "" }
    }

    @discardableResult private func attempt(_ action: () throws -> Void) -> Bool {
        do { try action(); errorMessage = nil; return true } catch { errorMessage = userMessage(for: error); return false }
    }
}

/// The common periods, and from which day to which. The rows show once dates are chosen, and changing one makes them the user's own.
struct DateRangePicker: View {
    @Binding var filter: TransactionFilter

    var body: some View {
        let days = filter.days()
        VStack(alignment: .leading, spacing: 14) {
            FlowLayout {
                ForEach(DatePeriod.allCases, id: \.self) { period in
                    ToggleChip(title: period.title, isOn: filter.period == period) {
                        let wasOn = filter.period == period
                        filter = filter.removing(.dates)
                        if !wasOn { filter.period = period }
                    }
                }
                ToggleChip(title: "Custom", isOn: filter.period == nil && days != nil) {
                    let wasOn = filter.period == nil && days != nil
                    filter = filter.removing(.dates)
                    if !wasOn { choose(days?.lowerBound ?? Ledger.startOfMonth(containing: .now), days?.upperBound ?? .now) }
                }
            }
            if let days {
                VStack(spacing: 12) {
                    row("From", days.lowerBound, in: .distantPast...days.upperBound) { choose($0, days.upperBound) }
                    Rectangle().fill(Theme.divider).frame(height: 1)
                    row("To", days.upperBound, in: days.lowerBound...(.distantFuture)) { choose(days.lowerBound, $0) }
                }
                .font(Theme.font(.subheadline))
                .foregroundStyle(Theme.text)
                .environment(\.calendar, Ledger.calendar)
                .environment(\.timeZone, Ledger.timeZone)
                .transition(.opacity)
            }
        }
        .padding(.vertical, 2)
    }

    /// The picker keeps its own width: squeezed while the card opens, it switches to "30/11/2026" and stays like that.
    private func row(_ title: String, _ date: Date, in range: ClosedRange<Date>, set: @escaping (Date) -> Void) -> some View {
        HStack {
            Text(title).accessibilityHidden(true)
            Spacer()
            DatePicker(title, selection: Binding { date } set: { set($0) }, in: range, displayedComponents: .date).labelsHidden().fixedSize()
        }
    }

    private func choose(_ from: Date, _ to: Date) {
        filter.period = nil
        filter.from = Ledger.calendar.startOfDay(for: from)
        filter.to = Ledger.calendar.startOfDay(for: to)
    }
}
