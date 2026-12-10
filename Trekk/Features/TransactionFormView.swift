import SwiftUI

struct TransactionFormView: View {
    let repository: Repository
    let accounts: [Account]
    let categories: [Category]
    let editing: Transaction?
    private let captureDraft: TransactionDraft?

    @Environment(\.dismiss) private var dismiss
    @State private var type: TransactionType
    @State private var amountText: String
    @State private var date: Date
    @State private var accountID: UUID?
    @State private var destinationID: UUID?
    @State private var categoryID: UUID?
    @State private var manuallyPickedCategory = false
    @State private var showsAutomaticCategory: Bool
    @State private var merchant: String
    @State private var paymentMethod: PaymentMethod?
    @State private var note: String
    @State private var errorMessage: String?
    @State private var showDeleteConfirm = false

    init(repository: Repository, accounts: [Account], categories: [Category], editing: Transaction?, captureDraft: TransactionDraft? = nil) {
        self.repository = repository
        self.accounts = accounts
        self.categories = categories
        self.editing = editing
        self.captureDraft = captureDraft
        _type = State(initialValue: editing?.type ?? .expense)
        _amountText = State(initialValue: (editing?.amountSen ?? captureDraft?.amountSen).map(Money.plain) ?? "")
        _date = State(initialValue: editing?.occurredAt ?? captureDraft?.occurredAt ?? .now)
        _accountID = State(initialValue: editing?.accountID ?? (captureDraft == nil ? accounts.first?.id : nil))
        _destinationID = State(initialValue: editing?.destinationAccountID)
        _categoryID = State(initialValue: editing?.categoryID ?? captureDraft?.categoryID)
        _showsAutomaticCategory = State(initialValue: editing?.categoryIsAutomatic == true)
        _merchant = State(initialValue: editing?.merchant ?? captureDraft?.merchant ?? "")
        _note = State(initialValue: editing?.note ?? "")
        _paymentMethod = State(initialValue: editing?.paymentMethod ?? captureDraft?.paymentMethod)
    }

    var body: some View {
        NavigationStack {
            Form {
                if captureDraft != nil {
                    Section {
                        Text("Check the scanned amount, merchant and date, then choose the paying account. Nothing is recorded until you tap Save.")
                        if captureDraft?.occurredAt == nil { Text("No receipt date was recognised. The date below defaults to today; change it if needed.") }
                    }
                        .listRowBackground(Theme.card)
                }
                Section {
                    Picker("Type", selection: $type) {
                        ForEach([TransactionType.expense, .income, .transfer, .refund], id: \.self) {
                            Text($0.rawValue.capitalized).tag($0)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: type) { _, new in
                        if new == .transfer {
                            categoryID = nil
                            showsAutomaticCategory = false
                        } else {
                            destinationID = nil
                            suggestCategory()
                        }
                    }
                }
                .listRowBackground(Theme.card)
                Section("Amount (RM)") {
                    MoneyField(text: $amountText, large: true)
                    // Hide the hint while the user is mid-entry ("12." is still being typed).
                    if !amountText.isEmpty, !amountText.hasSuffix("."),
                       case .failure(let e) = Money.parse(amountText) {
                        Text(message(for: e)).font(Theme.font(.caption)).foregroundStyle(Theme.error)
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
                        Picker("Category", selection: categorySelection) {
                            Text("None").tag(UUID?.none)
                            ForEach(categories) { Text($0.name).tag(UUID?.some($0.id)) }
                        }
                        if showsAutomaticCategory {
                            Text("Auto · Save to confirm")
                                .font(Theme.font(.caption))
                                .foregroundStyle(Theme.muted)
                        }
                    }
                }
                .listRowBackground(Theme.card)
                Section("Details") {
                    ClearableTextField(title: "Merchant (optional)", text: $merchant)
                    ClearableTextField(title: "Note (optional)", text: $note)
                    Picker("Payment method", selection: $paymentMethod) {
                        Text("None").tag(PaymentMethod?.none)
                        ForEach(PaymentMethod.allCases, id: \.self) { method in
                            Text(method.displayName).tag(PaymentMethod?.some(method))
                        }
                    }
                    if let metadata = editing?.csvMetadata?.data(using: .utf8),
                       let fields = try? JSONDecoder().decode([String: String].self, from: metadata),
                       let labels = fields["labels"], !labels.isEmpty {
                        LabeledContent("Imported labels", value: labels)
                    }
                }
                .listRowBackground(Theme.card)
                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(Theme.error) }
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
            .onChange(of: merchant, initial: true) { suggestCategory() }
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

    private var categorySelection: Binding<UUID?> {
        Binding(get: { categoryID }, set: { id in
            categoryID = id
            showsAutomaticCategory = false
            manuallyPickedCategory = true
        })
    }

    private func suggestCategory() {
        guard !manuallyPickedCategory, editing == nil || editing?.status == .needsReview else { return }
        if categoryID != nil && !showsAutomaticCategory { return }
        categoryID = try? repository.suggestedCategoryID(for: merchant, type: type)
        showsAutomaticCategory = categoryID != nil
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
                merchant: merchant, note: note, source: editing?.source ?? captureDraft?.source ?? .manual,
                paymentMethod: paymentMethod, linkedTransactionID: editing?.linkedTransactionID)
            do {
                if let editing { try repository.updateTransaction(id: editing.id, draft) } else { try repository.addTransaction(draft) }
                dismiss()
            } catch {
                errorMessage = userMessage(for: error)
            }
        }
    }
}
