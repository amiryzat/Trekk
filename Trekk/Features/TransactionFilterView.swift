import SwiftData
import SwiftUI

/// Filters for the Transactions tab: type, category and account, and the ones saved with a name.
struct TransactionFilterView: View {
    let repository: Repository
    let accounts: [Account]
    let categories: [Category]
    /// With the search and dates that are on now.
    @Binding var filter: TransactionFilter

    @Environment(\.dismiss) private var dismiss
    @Query private var items: [ItemModel]
    @State private var name = ""
    @State private var errorMessage: String?

    var body: some View {
        let saved = items.values(TransactionFilter.self).sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        let summary = filter.summary(accounts: accounts, categories: categories)

        NavigationStack {
            Form {
                Section {
                    Picker("Type", selection: $filter.type) {
                        Text("Any").tag(TransactionType?.none)
                        ForEach(TransactionFilter.types, id: \.self) { Text($0.rawValue.capitalized).tag(TransactionType?.some($0)) }
                    }
                    Picker("Category", selection: $filter.categoryID) {
                        Text("Any").tag(UUID?.none)
                        ForEach(categories) { Text($0.name).tag(UUID?.some($0.id)) }
                    }
                    Picker("Account", selection: $filter.accountID) {
                        Text("Any").tag(UUID?.none)
                        ForEach(accounts) { Text($0.name).tag(UUID?.some($0.id)) }
                    }
                }
                .listRowBackground(Theme.card)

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
                            .buttonStyle(.plain)
                        }
                        .onDelete { offsets in
                            for id in offsets.map({ saved[$0].id }) { attempt { try repository.deleteItem(id) } }
                        }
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
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Clear") { filter = TransactionFilter() }.disabled(summary.isEmpty)
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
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
