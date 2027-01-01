import SwiftUI

/// The form row that chooses a category or one of its subcategories. Tapping opens the main ones as icons.
struct CategoryPicker: View {
    var title = "Category"
    let categories: [Category]
    @Binding var selection: CategoryPick
    /// What no category is called.
    var none = "None"
    /// Money in: its categories come first.
    var income = false
    /// A word under the title, such as "Auto" for a suggestion.
    var note: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// For what counts per main category, such as a budget.
    private var onlyMain = false
    @State private var isOpen = false

    init(title: String = "Category", categories: [Category], selection: Binding<CategoryPick>, none: String = "None", income: Bool = false, note: String? = nil) {
        (self.title, self.categories, _selection, self.none, self.income, self.note) = (title, categories, selection, none, income, note)
    }

    /// Only main categories.
    init(title: String = "Category", categories: [Category], main: Binding<UUID?>, none: String = "None") {
        self.init(title: title, categories: categories, selection: Binding(get: { CategoryPick(main: main.wrappedValue) }, set: { main.wrappedValue = $0.categoryID }), none: none)
        onlyMain = true
    }

    var body: some View {
        let chosen = categories.first { $0.id == selection.categoryID }
        let detail = chosen?.subcategory(of: selection)
        let motion: Animation? = reduceMotion ? nil : .spring(duration: 0.4, bounce: 0.25)
        Button { isOpen = true } label: {
            // Room for two lines whatever is shown, so a suggestion that arrives while the user types moves nothing.
            ZStack(alignment: .leading) {
                VStack(spacing: 1) {
                    Text(" ")
                    Text(" ").font(Theme.font(.caption))
                }
                .hidden()
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title).foregroundStyle(Theme.text)
                        if let note {
                            Text(note).font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                                .transition(.offset(y: 6).combined(with: .opacity))
                        }
                    }
                    Spacer(minLength: 8)
                    // The new category drops into the old one's place.
                    ZStack(alignment: .trailing) {
                        HStack(spacing: 8) {
                            VStack(alignment: .trailing, spacing: 1) {
                                Text(detail?.name ?? chosen?.name ?? none).foregroundStyle(Theme.muted).lineLimit(1)
                                if detail != nil, let chosen { Text(chosen.name).font(Theme.font(.caption)).foregroundStyle(Theme.muted).lineLimit(1) }
                            }
                            // As it looks on the page that chooses it. One size, so the words always end at the same place.
                            if let chosen {
                                TrekkGlyph(chosen.symbol(of: selection), size: 20)
                                    .foregroundStyle(Theme.onCategorySwatch)
                                    .frame(width: 32, height: 32)
                                    .background(Color(hex: UInt32(chosen.displayColor)), in: .circle)
                            }
                        }
                        .id(selection)
                        .transition(.asymmetric(insertion: .offset(y: -12).combined(with: .scale(scale: 0.85, anchor: .trailing)).combined(with: .opacity), removal: .opacity))
                    }
                    TrekkGlyph("chevron.right", size: 14).foregroundStyle(Theme.muted)
                }
            }
            .animation(motion, value: selection)
            .animation(motion, value: note)
            .contentShape(.rect)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue([detail?.name, chosen?.name ?? none, note].compactMap(\.self).joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
        .sheet(isPresented: $isOpen) {
            CategoryChoice(title: title, categories: categories.inOrder(income: income), selection: selection, none: none, onlyMain: onlyMain) { selection = $0 }
        }
    }
}

extension Binding where Value == CategoryPick {
    /// A category and its subcategory, where a record keeps them apart.
    static func pick<Entry: Subcategorised & Sendable>(_ category: Binding<UUID?>, _ entry: Binding<Entry>) -> Binding<CategoryPick> {
        Binding(get: { CategoryPick(category.wrappedValue, entry.wrappedValue) }, set: {
            category.wrappedValue = $0.categoryID
            entry.wrappedValue.take($0)
        })
    }
}

private struct CategoryChoice: View {
    let title: String
    let categories: [Category]
    let selection: CategoryPick
    let none: String
    let onlyMain: Bool
    let choose: (CategoryPick) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var opened: UUID?

    private struct Match: Identifiable {
        let category: Category
        var detail: Subcategory?
        var id: UUID { detail?.id ?? category.id }
    }

