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

    /// The kinds that open in place, one at a time. All closed they fit on the panel without scrolling.
    private enum Kind { case accounts, categories, amount, sort, saved }

    @Environment(\.panelCloser) private var closer
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query private var items: [ItemModel]
    @State private var opened: Kind?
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
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        RollingText(count == 1 ? "1 transaction" : "\(count) transactions", font: Theme.font(.subheadline), color: Theme.muted)
                        Spacer()
                        Button("Clear") { filter = TransactionFilter().withDates(of: filter) }
                            .buttonStyle(.press).foregroundStyle(Theme.amber)
                            .disabled(!isNarrowed)
                    }
                    .font(Theme.font(.subheadline))
                    .padding(.horizontal, 4)
                    .id("top")

                    types
                    VStack(spacing: 0) {
                        if !accounts.isEmpty {
                            let chosen = accounts.filter { filter.accountIDs.contains($0.id) }.map(\.name)
                            row(.accounts, "Accounts", words(chosen), isOn: !chosen.isEmpty) { accountCells }
                            line
                        }
                        let chosen = categories.flatMap(chosenNames) + (filter.noCategory ? ["No category"] : [])
                        row(.categories, "Categories", words(chosen), isOn: !chosen.isEmpty) { categoryCells }
                        line
                        let amount = filter.parts(accounts: [], categories: []).first { $0.part == .amount }?.label
                        row(.amount, "Amount", amount ?? "Any", isOn: amount != nil) {
                            VStack(spacing: 8) {
                                MoneyField(title: "Lowest", text: $least).frame(minHeight: 32)
                                line
                                MoneyField(title: "Highest", text: $most).frame(minHeight: 32)
                            }
                            .padding(.horizontal, 14)
                        }
                        if showsSort {
                            line
                            row(.sort, "Sort", filter.sort.title, isOn: filter.sort != .newest) { sortCells }
                        }
                        if !saved.isEmpty || isNarrowed {
                            line
                            row(.saved, "Saved filters", saved.isEmpty ? "None" : "\(saved.count)", isOn: false) {
                                savedFilters(saved, summary: isNarrowed ? summary : nil).padding(.horizontal, 14)
                            }
                        }
                    }
                    .background(Theme.background, in: .rect(cornerRadius: 20))
                    .clipShape(.rect(cornerRadius: 20))
                    if let errorMessage { Text(errorMessage).foregroundStyle(Theme.error).padding(.horizontal, 4) }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 20)
            }
            .onChange(of: saved.isEmpty && !isNarrowed) { _, none in if none, opened == .saved { opened = nil } }  // its row is gone
            .onChange(of: opened) { _, kind in
                guard let kind else { return }
                // A list taller than the panel starts at its beginning.
                let cells = kind == .accounts ? accounts.count : kind == .categories ? categories.count + 1 : 0
                withAnimation(motion) { scroll.scrollTo(kind, anchor: cells > (textSize >= .xxLarge ? 6 : 14) ? .top : nil) }
            }
            .task {
                closer?.closed = {
                    opened = nil
                    scroll.scrollTo("top")
                }
            }
        }
        .font(Theme.font(.body))
        .tint(Theme.amber)
        .scrollDismissesKeyboard(.immediately)
        .onChange(of: least) { filter.minSen = sen(least) }
        .onChange(of: most) { filter.maxSen = sen(most) }
        // Taken off somewhere else.
        .onChange(of: filter.minSen) { _, new in if sen(least) != new { least = new.map(Money.plain) ?? "" } }
        .onChange(of: filter.maxSen) { _, new in if sen(most) != new { most = new.map(Money.plain) ?? "" } }
    }

    private var motion: Animation? { reduceMotion ? nil : .snappy }
    private var isLarge: Bool { textSize.isAccessibilitySize }

    private func words(_ chosen: [String]) -> String {
        chosen.isEmpty ? "All" : chosen.count == 1 ? chosen[0] : "\(chosen.count) chosen"
    }

    // MARK: Parts

    private var types: some View {
        LazyVGrid(columns: Array(repeating: GridItem(spacing: 8), count: isLarge ? 2 : 4), spacing: 8) {
            ForEach(TransactionFilter.types, id: \.self) { type in
                let isOn = filter.types.contains(type)
                Button { filter.types.formSymmetricDifference([type]) } label: {
                    Text(type.rawValue.capitalized)
                        .font(Theme.font(.subheadline, weight: .semibold))
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(isOn ? Theme.onSelected : Theme.text)
                        .padding(.horizontal, 6)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(isOn ? Theme.selected : Theme.raised, in: .capsule)
                }
                .buttonStyle(.press)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }

    /// What is chosen, and under it the choices once it is tapped.
    private func row(_ kind: Kind, _ title: String, _ value: String, isOn: Bool, @ViewBuilder _ content: () -> some View) -> some View {
        let isOpen = opened == kind
        return VStack(spacing: 0) {
            Button { withAnimation(motion) { opened = isOpen ? nil : kind } } label: {
                HStack(spacing: 8) {
                    Text(title).lineLimit(1).foregroundStyle(Theme.text).layoutPriority(1)
                    Spacer(minLength: 8)
                    Text(value).lineLimit(1).foregroundStyle(isOn ? Theme.amber : Theme.muted)
                    TrekkGlyph("chevron.down", size: 12).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.muted)
                        .rotationEffect(.degrees(isOpen ? -180 : 0))
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 50)
                .contentShape(.rect)
            }
            .buttonStyle(.press)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(title)
            .accessibilityValue("\(value), \(isOpen ? "expanded" : "collapsed")")
            if isOpen { content().padding(.bottom, 12).transition(.opacity) }
        }
        .clipped()
        .id(kind)
    }

    private func cells(@ViewBuilder _ content: () -> some View) -> some View {
        // One column before a long word such as Entertainment would be cut in two.
        LazyVGrid(columns: Array(repeating: GridItem(spacing: 6), count: textSize >= .xxLarge ? 1 : 2), spacing: 4, content: content).padding(.horizontal, 6)
    }

    private func cell(_ title: String, isOn: Bool, @ViewBuilder icon: () -> some View, tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            HStack(spacing: 8) {
                icon()
                Text(title).font(Theme.font(.subheadline)).foregroundStyle(Theme.text)
                    .lineLimit(2).multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if isOn { TrekkGlyph("checkmark", size: 13).font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.amber) }
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(isOn ? Theme.amberWash : .clear, in: .rect(cornerRadius: 12))
            .contentShape(.rect)
        }
        .buttonStyle(.press)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }

    private func icon(_ symbol: String) -> some View {
        TrekkGlyph(symbol, size: 18).foregroundStyle(Theme.muted).frame(width: 22, height: 22)
    }

    private var accountCells: some View {
        cells {
            ForEach(accounts.inOrder) { account in
                cell(account.name, isOn: filter.accountIDs.contains(account.id)) {
                    if account.style.payLaterAccountID != nil {
                        AccountLogo(style: account.style, ink: Theme.muted, size: 22)
                    } else if let logo = account.style.logo {
                        Image(logo.imageName).resizable().scaledToFill().frame(width: 22, height: 22).clipShape(.rect(cornerRadius: 6))
                    } else {
                        icon(account.style.icon.symbolName)
                    }
                } tap: { filter.accountIDs.formSymmetricDifference([account.id]) }
            }
        }
    }

    /// Chosen as a whole or in part.
    private func isChosen(_ category: Category) -> Bool { filter.categoryIDs.contains(category.id) || !chosenDetails(category).isEmpty }
    private func chosenDetails(_ category: Category) -> [Subcategory] {
        filter.subcategoryIDs.isEmpty ? [] : category.subcategories.filter { filter.subcategoryIDs.contains($0.id) }
    }
    private func chosenNames(_ category: Category) -> [String] {
        filter.categoryIDs.contains(category.id) ? [category.name] : chosenDetails(category).map(\.name)
    }

    private var categoryCells: some View {
        VStack(alignment: .leading, spacing: 10) {
            cells {
                ForEach(categories) { category in
                    let isOn = isChosen(category)
                    cell(category.name, isOn: isOn) { icon(category.displaySymbol) } tap: {
                        filter.subcategoryIDs.subtract(chosenDetails(category).map(\.id))
                        if isOn { filter.categoryIDs.remove(category.id) } else { filter.categoryIDs.insert(category.id) }
                    }
                }
                cell("No category", isOn: filter.noCategory) { icon("questionmark") } tap: { filter.noCategory.toggle() }
            }
            // Narrowing what was chosen: the whole category until one of its subcategories is tapped.
            ForEach(categories.filter { isChosen($0) && !$0.choices.isEmpty }) { category in
                Text(category.name).font(Theme.font(.caption, weight: .semibold)).foregroundStyle(Theme.muted).padding(.leading, 14)
                    .accessibilityAddTraits(.isHeader)
                cells {
                    ForEach(category.choices) { detail in
                        cell(detail.name, isOn: filter.subcategoryIDs.contains(detail.id)) { icon(detail.symbol(in: category)) } tap: {
                            filter.subcategoryIDs.formSymmetricDifference([detail.id])
                            if chosenDetails(category).isEmpty { filter.categoryIDs.insert(category.id) } else { filter.categoryIDs.remove(category.id) }
                        }
                    }
                }
            }
        }
    }

    private var sortCells: some View {
        cells {
            ForEach(TransactionSort.allCases, id: \.self) { sort in
                cell(sort.title, isOn: filter.sort == sort) { EmptyView() } tap: { filter.sort = sort }
            }
        }
    }

    /// `summary`: what would be saved now.
    private func savedFilters(_ saved: [TransactionFilter], summary: String?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(saved) { item in
                if item.id != saved.first?.id { line }
                row(item)
            }
            if let summary {
                if !saved.isEmpty { line }
                ClearableTextField(title: "Name (optional)", text: $name).frame(minHeight: 32)
                line
                Button { save(summary, over: saved) } label: {
                    Text("Save Filter").foregroundStyle(Theme.amber).frame(maxWidth: .infinity, minHeight: 32, alignment: .leading).contentShape(.rect)
                }
                .buttonStyle(.press)
                Text("Keeps \(summary). Using a name again replaces that filter.").font(Theme.font(.caption)).foregroundStyle(Theme.muted)
            }
        }
    }

    private var line: some View { Rectangle().fill(Theme.divider).frame(height: 0.5) }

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
        .contextMenu { Button("Delete", glyph: "trash", role: .destructive) { attempt { try repository.deleteItem(item.id) } } }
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
