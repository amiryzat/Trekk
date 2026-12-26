import SwiftData
import SwiftUI

/// One line of the Items editor. The amount is for the whole line.
private struct ItemLine: Identifiable, Codable, Equatable {
    var id = UUID()
    var name = ""
    var amount = ""
    var quantity = 1
}

struct TransactionFormView: View {
    let repository: Repository
    let accounts: [Account]
    let categories: [Category]
    let editing: Transaction?
    private let captureDraft: TransactionDraft?

    private let draft: FormDraft?
    @Environment(\.dismiss) private var dismiss
    @Kept private var type: TransactionType
    @Kept private var amountText: String
    @Kept private var date: Date
    @Kept private var accountID: UUID?
    @Kept private var destinationID: UUID?
    @Kept private var categoryID: UUID?
    @Kept private var manuallyPickedCategory: Bool
    @Kept private var showsAutomaticCategory: Bool
    @Kept private var merchant: String
    @Kept private var paymentMethod: PaymentMethod?
    @Kept private var note: String
    private enum PastField { case merchant, note }
    @FocusState private var typing: PastField?
    @State private var pastMerchants: [String] = []
    @State private var pastNotes: [String] = []
    @Kept private var detail: String?
    @Kept private var leftOut: Bool
    @Kept private var lines: [ItemLine]
    @Kept private var sentence: String
    /// What the sentence said last.
    @Kept private var entry: TransactionDraft
    @State private var opened = Date.now
    /// Fills in the form once, when it opens.
    @State private var template: Template?
    @State private var newTemplate: Template?
    @Query(filter: #Predicate<ItemModel> { $0.kind == "template" }) private var templateModels: [ItemModel]
    @State private var errorMessage: String?
    @State private var showDeleteConfirm = false

    init(repository: Repository, accounts: [Account], categories: [Category], editing: Transaction?, captureDraft: TransactionDraft? = nil,
         template: Template? = nil, type: TransactionType = .expense, accountID: UUID? = nil) {
        self.repository = repository
        self.accounts = accounts
        self.categories = categories
        self.editing = editing
        self.captureDraft = captureDraft
        let draft = captureDraft == nil && template == nil ? FormDraft("transaction", editing?.id.uuidString, of: editing, in: repository.defaults) : nil
        self.draft = draft
        _manuallyPickedCategory = Kept(false, "manuallyPickedCategory", draft)
        _sentence = Kept("", "sentence", draft)
        _entry = Kept(TransactionDraft(), "entry", draft)
        _type = Kept(editing?.type ?? captureDraft?.type ?? type, "type", draft)
        _amountText = Kept((editing?.amountSen ?? captureDraft?.amountSen).map(Money.plain) ?? "", "amountText", draft)
        _date = Kept(editing?.occurredAt ?? captureDraft?.occurredAt ?? .now, "date", draft)
        _accountID = Kept(editing?.accountID ?? (captureDraft == nil ? accountID ?? accounts.first?.id : captureDraft?.accountID), "accountID", draft)
        _destinationID = Kept(editing?.destinationAccountID ?? captureDraft?.destinationAccountID, "destinationID", draft)
        _categoryID = Kept(editing?.categoryID ?? captureDraft?.categoryID, "categoryID", draft)
        _showsAutomaticCategory = Kept(editing?.categoryIsAutomatic == true, "showsAutomaticCategory", draft)
        _merchant = Kept(editing?.merchant ?? captureDraft?.merchant ?? "", "merchant", draft)
        _note = Kept(editing?.note ?? captureDraft?.note ?? "", "note", draft)
        _paymentMethod = Kept(editing?.paymentMethod ?? captureDraft?.paymentMethod, "paymentMethod", draft)
        let extra = editing?.extra ?? captureDraft?.extra ?? TransactionExtra()
        _detail = Kept(extra.detail, "detail", draft)
        _leftOut = Kept(extra.leftOut == true, "leftOut", draft)
        _lines = Kept((extra.items ?? []).map {
            ItemLine(name: $0.name, amount: Money.plain($0.amountSen), quantity: $0.quantity ?? 1)
        }, "lines", draft)
        _template = State(initialValue: template)
    }

    @State private var splitting = false
    var body: some View {
        if let id = editing?.extra.groupID {
            BillSplitSheet(repository: repository, focus: id)
        } else { form }
    }

    private var form: some View {
        NavigationStack {
            Form {
                if editing == nil && captureDraft == nil { quickSection }
                // A copy of a saved transaction is a draft too, but nothing was scanned.
                if let captureDraft, captureDraft.source != .manual {
                    Section {
                        Text("Check the scanned amount, merchant and date, then choose the paying account. Nothing is recorded until you tap Save.")
                        if captureDraft.occurredAt == nil { Text("No receipt date was recognised. The date below defaults to today; change it if needed.") }
                    }
                        .listRowBackground(Theme.card)
                }
                // A header, because a row is cut to the rounder corners of the form's cards.
                Section {} header: {
                    TypeSelector(type: $type)
                        .listRowInsets(EdgeInsets())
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
                        CategoryPicker(categories: categories, selection: categorySelection, detail: $detail, income: type == .income)
                        SubcategoryPicker(category: category, detail: $detail)
                        if showsAutomaticCategory {
                            Text("Auto · Save to confirm")
                                .font(Theme.font(.caption))
                                .foregroundStyle(Theme.muted)
                        }
                    }
                }
                .listRowBackground(Theme.card)
                Section("Details") {
                    ClearableTextField(title: "Merchant (optional)", text: $merchant).focused($typing, equals: .merchant)
                    ClearableTextField(title: "Note (optional)", text: $note).focused($typing, equals: .note)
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
                if let editing, editing.type == .expense, editing.availableForSplit {
                    Button("Split this transaction", systemImage: "divide.circle") { splitting = true }
                        .listRowBackground(Theme.card)
                }
                if type != .transfer { itemsSection; leaveOutSection }
                Section {
                    Button("Save as Template") { newTemplate = asTemplate }
                        .frame(maxWidth: .infinity, alignment: .center)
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
            .onChange(of: type, initial: true) {
                let rows = (try? repository.transactions()) ?? []
                pastMerchants = PastDetails.list(rows, for: type, \.merchant)
                pastNotes = PastDetails.list(rows, for: type, \.note)
            }
            .onChange(of: categoryID) {
                if let detail, category?.extra.details?.contains(detail) != true { self.detail = nil }
            }
            .onAppear {
                if let start = template { template = nil; use(start) }
            }
            .sheet(isPresented: $splitting) {
                if let editing { SharedBillEditor(repository: repository, initial: .start(row: editing)) { dismiss() } }
            }
            .sheet(item: $newTemplate) {
                TemplateFormView(repository: repository, accounts: accounts, categories: categories, template: $0, isNew: true)
            }
            .tint(Theme.amber)
            .themedForm()
            .safeAreaInset(edge: .bottom, spacing: 0) { suggestions }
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
        .ends(draft)
    }

    // MARK: Merchants and notes used before

    /// Just above the keyboard, so it can't hide them. Picking one fills in that field and nothing else.
    @ViewBuilder private var suggestions: some View {
        switch typing {
        case .merchant: suggestions(for: $merchant, from: pastMerchants)
        case .note: suggestions(for: $note, from: pastNotes)
        case nil: EmptyView()
        }
    }

    @ViewBuilder private func suggestions(for text: Binding<String>, from past: [String]) -> some View {
        let matches = PastDetails.matches(text.wrappedValue, in: past)
        if !matches.isEmpty {
            ChoiceChips(items: matches, selection: Binding(get: { text.wrappedValue }, set: { text.wrappedValue = $0; typing = nil }), title: { $0 })
                .lineLimit(1)
                .contentMargins(.horizontal, 20, for: .scrollContent)
                .padding(.vertical, 8)
                .background(Theme.background)
        }
    }

    // MARK: Sentence and templates

    @ViewBuilder private var quickSection: some View {
        let templates = templateModels.values(Template.self).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        Section {
            ClearableTextField(title: "Type it: lunch 15 at mamak", text: $sentence)
                .autocorrectionDisabled()
                .onChange(of: sentence) { read() }
            if !templates.isEmpty {
                Menu {
                    ForEach(templates) { template in Button(template.name) { use(template) } }
                } label: {
                    HStack {
                        Label("Use a template", systemImage: "square.on.square")
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down").font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                    }
                }
            }
        }
        .listRowBackground(Theme.card)
    }

    /// Fills in the form as the sentence is typed.
    private func read() {
        let old = entry
        entry = QuickEntry.read(sentence, now: opened, accounts: accounts, categories: categories) {
            try? repository.suggestedCategoryID(for: $0, type: .expense)
        }
        type = QuickEntry.follow(type, new: entry.type, old: old.type, empty: .expense)
        amountText = QuickEntry.follow(amountText, new: entry.amountSen.map(Money.plain), old: old.amountSen.map(Money.plain), empty: "")
        date = QuickEntry.follow(date, new: entry.occurredAt, old: old.occurredAt, empty: opened)
        merchant = QuickEntry.follow(merchant, new: entry.merchant, old: old.merchant, empty: "")
        note = QuickEntry.follow(note, new: entry.note, old: old.note, empty: "")
        accountID = QuickEntry.follow(accountID, new: entry.accountID.map(Optional.some), old: old.accountID.map(Optional.some), empty: accounts.first?.id)
        destinationID = QuickEntry.follow(destinationID, new: entry.destinationAccountID.map(Optional.some), old: old.destinationAccountID.map(Optional.some), empty: nil)
        askForSource()
        if type != .transfer && accountID == nil { accountID = accounts.first?.id }
        suggestCategory()
    }

    /// The account filled in by default can't also be where the money goes.
    private func askForSource() {
        if type == .transfer, destinationID != nil, destinationID == accountID { accountID = nil }
    }

    private func use(_ template: Template) {
        // An account or category that is gone counts as none.
        func account(_ id: UUID?) -> UUID? { accounts.contains { $0.id == id } ? id : nil }
        type = template.type
        if let sen = template.amountSen { amountText = Money.plain(sen) }
        if let id = account(template.accountID) { accountID = id }
        destinationID = type == .transfer ? account(template.destinationAccountID) : nil
        askForSource()
        categoryID = type != .transfer && categories.contains { $0.id == template.categoryID } ? template.categoryID : nil
        showsAutomaticCategory = false
        manuallyPickedCategory = categoryID != nil
        detail = categoryID == nil ? nil : template.detail
        merchant = template.merchant ?? ""
        note = template.note ?? ""
        paymentMethod = template.paymentMethod
        suggestCategory()
    }

    private var asTemplate: Template {
        let names = [merchant, note, category?.name ?? ""].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let sen = try? Money.parse(amountText).get()
        return Template(name: names.first { !$0.isEmpty } ?? "", type: type, amountSen: sen, accountID: accountID,
                        destinationAccountID: type == .transfer ? destinationID : nil,
                        categoryID: type == .transfer ? nil : categoryID, detail: type == .transfer || categoryID == nil ? nil : detail,
                        merchant: merchant, note: note, paymentMethod: paymentMethod)
    }

    // MARK: Items and leaving out

    private var itemsSection: some View {
        Section {
            DisclosureGroup {
                ForEach($lines) { $line in
                    VStack(spacing: 10) {
                        HStack(spacing: 12) {
                            Button { lines.removeAll { $0.id == line.id } } label: {
                                Image(systemName: "minus.circle.fill").foregroundStyle(Theme.error)
                            }
                            .buttonStyle(.press)
                            .accessibilityLabel("Remove \(line.name.isEmpty ? "item" : line.name)")
                            ClearableTextField(title: "Item name", text: $line.name)
                        }
                        HStack(spacing: 12) {
                            MoneyField(text: $line.amount, allowsNegative: true)
                            Text("× \(line.quantity)").font(Theme.font(.subheadline)).foregroundStyle(Theme.muted)
                            Stepper("Quantity", value: $line.quantity, in: 1...9999).labelsHidden()
                        }
                    }
                }
                Button { lines.append(ItemLine()) } label: { Label("Add item", systemImage: "plus") }
            } label: {
                LabeledContent("Items", value: lines.isEmpty ? "Optional" : "\(lines.count)")
            }
        } footer: {
            if let hint = itemsHint { Text(hint).foregroundStyle(Theme.muted) }
        }
        .listRowBackground(Theme.card)
    }

    private var leaveOutSection: some View {
        Section {
            Toggle("Leave out of spending", isOn: $leftOut)
        } footer: {
            Text("It still changes the account's balance, but isn't counted in spending, income or budgets.").foregroundStyle(Theme.muted)
        }
        .listRowBackground(Theme.card)
    }

    /// Nil when an amount can't be read. An empty one is RM0.00, and a line with nothing in it isn't kept.
    private var receiptLines: [ReceiptLine]? {
        var result: [ReceiptLine] = []
        for line in lines {
            let name = line.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let amount = line.amount.trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty && amount.isEmpty { continue }
            guard let sen = amount.isEmpty ? 0 : try? Money.parseBalance(amount).get() else { return nil }
            result.append(ReceiptLine(name: name.isEmpty ? "Item" : name, amountSen: sen, quantity: line.quantity == 1 ? nil : line.quantity))
        }
        return result
    }

    private var itemsHint: String? {
        guard let items = receiptLines, !items.isEmpty, case .success(let total) = Money.parse(amountText) else { return nil }
        let sum = items.reduce(0) { $0 + $1.amountSen }
        return sum == total ? nil : "The items add up to \(Money.format(sum)), not \(Money.format(total)). You can still save."
    }

    // MARK: Category

    private var category: Category? { categories.first { $0.id == categoryID } }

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
        // The sentence may say more than the shop's name: "dinner at …".
        let said = type != .transfer && merchant == entry.merchant ?? "" ? entry.categoryID : nil
        categoryID = said ?? (try? repository.suggestedCategoryID(for: merchant, type: type))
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
            guard let items = receiptLines else {
                errorMessage = "Check the amounts of the items."
                return
            }
            var draft = TransactionDraft(
                type: type, amountSen: sen, occurredAt: date, accountID: accountID,
                destinationAccountID: type == .transfer ? destinationID : nil,
                categoryID: type == .transfer ? nil : categoryID,
                merchant: merchant, note: note, source: editing?.source ?? captureDraft?.source ?? .manual,
                paymentMethod: paymentMethod, linkedTransactionID: editing?.linkedTransactionID)
            do {
                // Read again, and only change what this form shows: a debt or bill split may be linked to it.
                var extra = try editing.flatMap { try repository.transactionModel($0.id)?.value.extra } ?? captureDraft?.extra ?? TransactionExtra()
                if type != .transfer {
                    extra.leftOut = leftOut ? true : nil
                    extra.items = items.isEmpty ? nil : items
                }
                extra.detail = draft.categoryID == nil ? nil : detail
                draft.extra = extra
                if let editing { try repository.updateTransaction(id: editing.id, draft) } else { try repository.addTransaction(draft) }
                dismiss()
            } catch {
                errorMessage = userMessage(for: error)
            }
        }
    }
}

/// Expense, Income, Transfer or Refund. The chosen one is orange and slides, as in the Statistics period panel. It has no card around it.
private struct TypeSelector: View {
    @Binding var type: TransactionType
    @Namespace private var selection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach([TransactionType.expense, .income, .transfer, .refund], id: \.self) { item in
                Button { type = item } label: {
                    Text(item.rawValue.capitalized)
                        .font(Theme.font(.subheadline, weight: .semibold))
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .foregroundStyle(type == item ? Theme.onAction : Theme.text)
                        .padding(.horizontal, 4)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background { if type == item { RoundedRectangle(cornerRadius: 9).fill(Theme.actionFill).matchedGeometryEffect(id: "type", in: selection) } }
                        .contentShape(.rect)
                }
                .buttonStyle(.press)
                .accessibilityAddTraits(type == item ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Theme.card, in: .rect(cornerRadius: 13))
        .animation(reduceMotion ? nil : .snappy, value: type)
    }
}