    private var matches: [Match] {
        let typed = SearchText(search)
        return categories.flatMap { category in
            (typed.finds(category.name) ? [Match(category: category)] : [])
                + (onlyMain ? [] : category.choices).filter { typed.finds($0.name) }.map { Match(category: category, detail: $0) }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    SearchField(text: $search)
                    if search.isEmpty { grid } else { list }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.immediately)
            .background(Theme.background)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .navigationDestination(item: $opened) { id in
                if let category = categories.first(where: { $0.id == id }) { details(category) }
            }
        }
        .tint(Theme.amber)
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.background)
    }

    private var grid: some View {
        ChoiceGrid {
            ForEach(categories) { category in
                ChoiceCell(name: category.name, symbol: category.displaySymbol, color: category.displayColor, isOn: category.id == selection.categoryID) {
                    if onlyMain || category.choices.isEmpty { pick(CategoryPick(category)) } else { opened = category.id }
                }
            }
            ChoiceCell(name: none, symbol: "nosign", color: nil, isOn: selection.categoryID == nil) { pick(CategoryPick()) }
        }
    }

    /// The category itself first, then its subcategories.
    private func details(_ category: Category) -> some View {
        let isHere = selection.categoryID == category.id, chosen = isHere ? category.subcategory(of: selection)?.id : nil
        return ScrollView {
            VStack(spacing: 20) {
                Button { pick(CategoryPick(category)) } label: {
                    HStack(spacing: 12) {
                        IconBadge(symbol: category.displaySymbol, color: Theme.categoryIcon(category.displayColor))
                        Text("Use \(category.name)").font(Theme.font(.headline)).foregroundStyle(Theme.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if isHere, chosen == nil { TrekkGlyph("checkmark", size: 15).font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.amber) }
                    }
                    .padding(14)
                    .background(Theme.card, in: .rect(cornerRadius: 18))
                    .contentShape(.rect)
                }
                .buttonStyle(.press)
                .accessibilityAddTraits(isHere && chosen == nil ? .isSelected : [])
                ChoiceGrid {
                    ForEach(category.choices) { detail in
                        ChoiceCell(name: detail.name, symbol: detail.symbol(in: category), color: category.displayColor, isOn: detail.id == chosen) {
                            pick(CategoryPick(category, detail))
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(Theme.background)
        .navigationTitle(category.name)
    }

    @ViewBuilder private var list: some View {
        let matches = matches
        if matches.isEmpty {
            Text("No categories found").font(Theme.font(.subheadline)).foregroundStyle(Theme.muted).padding(.top, 40)
        } else {
            VStack(spacing: 0) {
                ForEach(matches) { match in
                    if match.id != matches.first?.id { Rectangle().fill(Theme.divider).frame(height: 0.5).padding(.leading, 66).padding(.trailing, 14) }
                    Button { pick(CategoryPick(match.category, match.detail)) } label: {
                        CardRow(symbol: match.detail?.symbol(in: match.category) ?? match.category.displaySymbol, iconColor: Theme.categoryIcon(match.category.displayColor),
                                title: match.detail?.name ?? match.category.name, subtitle: match.detail == nil ? nil : match.category.name, drawsCard: false)
                    }
                    .buttonStyle(.press)
                }
            }
            .background(Theme.card, in: .rect(cornerRadius: 18))
        }
    }

    private func pick(_ pick: CategoryPick) {
        choose(pick)
        dismiss()
    }
}

struct ChoiceGrid<Content: View>: View {
    @ViewBuilder let content: Content
    @ScaledMetric(relativeTo: .caption) private var width = 78.0

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: width), spacing: 4, alignment: .top)], spacing: 16) { content }
    }
}

/// An icon in a circle with its name below.
struct ChoiceCell: View {
    let name: String
    let symbol: String
    let color: Int?
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 7) {
                TrekkGlyph(symbol, size: 24)
                    .foregroundStyle(color == nil ? Theme.muted : Theme.onCategorySwatch)
                    .frame(width: 54, height: 54)
                    .background(color.map { Color(hex: UInt32($0)) } ?? Theme.raised, in: .circle)
                    .padding(4)
                    .overlay { if isOn { Circle().strokeBorder(Theme.controlAccent, lineWidth: 2.5) } }
                Text(name)
                    .font(Theme.font(.caption, weight: isOn ? .semibold : .regular))
                    .foregroundStyle(isOn ? Theme.amber : Theme.text)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity, alignment: .top)
            .contentShape(.rect)
        }
        .buttonStyle(.press)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
