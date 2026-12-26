import SwiftData
import SwiftUI

private enum CategoryForm: Identifiable {
    case add
    case edit(Category)
    case transfer(PendingCategoryDelete)

    var id: String {
        switch self {
        case .add: "add"
        case .edit(let c): "edit-\(c.id)"
        case .transfer(let item): "transfer-\(item.id)"
        }
    }
}

private struct PendingCategoryDelete: Identifiable {
    let category: Category
    let count: Int
    var id: UUID { category.id }
}

struct CategoriesView: View {
    let repository: Repository
    @Query(sort: \CategoryModel.name) private var models: [CategoryModel]
    @State private var form: CategoryForm?
    @State private var errorMessage: String?

    private var categories: [Category] { models.map(\.value) }

    var body: some View {
        let categories = categories
        NavigationStack {
            List {
                ForEach(categories) { category in
                    Button { form = .edit(category) } label: {
                        CardRow(symbol: category.displaySymbol,
                                iconColor: Theme.categoryIcon(category.colorHex), title: category.name,
                                subtitle: category.extra.details?.joined(separator: ", "))
                    }
                    .buttonStyle(.press)
                    .cardListRow()
                    .swipeActions(allowsFullSwipe: false) {
                        // A destructive swipe button removes the row before reassignment is confirmed.
                        Button { delete(category) } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        .tint(.red)
                    }
                }
            }
            .listStyle(.plain)
            .themedScroll()
            .emptyPage(categories.isEmpty, "No categories", systemImage: "tag", "Tap + to add one.")
            .navigationTitle("Categories")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { form = .add } label: { Label("Add category", systemImage: "plus") }
                }
            }
            .sheet(item: $form) { target in
                switch target {
                case .add:
                    CategoryFormView(repository: repository, category: nil)
                case .edit(let category):
                    CategoryFormView(repository: repository, category: category)
                case .transfer(let item):
                    CategoryTransferSheet(repository: repository, item: item,
                                          targets: categories.filter { $0.id != item.id })
                        .presentationDetents([.medium, .large])
                        .presentationDragIndicator(.visible)
                        .presentationBackground(Theme.background)
                }
            }
            .alert("Couldn't delete", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private func delete(_ category: Category) {
        do {
            try repository.deleteCategory(id: category.id)
        } catch RepositoryError.inUse(let n) {
            form = .transfer(PendingCategoryDelete(category: category, count: n))
        } catch {
            errorMessage = userMessage(for: error)
        }
    }
}

private struct CategoryTransferSheet: View {
    let repository: Repository
    let item: PendingCategoryDelete
    let targets: [Category]

    @Environment(\.dismiss) private var dismiss
    @Query private var budgets: [BudgetModel]
    @State private var selection: CategoryReassignment?
    @State private var errorMessage: String?

    private var hasBudget: Bool { budgets.contains { $0.categoryID == item.id } }

