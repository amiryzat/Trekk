import SwiftData
import SwiftUI

/// The open part of the period panel: every filter but the dates, and the ones saved with a name. Every choice shows on
/// the page behind at once.
struct FilterOptions: View, Equatable {
    let repository: Repository
    let accounts: [Account]
    let categories: [Category]
    /// How many transactions it finds now.
    let count: Int
    /// Statistics adds everything up, so it has no order.
    let showsSort: Bool
    @Binding var filter: TransactionFilter
    /// The filter when this was made: read later, the binding of an old copy already says the new one.
    private let made: TransactionFilter

    @Environment(\.panelCloser) private var closer
    @Query private var items: [ItemModel]
    @State private var name = ""
    @State private var errorMessage: String?
    @State private var least: String
    @State private var most: String

    init(repository: Repository, accounts: [Account], categories: [Category], count: Int, showsSort: Bool, filter: Binding<TransactionFilter>) {
        self.repository = repository
        self.accounts = accounts
        self.categories = categories
        self.count = count
        self.showsSort = showsSort
        _filter = filter
        made = filter.wrappedValue
        _least = State(initialValue: filter.wrappedValue.minSen.map(Money.plain) ?? "")
        _most = State(initialValue: filter.wrappedValue.maxSen.map(Money.plain) ?? "")
    }

    /// So it isn't built again for every frame the panel moves.
    nonisolated static func == (a: FilterOptions, b: FilterOptions) -> Bool {
        MainActor.assumeIsolated { a.made == b.made && a.count == b.count && a.accounts == b.accounts && a.categories == b.categories }
    }

    var body: some View {
        let saved = items.values(TransactionFilter.self).sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        let summary = filter.summary(accounts: accounts, categories: categories)
        let isNarrowed = filter.removing(.dates).isOn || filter.sort != .newest

        // Not a Form: iOS leaves the rows of one to VoiceOver while the panel is closed.
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text(count == 1 ? "1 transaction" : "\(count) transactions").foregroundStyle(Theme.muted)
                    Spacer()
                    Button("Clear") { filter = TransactionFilter().withDates(of: filter) }
                        .buttonStyle(.press).foregroundStyle(Theme.amber)
                        .disabled(!isNarrowed)
                }
                .font(Theme.font(.subheadline))
                .padding(.horizontal, 4)

                if !saved.isEmpty {
                    section("Saved filters") {
                        ForEach(saved) { item in
                            if item.id != saved.first?.id { line }
                            row(item)
                        }
                    }
                }
                chips("Type", TransactionFilter.types, \.self, title: \.rawValue.capitalized, isOn: filter.types.contains) { filter.types.formSymmetricDifference([$0]) }
                if !accounts.isEmpty {
                    chips("Accounts", accounts, \.id, title: \.name, isOn: { filter.accountIDs.contains($0.id) }) { filter.accountIDs.formSymmetricDifference([$0.id]) }
                }
                section("Categories") {
                    FlowLayout {
                        ForEach(categories) { category in
                            ToggleChip(title: category.name, symbol: category.displaySymbol, isOn: filter.categoryIDs.contains(category.id)) {
                                filter.categoryIDs.formSymmetricDifference([category.id])
                            }
                        }
                        ToggleChip(title: "No category", symbol: "questionmark", isOn: filter.noCategory) { filter.noCategory.toggle() }
                    }
                }
                section("Amount") {
                    MoneyField(title: "Lowest", text: $least).frame(minHeight: 32)
                    line
                    MoneyField(title: "Highest", text: $most).frame(minHeight: 32)
                }
                if showsSort { chips("Sort", TransactionSort.allCases, \.self, title: \.title, isOn: { filter.sort == $0 }) { filter.sort = $0 } }
                if isNarrowed {
                    section("Save for later", note: "Keeps \(summary). Using a name again replaces that filter.") {
                        ClearableTextField(title: "Name (optional)", text: $name).frame(minHeight: 32)
                        line
                        Button { save(summary, over: saved) } label: {
                            Text("Save Filter").foregroundStyle(Theme.amber).frame(maxWidth: .infinity, minHeight: 32, alignment: .leading).contentShape(.rect)
                        }
                        .buttonStyle(.press)
                    }
                }
                if let errorMessage { Text(errorMessage).foregroundStyle(Theme.error).padding(.horizontal, 4) }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 20)
        }
        .font(Theme.font(.body))
        .tint(Theme.amber)
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: least) { filter.minSen = sen(least) }
        .onChange(of: most) { filter.maxSen = sen(most) }
        // Taken off somewhere else.
        .onChange(of: filter.minSen) { _, new in if sen(least) != new { least = new.map(Money.plain) ?? "" } }
        .onChange(of: filter.maxSen) { _, new in if sen(most) != new { most = new.map(Money.plain) ?? "" } }
    }

    private func chips<Item, ID: Hashable>(_ title: String, _ items: [Item], _ id: KeyPath<Item, ID>, title name: @escaping (Item) -> String,
                                           isOn: @escaping (Item) -> Bool, tap: @escaping (Item) -> Void) -> some View {
        section(title) {
            FlowLayout {
                ForEach(items, id: id) { item in ToggleChip(title: name(item), isOn: isOn(item)) { tap(item) } }
            }
        }
    }

    private var line: some View { Rectangle().fill(Theme.divider).frame(height: 0.5) }

    private func section(_ title: String, note: String? = nil, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(Theme.font(.subheadline, weight: .medium)).foregroundStyle(Theme.muted)
                .padding(.horizontal, 4).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 8, content: content)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(Theme.background, in: .rect(cornerRadius: 20))
            if let note { Text(note).font(Theme.font(.caption)).foregroundStyle(Theme.muted).padding(.horizontal, 4) }
        }
    }

    private func row(_ item: TransactionFilter) -> some View {
        let usable = item.without(missingFrom: accounts, categories)
        return Button {
            filter = usable
            closer?.close()
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name).foregroundStyle(Theme.text)
                Text(usable.summary(accounts: accounts, categories: categories)).font(Theme.font(.caption)).foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.press)
        .contextMenu { Button("Delete", systemImage: "trash", role: .destructive) { attempt { try repository.deleteItem(item.id) } } }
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
