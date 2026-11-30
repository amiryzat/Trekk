import SwiftUI

struct TransactionFormView: View {
    let repository: Repository
    let accounts: [Account]
    let categories: [Category]
    let editing: Transaction?

    @Environment(\.dismiss) private var dismiss
    @State private var type: TransactionType
    @State private var amountText: String
    @State private var date: Date
    @State private var accountID: UUID?
    @State private var destinationID: UUID?
    @State private var categoryID: UUID?
    @State private var merchant: String
    @State private var note: String
    @State private var errorMessage: String?
    @State private var showDeleteConfirm = false

    init(repository: Repository, accounts: [Account], categories: [Category], editing: Transaction?) {
        self.repository = repository
        self.accounts = accounts
        self.categories = categories
        self.editing = editing
        _type = State(initialValue: editing?.type ?? .expense)
        _amountText = State(initialValue: editing?.amountSen.map(Money.plain) ?? "")
        _date = State(initialValue: editing?.occurredAt ?? .now)
        _accountID = State(initialValue: editing?.accountID ?? accounts.first?.id)
        _destinationID = State(initialValue: editing?.destinationAccountID)
        _categoryID = State(initialValue: editing?.categoryID)
        _merchant = State(initialValue: editing?.merchant ?? "")
        _note = State(initialValue: editing?.note ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Type", selection: $type) {
                        ForEach([TransactionType.expense, .income, .transfer, .refund], id: \.self) {
                            Text($0.rawValue.capitalized).tag($0)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: type) { _, new in
                        if new == .transfer { categoryID = nil } else { destinationID = nil }
                    }
                }
                .listRowBackground(Theme.card)
                Section("Amount (RM)") {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("RM").font(Theme.font(.title2, weight: .semibold)).foregroundStyle(Theme.amber)
                            .accessibilityHidden(true)
                        TextField("0.00", text: $amountText)
                            .font(Theme.font(.largeTitle, weight: .semibold))
                            .keyboardType(.decimalPad)
                            .onChange(of: amountText) { _, new in
                                let limited = Money.limitDecimals(new)
                                if limited != new { amountText = limited }
                            }
                            .accessibilityLabel("Amount in ringgit")
                    }
                    // Hide the hint while the user is mid-entry ("12." is still being typed).
                    if !amountText.isEmpty, !amountText.hasSuffix("."),
                       case .failure(let e) = Money.parse(amountText) {
                        Text(message(for: e)).font(Theme.font(.caption)).foregroundStyle(.red)
                    }
                }
                .listRowBackground(Theme.card)
                Section {
                    DatePicker("Date", selection: $date)
                        .environment(\.calendar, Ledger.calendar)
                        .environment(\.timeZone, Ledger.timeZone)
                    Picker(accountLabel, selection: $accountID) {
                        Text("Choose…").tag(UUID?.none)
                        ForEach(accounts) { Text($0.name).tag(UUID?.some($0.id)) }
                    }
                    if type == .transfer {
                        Picker("To account", selection: $destinationID) {
                            Text("Choose…").tag(UUID?.none)
                            ForEach(accounts) { Text($0.name).tag(UUID?.some($0.id)) }
                        }
                    } else {
                        Picker("Category", selection: $categoryID) {
                            Text("None").tag(UUID?.none)
                            ForEach(categories) { Text($0.name).tag(UUID?.some($0.id)) }
                        }
                    }
                }
                .listRowBackground(Theme.card)
                Section("Details") {
                    TextField("Merchant (optional)", text: $merchant)
                    TextField("Note (optional)", text: $note)
                }
                .listRowBackground(Theme.card)
                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(.red) }
                        .listRowBackground(Theme.card)
                }
                if editing != nil {
                    Section {
                        Button("Delete Transaction", role: .destructive, action: { showDeleteConfirm = true })
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                    .listRowBackground(Theme.card)
                }
            }
            .tint(Theme.amber)
            .themedForm()
            .navigationTitle(editing == nil ? "New transaction" : "Edit transaction")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
            }
            .alert("Delete Transaction", isPresented: $showDeleteConfirm) {
                Button("Delete", role: .destructive, action: deleteTransaction)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This transaction will be permanently removed.")
            }
        }
    }

    private var accountLabel: String {
        switch type {
        case .transfer: "From account"
        case .expense: "Paid from"
        case .income, .refund: "Received in"
        case .balanceIncrease, .balanceDecrease: "Account"
        }
    }

    private func deleteTransaction() {
        guard let editing else { return }
        do {
            try repository.deleteTransaction(id: editing.id)
            dismiss()
        } catch {
            errorMessage = userMessage(for: error)
        }
    }

    private func save() {
        switch Money.parse(amountText) {
        case .failure(let e):
            errorMessage = message(for: e)
            return
        case .success(let sen):
            let draft = TransactionDraft(
                type: type, amountSen: sen, occurredAt: date, accountID: accountID,
                destinationAccountID: type == .transfer ? destinationID : nil,
                categoryID: type == .transfer ? nil : categoryID,
                merchant: merchant, note: note, source: editing?.source ?? .manual,
                paymentMethod: editing?.paymentMethod,
                providerReference: editing?.providerReference,
                linkedTransactionID: editing?.linkedTransactionID)
            do {
                if let editing { try repository.updateTransaction(id: editing.id, draft) } else { try repository.addTransaction(draft) }
                dismiss()
            } catch {
                errorMessage = userMessage(for: error)
            }
        }
    }
}