    private var target: Category? {
        guard case .to(let id) = selection else { return nil }
        return targets.first { $0.id == id }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(item.count == 0
                     ? "Move linked items before deleting"
                     : "Move \(item.count) transaction\(item.count == 1 ? "" : "s") before deleting")
                    .font(Theme.font(.title3, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)

                VStack(alignment: .leading, spacing: 6) {
                    fieldLabel("From")
                    categoryLabel(item.category, fallback: "")
                    Image(systemName: "arrow.left.arrow.right")
                        .font(Theme.font(.footnote, weight: .semibold))
                        .foregroundStyle(Theme.controlAccent)
                        .frame(width: 28, height: 28)
                        .background(Theme.amberWash, in: .circle)
                        .frame(maxWidth: .infinity)
                        .accessibilityHidden(true)
                    fieldLabel("To")
                    Menu {
                        ForEach(targets) { category in
                            Button {
                                selection = .to(category.id)
                                errorMessage = nil
                            } label: {
                                Label(category.name, systemImage: category.displaySymbol)
                            }
                        }
                        if !hasBudget {
                            Button {
                                selection = .uncategorised
                                errorMessage = nil
                            } label: {
                                Label("Uncategorised", systemImage: "tag")
                            }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            categoryLabel(target, fallback: selection == .uncategorised ? "Uncategorised" : "Choose category")
                            Image(systemName: "chevron.down")
                                .font(Theme.font(.caption, weight: .semibold))
                                .foregroundStyle(Theme.muted)
                        }
                        .padding(8)
                        .background(Theme.raised, in: .rect(cornerRadius: 12))
                    }
                    .accessibilityLabel("Destination category")
                    .accessibilityValue(target?.name ?? (selection == .uncategorised ? "Uncategorised" : "Choose category"))
                    .disabled(hasBudget && targets.isEmpty)
                }
                .padding(14)
                .card(radius: 18)

                if hasBudget {
                    Text(targets.isEmpty
                         ? "Add a destination category or remove the budget in Goals."
                         : "The category’s budget will move too.")
                        .font(Theme.font(.caption))
                        .foregroundStyle(Theme.muted)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 24)
            .padding(.bottom, 12)
        }
        .safeAreaInset(edge: .bottom) {
            HStack {
                Button("Cancel", role: .cancel) { dismiss() }
                    .buttonStyle(.bordered)
                    .tint(Theme.muted)
                Spacer()
                Button("Move & Delete", role: .destructive, action: moveAndDelete)
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.amber)
                    .disabled(selection == nil)
            }
            .controlSize(.large)
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .background(Theme.background)
        }
        .alert("Couldn't move category", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func fieldLabel(_ title: String) -> some View {
        Text(title)
            .font(Theme.font(.caption, weight: .semibold))
            .foregroundStyle(Theme.muted)
    }

    private func categoryLabel(_ category: Category?, fallback: String) -> some View {
        HStack(spacing: 10) {
            IconBadge(symbol: category?.displaySymbol ?? "tag",
                      color: category.map { Theme.categoryIcon($0.colorHex) } ?? Theme.accentIcon)
            Text(category?.name ?? fallback)
                .font(Theme.font(.subheadline, weight: .semibold))
                .foregroundStyle(category == nil && selection == nil ? Theme.muted : Theme.text)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func moveAndDelete() {
        guard let selection else { return }
        do {
            try repository.deleteCategory(id: item.id, reassignment: selection)
            dismiss()
        } catch {
            errorMessage = userMessage(for: error)
        }
    }
}

/// The subcategories of the chosen category. Shows nothing when it has none.
struct SubcategoryPicker: View {
    let category: Category?
    @Binding var detail: String?

    var body: some View {
        if let category {
            let details = category.extra.details ?? []
            // One removed from the category stays on the entries that have it.
            let options = details + [detail].compactMap { $0 }.filter { !details.contains($0) }
            if !options.isEmpty {
                Picker("Subcategory", selection: $detail) {
                    Text("None").tag(String?.none)
                    ForEach(options, id: \.self) { Text($0).tag(String?.some($0)) }
                }
            }
        }
    }
}

private struct DetailLine: Identifiable {
    let id = UUID()
    /// The saved name. Nil for a new one.
    var old: String?
    var name = ""
}

private struct CategoryFormView: View {
    let repository: Repository
    let category: Category?
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var symbol: String
    @State private var colorHex: Int
    @State private var details: [DetailLine]
    @State private var isNeed: Bool?
    @State private var errorMessage: String?

    private let names = [0xFF7938: "Orange", 0x4ADE80: "Green", 0x60A5FA: "Blue", 0xA78BFA: "Violet", 0xF472B6: "Pink", 0xFACC15: "Yellow", 0xFB7185: "Rose", 0x22D3EE: "Cyan"]
    private let colors = [0xFF7938, 0x4ADE80, 0x60A5FA, 0xA78BFA, 0xF472B6, 0xFACC15, 0xFB7185, 0x22D3EE]

    init(repository: Repository, category: Category?) {
        self.repository = repository; self.category = category
        _name = State(initialValue: category?.name ?? "")
        _symbol = State(initialValue: category?.symbolName ?? "tag")
        _colorHex = State(initialValue: category?.colorHex ?? 0xFF7938)
        _details = State(initialValue: (category?.extra.details ?? []).map { DetailLine(old: $0, name: $0) })
        _isNeed = State(initialValue: category?.extra.isNeed)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") { ClearableTextField(title: "Category name", text: $name) }.listRowBackground(Theme.card)
                Section("Icon") {
                    Button { symbol = "tag" } label: {
                        Label("Automatic", systemImage: CategoryRules.suggestedSymbol(for: name))
                            .foregroundStyle(symbol == "tag" ? Theme.amber : Theme.text)
                    }
                    .buttonStyle(.press)
                    .accessibilityAddTraits(symbol == "tag" ? .isSelected : [])
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6)) {
                        ForEach(CategoryRules.symbols, id: \.self) { item in
                            Button { symbol = item } label: {
                                Image(systemName: item).frame(width: 36, height: 36)
                                    .foregroundStyle(symbol == item ? Theme.onCategorySwatch : Theme.muted)
                                    .background(symbol == item ? Color(hex: UInt32(colorHex)) : Theme.raised, in: .circle)
                            }.buttonStyle(.press).accessibilityLabel(item.replacing(".", with: " ")).accessibilityAddTraits(symbol == item ? .isSelected : [])
                        }
                    }.padding(.vertical, 6)
                }.listRowBackground(Theme.card)
                Section("Colour") {
                    HStack {
                        ForEach(colors, id: \.self) { item in
                            Button { colorHex = item } label: {
                                Circle().fill(Color(hex: UInt32(item))).frame(width: 28, height: 28)
                                    .overlay { if colorHex == item { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(Theme.onCategorySwatch) } }
                            }.buttonStyle(.press).accessibilityLabel(names[item] ?? "Colour").accessibilityAddTraits(colorHex == item ? .isSelected : [])
                        }
                    }
                }.listRowBackground(Theme.card)
                Section {
                    ForEach($details) { $line in
                        HStack(spacing: 12) {
                            Button { details.removeAll { $0.id == line.id } } label: {
                                Image(systemName: "minus.circle.fill").foregroundStyle(Theme.error)
                            }
                            .buttonStyle(.press)
                            .accessibilityLabel("Remove \(line.name.isEmpty ? "subcategory" : line.name)")
                            ClearableTextField(title: "Subcategory name", text: $line.name)
                        }
                    }
                    Button { details.append(DetailLine()) } label: { Label("Add subcategory", systemImage: "plus") }
                } header: {
                    Text("Subcategories").foregroundStyle(Theme.muted)
                } footer: {
                    Text(details.isEmpty ? "Such as Fuel and Parking under Transport." : "A new name also changes the entries using it. Entries keep a removed one.").foregroundStyle(Theme.muted)
                }
                .listRowBackground(Theme.card)
                Section {
                    Picker("Need or want", selection: $isNeed) {
                        Text("Not set").tag(Bool?.none)
                        Text("Need").tag(Bool?.some(true))
                        Text("Want").tag(Bool?.some(false))
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Need or want").foregroundStyle(Theme.muted)
                } footer: {
                    Text("Used by Money Plan.").foregroundStyle(Theme.muted)
                }
                .listRowBackground(Theme.card)
                if let errorMessage { Section { Text(errorMessage).foregroundStyle(Theme.error) }.listRowBackground(Theme.card) }
            }
            .themedForm().tint(Theme.amber)
            .navigationTitle(category == nil ? "New category" : "Edit category")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
            }
        }
    }

    private func save() {
        var extra = category?.extra ?? CategoryExtra(), names: [String] = [], renamed: [String: String] = [:]
        for line in details {
            let name = line.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            if let old = line.old, old != name { renamed[old] = name }
            if !names.contains(name) { names.append(name) }
        }
        extra.details = names.isEmpty ? nil : names
        extra.isNeed = isNeed
        do {
            if let category {
                try repository.updateCategory(id: category.id, name: name, symbolName: symbol, colorHex: colorHex, extra: extra, renamed: renamed)
            } else { try repository.createCategory(name: name, symbolName: symbol, colorHex: colorHex, extra: extra) }
            dismiss()
        } catch { errorMessage = userMessage(for: error) }
    }
}
