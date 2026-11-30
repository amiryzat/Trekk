import SwiftUI

/// Add/edit sheet shared by accounts (name + provider) and categories (name only).
struct NameFormView: View {
    let title: String
    let showsProvider: Bool
    let showsBalance: Bool
    /// Throws a `RepositoryError` to show a message and keep the sheet open.
    let save: (String, Provider?, Int?) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var provider: Provider
    @State private var balanceText: String
    @State private var errorMessage: String?

    init(title: String, initialName: String, initialProvider: Provider?, showsProvider: Bool,
         initialBalanceSen: Int? = nil,
         save: @escaping (String, Provider?, Int?) throws -> Void) {
        self.title = title
        self.showsProvider = showsProvider
        self.showsBalance = initialBalanceSen != nil
        self.save = save
        _name = State(initialValue: initialName)
        _provider = State(initialValue: initialProvider ?? .other)
        _balanceText = State(initialValue: initialBalanceSen == 0 ? "" : initialBalanceSen.map(Money.plain) ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        TextField("Name", text: $name)
                        if !name.isEmpty {
                            Button { name = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Clear name")
                        }
                    }
                    if showsProvider {
                        Picker("Provider", selection: $provider) {
                            ForEach(Provider.allCases, id: \.self) { Text($0.displayName).tag($0) }
                        }
                    }
                    if showsBalance {
                        HStack(spacing: 8) {
                            Text("RM")
                                .foregroundStyle(Theme.amber)
                                .accessibilityHidden(true)
                            TextField("0.00", text: $balanceText)
                                .keyboardType(.numbersAndPunctuation)
                                .onChange(of: balanceText) { _, new in
                                    let limited = Money.limitDecimals(new)
                                    if limited != new { balanceText = limited }
                                }
                                .accessibilityLabel("Opening balance in ringgit")
                            if !balanceText.isEmpty {
                                Button { balanceText = "" } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Clear opening balance")
                            }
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
                            var parsedBalance: Int? = nil
                            if showsBalance {
                                let cleaned = balanceText.trimmingCharacters(in: .whitespacesAndNewlines)
                                if !cleaned.isEmpty {
                                    switch Money.parseBalance(cleaned) {
                                    case .success(let sen): parsedBalance = sen
                                    case .failure:
                                        errorMessage = "Invalid balance amount."
                                        return
                                    }
                                } else {
                                    parsedBalance = 0
                                }
                            }
                            try save(name, showsProvider ? provider : nil, parsedBalance)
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
