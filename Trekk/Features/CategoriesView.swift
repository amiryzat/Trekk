import SwiftData
import SwiftUI

private enum CategoryForm: Identifiable {
    case add
    case edit(Category)
    var id: String {
        switch self {
        case .add: "add"
        case .edit(let c): c.id.uuidString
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
    @State private var pending: PendingCategoryDelete?
    @State private var errorMessage: String?

    private var categories: [Category] { models.map(\.value) }

    var body: some View {
        NavigationStack {
            List {
                if categories.isEmpty {
                    ContentUnavailableView("No categories", systemImage: "tag", description: Text("Tap + to add one."))
                        .cardListRow()
                }
                ForEach(categories) { c in
                    Button { form = .edit(c) } label: {
                        CardRow(symbol: c.displaySymbol,
                                iconColor: Color(hex: UInt32(c.colorHex)), title: c.name)
                    }
                        .buttonStyle(.plain)
                        .cardListRow()
                }
                .onDelete { offsets in offsets.map { categories[$0] }.forEach { delete($0, reassignment: nil) } }
            }
            .listStyle(.plain)
            .themedScroll()
            .navigationTitle("Categories")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { form = .add } label: { Label("Add category", systemImage: "plus") }
                }
            }
            .sheet(item: $form) { target in
                switch target {
                case .add: CategoryFormView(repository: repository, category: nil)
                case .edit(let c): CategoryFormView(repository: repository, category: c)
                }
            }
            .confirmationDialog(
                pending.map { "\($0.category.name) is used by \($0.count) transaction\($0.count == 1 ? "" : "s")" } ?? "",
                isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                titleVisibility: .visible, presenting: pending
            ) { p in
                ForEach(categories.filter { $0.id != p.category.id }) { target in
                    Button("Move them to \(target.name) and delete") { delete(p.category, reassignment: .to(target.id)) }
                }
                Button("Make them uncategorised and delete", role: .destructive) { delete(p.category, reassignment: .uncategorised) }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Couldn't delete", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private func delete(_ category: Category, reassignment: CategoryReassignment?) {
        do {
            try repository.deleteCategory(id: category.id, reassignment: reassignment)
        } catch RepositoryError.inUse(let n) {
            pending = PendingCategoryDelete(category: category, count: n)
        } catch {
            errorMessage = userMessage(for: error)
        }
    }
}

private struct CategoryFormView: View {
    let repository: Repository
    let category: Category?
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var symbol: String
    @State private var colorHex: Int
    @State private var errorMessage: String?

    private let symbols = ["tag", "fork.knife", "cart", "car", "house", "doc.text", "bag", "film", "heart", "gift", "airplane", "graduationcap"]
    private let colors = [0xFF7938, 0x4ADE80, 0x60A5FA, 0xA78BFA, 0xF472B6, 0xFACC15, 0xFB7185, 0x22D3EE]

    init(repository: Repository, category: Category?) {
        self.repository = repository; self.category = category
        _name = State(initialValue: category?.name ?? "")
        _symbol = State(initialValue: category?.displaySymbol ?? "tag")
        _colorHex = State(initialValue: category?.colorHex ?? 0xFF7938)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") { ClearableTextField(title: "Category name", text: $name) }.listRowBackground(Theme.card)
                Section("Icon") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6)) {
                        ForEach(symbols, id: \.self) { item in
                            Button { symbol = item } label: {
                                Image(systemName: item).frame(width: 36, height: 36)
                                    .foregroundStyle(symbol == item ? Color.white : Theme.muted)
                                    .background(symbol == item ? Color(hex: UInt32(colorHex)) : Theme.raised, in: .circle)
                            }.buttonStyle(.plain).accessibilityLabel(item)
                        }
                    }.padding(.vertical, 6)
                }.listRowBackground(Theme.card)
                Section("Colour") {
                    HStack {
                        ForEach(colors, id: \.self) { item in
                            Button { colorHex = item } label: {
                                Circle().fill(Color(hex: UInt32(item))).frame(width: 28, height: 28)
                                    .overlay { if colorHex == item { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white) } }
                            }.buttonStyle(.plain).accessibilityLabel("Category colour")
                        }
                    }
                }.listRowBackground(Theme.card)
                if let errorMessage { Section { Text(errorMessage).foregroundStyle(.red) }.listRowBackground(Theme.card) }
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
        do {
            if let category { try repository.updateCategory(id: category.id, name: name, symbolName: symbol, colorHex: colorHex) }
            else { try repository.createCategory(name: name, symbolName: symbol, colorHex: colorHex) }
            dismiss()
        } catch { errorMessage = userMessage(for: error) }
    }
}

extension Category {
    /// The icon to draw. "tag" is the stored default, so a default category (e.g. Subscriptions) created
    /// before icons were stored still gets its own icon. Every place that draws a category uses this.
    var displaySymbol: String { symbolName == "tag" ? categorySymbol(name) : symbolName }
}

/// Icons for the default categories; anything else gets a tag.
func categorySymbol(_ name: String?) -> String {
    switch name?.lowercased() {
    case "food": "fork.knife"
    case "groceries": "cart"
    case "transport": "car"
    case "bills": "doc.text"
    case "subscriptions": "arrow.triangle.2.circlepath"
    case "shopping": "bag"
    case "entertainment": "film"
    case "health": "heart"
    default: "tag"
    }
}
