import SwiftUI

/// The form row that chooses a category. Tapping opens all of them as icons.
struct CategoryPicker: View {
    var title = "Category"
    let categories: [Category]
    @Binding var selection: UUID?
    /// Given where the form also keeps a subcategory: the search can pick one directly.
    var detail: Binding<String?>?
    /// What no category is called.
    var none = "None"
    /// Money in: its categories come first.
    var income = false
    @State private var isOpen = false

    var body: some View {
        let chosen = categories.first { $0.id == selection }
        Button { isOpen = true } label: {
            HStack(spacing: 8) {
                Text(title).foregroundStyle(Theme.text)
                Spacer(minLength: 8)
                if let chosen {
                    Image(systemName: chosen.displaySymbol).foregroundStyle(Theme.categoryIcon(chosen.displayColor))
                }
                Text(chosen?.name ?? none).foregroundStyle(Theme.amber).lineLimit(1)
                Image(systemName: "chevron.right").font(Theme.font(.caption, weight: .semibold)).foregroundStyle(Theme.muted)
            }
            .contentShape(.rect)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(chosen?.name ?? none)
        .accessibilityAddTraits(.isButton)
        .sheet(isPresented: $isOpen) {
            CategoryChoice(title: title, categories: categories.inOrder(income: income), selection: selection, none: none) { id, name in
                selection = id
                if let detail, let name { detail.wrappedValue = name }
            }
        }
    }
}

private struct CategoryChoice: View {
    let title: String
    let categories: [Category]
    let selection: UUID?
    let none: String
    let choose: (UUID?, String?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @ScaledMetric(relativeTo: .caption) private var width = 78.0

    private struct Match: Identifiable {
        let category: Category
        var detail: String?
        var id: String { "\(category.id)|\(detail ?? "")" }
    }

    private var matches: [Match] {
        categories.flatMap { category in
            (category.name.localizedStandardContains(search) ? [Match(category: category)] : [])
                + (category.extra.details ?? []).filter { $0.localizedStandardContains(search) }.map { Match(category: category, detail: $0) }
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
        }
        .tint(Theme.amber)
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.background)
    }

    private var grid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: width), spacing: 4, alignment: .top)], spacing: 16) {
            ForEach(categories) { category in
                cell(category.name, symbol: category.displaySymbol, color: Color(hex: UInt32(category.displayColor)), id: category.id)
            }
            cell(none, symbol: "nosign", color: nil, id: nil)
        }
    }

    private func cell(_ name: String, symbol: String, color: Color?, id: UUID?) -> some View {
        let isOn = id == selection
        return Button { pick(id) } label: {
            VStack(spacing: 7) {
                Image(systemName: symbol)
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(color == nil ? Theme.muted : Theme.onCategorySwatch)
                    .frame(width: 54, height: 54)
                    .background(color ?? Theme.raised, in: .circle)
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

    @ViewBuilder private var list: some View {
        let matches = matches
        if matches.isEmpty {
            Text("No categories found").font(Theme.font(.subheadline)).foregroundStyle(Theme.muted).padding(.top, 40)
        } else {
            VStack(spacing: 0) {
                ForEach(matches) { match in
                    if match.id != matches.first?.id { Rectangle().fill(Theme.divider).frame(height: 0.5).padding(.leading, 66) }
                    Button { pick(match.category.id, match.detail) } label: {
                        CardRow(symbol: match.category.displaySymbol, iconColor: Theme.categoryIcon(match.category.displayColor),
                                title: match.detail ?? match.category.name, subtitle: match.detail == nil ? nil : match.category.name, drawsCard: false)
                    }
                    .buttonStyle(.press)
                }
            }
            .background(Theme.card, in: .rect(cornerRadius: 18))
        }
    }

    private func pick(_ id: UUID?, _ detail: String? = nil) {
        choose(id, detail)
        dismiss()
    }
}

/// The subcategories of the chosen category as chips; tapping the chosen one again takes it off. Shows nothing when it has none.
struct SubcategoryPicker: View {
    let category: Category?
    @Binding var detail: String?

    var body: some View {
        if let category {
            let details = category.extra.details ?? []
            // One removed from the category stays on the entries that have it.
            let options = details + [detail].compactMap { $0 }.filter { !details.contains($0) }
            if !options.isEmpty {
                ChoiceChips(items: options, selection: Binding(get: { detail ?? "" }, set: { detail = $0 == detail ? nil : $0 }), title: { $0 })
                    .contentMargins(.horizontal, 16, for: .scrollContent)
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                    .accessibilityLabel("Subcategory")
            }
        }
    }
}
