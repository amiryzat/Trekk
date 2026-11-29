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
                    Button { form = .edit(c) } label: { CardRow(symbol: categorySymbol(c.name), title: c.name) }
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
                case .add: NameFormView(title: "New category", initialName: "", initialProvider: nil, showsProvider: false) { name, _, _ in
                    try repository.createCategory(name: name)
                }
                case .edit(let c): NameFormView(title: "Edit category", initialName: c.name, initialProvider: nil, showsProvider: false) { name, _, _ in
                    try repository.updateCategory(id: c.id, name: name)
                }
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
