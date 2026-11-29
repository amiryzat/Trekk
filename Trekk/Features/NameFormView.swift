import SwiftUI

/// Add/edit sheet shared by accounts (name + provider) and categories (name only).
struct NameFormView: View {
    let title: String
    let showsProvider: Bool
    /// Throws a `RepositoryError` to show a message and keep the sheet open.
    let save: (String, Provider?) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var provider: Provider
    @State private var errorMessage: String?

    init(title: String, initialName: String, initialProvider: Provider?, showsProvider: Bool,
         save: @escaping (String, Provider?) throws -> Void) {
        self.title = title
        self.showsProvider = showsProvider
        self.save = save
        _name = State(initialValue: initialName)
        _provider = State(initialValue: initialProvider ?? .other)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                    if showsProvider {
                        Picker("Provider", selection: $provider) {
                            ForEach(Provider.allCases, id: \.self) { Text($0.displayName).tag($0) }
                        }
                    }
                }
                .listRowBackground(Theme.card)
                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(.red) }
                        .listRowBackground(Theme.card)
                }
            }
            .tint(Theme.amber)
            .themedScroll()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        do {
                            try save(name, showsProvider ? provider : nil)
                            dismiss()
                        } catch {
                            errorMessage = userMessage(for: error)
                        }
                    }
                }
            }
        }
    }
}
