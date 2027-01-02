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

    @State private var draft: FormDraft?
    @Environment(\.dismiss) private var dismiss
    @Kept private var type: TransactionType
    @Kept private var amountText: String
    @Kept private var date: Date
    @Kept private var accountID: UUID?
    @Kept private var destinationID: UUID?
    @Kept private var pick: CategoryPick
    @Kept private var manuallyPickedCategory: Bool
    @Kept private var showsAutomaticCategory: Bool
    @Kept private var merchant: String
    @Kept private var paymentMethod: PaymentMethod?
    @Kept private var note: String
    private enum PastField { case merchant, note }
    @FocusState private var typing: PastField?
    @State private var keyboardVisible = false
    @State private var pastMerchants: [String] = []
    @State private var pastNotes: [String] = []
    @Kept private var leftOut: Bool
    @Kept private var lines: [ItemLine]
    /// Fills in the form once, when it opens.
    @State private var template: Template?
    @State private var newTemplate: Template?
    @Query(filter: #Predicate<ItemModel> { $0.kind == "template" }) private var templateModels: [ItemModel]
    @State private var issue: FormIssue?
    @State private var choosingTemplate = false
    /// What the on-device model last made of the words. It stays while the user types on, until the model has read the new ones.
    @State private var readPick: CategoryPick?
    @State private var showDeleteConfirm = false

    init(repository: Repository, accounts: [Account], categories: [Category], editing: Transaction?, captureDraft: TransactionDraft? = nil,
         template: Template? = nil, type: TransactionType = .expense, accountID: UUID? = nil) {
        self.repository = repository
        let ordered = accounts.inOrder
        self.accounts = ordered
        self.categories = categories
        self.editing = editing
        self.captureDraft = captureDraft
        let draft = captureDraft == nil && template == nil ? FormDraft("transaction", editing?.id.uuidString, of: editing, in: repository.defaults) : nil
        _draft = State(initialValue: draft)
        _manuallyPickedCategory = Kept(false, "manuallyPickedCategory", draft)
        _type = Kept(editing?.type ?? captureDraft?.type ?? type, "type", draft)
        _amountText = Kept((editing?.amountSen ?? captureDraft?.amountSen).map(Money.plain) ?? "", "amountText", draft)
        _date = Kept(editing?.occurredAt ?? captureDraft?.occurredAt ?? .now, "date", draft)
        _accountID = Kept(editing?.accountID ?? (captureDraft == nil ? accountID ?? ordered.first?.id : captureDraft?.accountID), "accountID", draft)
        _destinationID = Kept(editing?.destinationAccountID ?? captureDraft?.destinationAccountID, "destinationID", draft)
        _showsAutomaticCategory = Kept(editing?.categoryIsAutomatic == true, "showsAutomaticCategory", draft)
        _merchant = Kept(editing?.merchant ?? captureDraft?.merchant ?? "", "merchant", draft)
        _note = Kept(editing?.note ?? captureDraft?.note ?? "", "note", draft)
        _paymentMethod = Kept(editing?.paymentMethod ?? captureDraft?.paymentMethod, "paymentMethod", draft)
        let extra = editing?.extra ?? captureDraft?.extra ?? TransactionExtra()
        _pick = Kept(CategoryPick(editing?.categoryID ?? captureDraft?.categoryID, extra), "pick", draft)
        _leftOut = Kept(extra.leftOut == true, "leftOut", draft)
        _lines = Kept((extra.items ?? []).map {
            ItemLine(name: $0.name, amount: Money.plain($0.amountSen), quantity: $0.quantity ?? 1)
        }, "lines", draft)
        _template = State(initialValue: template)
    }

    @State private var splitting = false
    private enum Payback: String, Identifiable { case paidFor, repaid; var id: Self { self } }
    @State private var payback: Payback?
    @State private var owesSomeone = false
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        if let id = editing?.extra.groupID {
            BillSplitSheet(repository: repository, focus: id)
        } else { form }
    }

    private var form: some View {
        NavigationStack {
            ScrollViewReader { scroll in
                // Scrolling the draft and dismissing its keyboard are separate actions.
                Form(keyboardDismissal: .never, issue: $issue) {
                    if editing == nil && captureDraft == nil { templatePicker }
                    // A copy of a saved transaction is a draft too, but nothing was scanned.
                    if let captureDraft, captureDraft.source != .manual {
                        Section {
                            Text("Check the scanned amount, merchant and date, then choose the paying account. Nothing is recorded until you tap Save.")
                            if captureDraft.occurredAt == nil { Text("No receipt date was recognised. The date below defaults to today; change it if needed.") }
                        }
                            .listRowBackground(Theme.card)
                    }
                    KindSelector("Type", selection: $type, options: [.expense, .income, .transfer, .refund]) { $0.rawValue.capitalized }
                    Section {
                        HeroAmount(title: "AMOUNT") {
                            MoneyField(text: $amountText, large: true, slides: true).fixedSize()
                            // Hide the hint while the user is mid-entry ("12." is still being typed).
                            if issue?.at != .amount, !amountText.isEmpty, !amountText.hasSuffix("."),
                               case .failure(let e) = Money.parse(amountText) {
                                Text(message(for: e)).font(Theme.font(.caption)).foregroundStyle(Theme.error)
                            }
                        }
                        .formField(.amount, $issue, amountText, centered: true)
                    }
                    .listRowBackground(Color.clear)
                    Section {
                        DatePicker("Date", selection: $date)
                            .environment(\.calendar, Ledger.calendar)
                            .environment(\.timeZone, Ledger.timeZone)
                        if type == .transfer {
                            TransferAccounts(accounts: accounts, from: $accountID, to: $destinationID, issue: $issue)
                        } else {
                            AccountPicker(title: accountLabel, accounts: accounts, selection: $accountID)
                                .formField(.account, $issue, accountID)
                            CategoryPicker(categories: categories, selection: categorySelection, income: type == .income,
                                           note: showsAutomaticCategory ? "Auto" : nil)
                        }
                    }
                    .listRowBackground(Theme.card)
                    Section("Details") {
                        // Between the user's own accounts there is no shop, and nothing is paid. What was recorded is kept.
                        if type != .transfer {
                            ClearableTextField(title: type.merchantTitle, text: $merchant).focused($typing, equals: .merchant).id(PastField.merchant)
                        }
                        ClearableTextField(title: "Note (optional)", text: $note).focused($typing, equals: .note).id(PastField.note)
                        if type != .transfer {
                            PaymentMethodPicker(selection: $paymentMethod)
                        }
                        if let metadata = editing?.csvMetadata?.data(using: .utf8),
                           let fields = try? JSONDecoder().decode([String: String].self, from: metadata),
                           let labels = fields["labels"], !labels.isEmpty {
                            LabeledContent("Imported labels", value: labels)
                        }
                    }
                    .listRowBackground(Theme.card)
                    if type != .transfer { extras }
                    Section { buttons }
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
                .onChange(of: merchant, initial: true) { old, new in suggestCategory(opening: old == new) }
                .task(id: [merchant, note, type.rawValue]) { await readCategory() }
                .onChange(of: note) { suggestCategory() }
                .onChange(of: type) { _, new in
                    if new == .transfer {
                        pick = CategoryPick()
                        showsAutomaticCategory = false
                    } else {
                        destinationID = nil
                        suggestCategory()
                    }
                }
                .onChange(of: type, initial: true) {
                    let rows = (try? repository.transactions()) ?? []
                    pastMerchants = PastDetails.list(rows, for: type, \.merchant)
                    pastNotes = PastDetails.list(rows, for: type, \.note)
                }
                .onAppear {
                    if let start = template { template = nil; use(start) }
                    if editing?.type == .expense { owesSomeone = ((try? repository.paybacks())?.oweSen ?? 0) > 0 }
                }
                .navigationDestination(isPresented: $choosingTemplate) {
                    TemplatePicker(templates: templates, accounts: accounts, categories: categories, use: use)
                }
                .sheet(isPresented: $splitting) {
                    if let editing { SharedBillEditor(repository: repository, initial: .start(row: editing)) { dismiss.discarding(draft) } }
                }
                .sheet(item: $payback) { payback in
                    if let editing, let ledger = try? repository.paybacks() {
                        if payback == .repaid { RepayForm(repository: repository, ledger: ledger, person: nil, row: editing) { dismiss.discarding(draft) } }
                        else { PaybackForm(repository: repository, ledger: ledger, row: editing) { dismiss.discarding(draft) } }
                    }
                }
                .sheet(item: $newTemplate) {
                    TemplateFormView(repository: repository, accounts: accounts, categories: categories, template: $0, isNew: true)
                }
                .tint(Theme.amber)
                .themedForm()
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if keyboardVisible { suggestions }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                    keyboardVisible = true
                }
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidHideNotification)) { _ in
                    keyboardVisible = false
                }
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
                    if let typing { scroll.scrollTo(typing) }
                }
                .task(id: keyboardVisible ? typing.map { field in
                    let matches = field == .merchant ? PastDetails.matches(merchant, in: pastMerchants) : PastDetails.matches(note, in: pastNotes)
                    return "\(field)-\(!matches.isEmpty)"
                } : nil) {
                    guard keyboardVisible, let typing else { return }
                    await Task.yield()
                    if !Task.isCancelled { scroll.scrollTo(typing) }
                }
            }
            .navigationTitle(editing == nil ? "New transaction" : "Edit transaction")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss.discarding(draft) } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
            }
            .alert("Delete Transaction", isPresented: $showDeleteConfirm) {
                Button("Delete", role: .destructive, action: deleteTransaction)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This transaction will be permanently removed.")
            }
        }
        .interactiveDismissDisabled()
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

    // MARK: Templates

    private var templates: [Template] {
        templateModels.values(Template.self).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    @ViewBuilder private var templatePicker: some View {
        if !templates.isEmpty {
            Section {
                Button {
                    typing = nil
                    choosingTemplate = true
                } label: {
                    HStack {
                        Label("Use a template", glyph: "square.on.square").foregroundStyle(Theme.text)
                        Spacer()
                        TrekkGlyph("chevron.right").font(Theme.font(.footnote, weight: .semibold)).foregroundStyle(Theme.muted)
                    }
                    .contentShape(.rect)
                }
            }
            .listRowBackground(Theme.card)
        }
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
        pick = CategoryPick(type != .transfer && categories.contains { $0.id == template.categoryID } ? template.categoryID : nil, template)
        showsAutomaticCategory = false
        manuallyPickedCategory = categoryID != nil
        merchant = template.merchant ?? ""
        note = template.note ?? ""
        paymentMethod = template.paymentMethod
        suggestCategory()
    }

    private var asTemplate: Template {
        let names = [merchant, note, category?.label(of: pick) ?? ""].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let sen = try? Money.parse(amountText).get()
        var template = Template(name: names.first { !$0.isEmpty } ?? "", type: type, amountSen: sen, accountID: accountID,
                        destinationAccountID: type == .transfer ? destinationID : nil,
                        categoryID: type == .transfer ? nil : categoryID,
                        merchant: merchant, note: note, paymentMethod: paymentMethod)
        template.take(type == .transfer ? nil : pick)
        return template
    }

    // MARK: Splitting, items, leaving out and the buttons

    /// Side by side like Delete Account and Sign Out, as the user asked. Below each other when the text is very large.
    private var buttons: some View {
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 16)) : AnyLayout(HStackLayout(spacing: 16))
        return layout {
            if editing != nil {
                Button { showDeleteConfirm = true } label: { Text("Delete").besideButton(Theme.error) }
                    .accessibilityLabel("Delete Transaction")
            }
            Button { newTemplate = asTemplate } label: { Text("Save as Template").besideButton(Theme.apricot, fill: Theme.amberWash) }
        }
        .buttonStyle(.press)
    }

    /// What else can be said about a payment, in one card.
    private var extras: some View {
        Section {
            if let editing, editing.type == type, editing.availableForSplit {
                if type == .expense {
                    opener("Paid for someone") { payback = .paidFor }
                    opener("Split this transaction") { splitting = true }
                    if owesSomeone { opener("I paid someone back") { payback = .repaid } }
                } else if type == .income {
                    opener("Someone paid me back") { payback = .repaid }
                }
            }
            if let person = editing?.extra.person { LabeledContent("Paybacks", value: person) }
            // Things are bought or brought back; money that comes in has none.
            if type == .expense || type == .refund || (type == .income && !lines.isEmpty) { items }
            // Money between people never counts, or a friend's lunch would be income.
            if editing?.extra.isRepayment != true { Toggle(type == .income ? "Leave out of income" : "Leave out of spending", isOn: $leftOut) }
        } footer: {
            if let hint = itemsHint { FormFooterNote(text: hint) }
        }
        .listRowBackground(Theme.card)
    }

    private func opener(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).foregroundStyle(Theme.text)
                Spacer()
                TrekkGlyph("chevron.right").font(Theme.font(.footnote, weight: .semibold)).foregroundStyle(Theme.muted)
            }
            .contentShape(.rect)
        }
    }

    private var items: some View {
        DisclosureGroup {
            ForEach($lines) { $line in
                VStack(spacing: 10) {
                    HStack(spacing: 12) {
                        Button { lines.removeAll { $0.id == line.id } } label: {
                            TrekkGlyph("minus.circle.fill").foregroundStyle(Theme.error)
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
            Button { lines.append(ItemLine()) } label: { Label("Add item", glyph: "plus") }
        } label: {
            LabeledContent("Items", value: lines.isEmpty ? "Optional" : "\(lines.count)")
        }
        .formField(.items, $issue, lines)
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

    private var categoryID: UUID? { pick.categoryID }
    private var category: Category? { categories.first { $0.id == categoryID } }

    private var categorySelection: Binding<CategoryPick> {
        Binding(get: { pick }, set: { new in
            pick = new
            showsAutomaticCategory = false
            manuallyPickedCategory = true
        })
    }

    private func isOther(_ pick: CategoryPick) -> Bool { CategoryRules.isOther(categories.first { $0.id == pick.categoryID }) }

    /// The saved row, when it is one.
    private var saved: Transaction? { editing?.status == .confirmed ? editing : nil }

    /// Whether the category follows what is typed: until the user picks one, and never in place of one that was picked before.
    /// A saved row follows too while it has none, Other, or one that Trekk chose.
    private var followsWords: Bool {
        guard !manuallyPickedCategory, type == .expense || type == .income || type == .refund else { return false }
        guard let saved else { return categoryID == nil || showsAutomaticCategory }
        return !saved.paysPlan && (saved.categoryIsAutomatic == true || isOther(savedPick))
    }

    private var savedPick: CategoryPick { CategoryPick(saved?.categoryID, saved?.extra ?? TransactionExtra()) }

    private func suggestCategory(opening: Bool = false) {
        guard followsWords, !opening || saved == nil || isOther(savedPick) else { return }
        var found = (try? repository.suggestedCategory(for: merchant, note: note, type: type)) ?? CategoryPick()
        if merchant.isEmpty && note.isEmpty { readPick = nil }
        if let readPick, isOther(found) { found = readPick }
        // Words that say nothing leave a saved row as it was.
        if let saved, isOther(found), savedPick.categoryID != nil {
            pick = savedPick
            showsAutomaticCategory = saved.categoryIsAutomatic == true
            return
        }
        pick = found
        showsAutomaticCategory = categoryID != nil
    }

    /// Words that Trekk doesn't know: the model on the phone reads them, once the user stops typing.
    private func readCategory() async {
        func isOpen() -> Bool {
            followsWords && type != .income && (saved == nil || merchant != saved?.merchant ?? "" || note != saved?.note ?? "")
                && isOther((try? repository.suggestedCategory(for: merchant, note: note, type: type)) ?? CategoryPick())
        }
        guard !(merchant.isEmpty && note.isEmpty), (try? await Task.sleep(for: .seconds(0.6))) != nil, isOpen() else { return }
        let new = await AICategorizer.category(typed: note, at: merchant, from: categories)
        guard !Task.isCancelled, isOpen() else { return }
        readPick = new
        suggestCategory()
    }

    private var accountLabel: String {
        switch type {
        case .expense: "Paid from"
        case .income, .refund: "Received in"
        case .transfer, .balanceIncrease, .balanceDecrease: "Account"
        }
    }

    private func deleteTransaction() {
        guard let editing else { return }
        do {
            try repository.deleteTransaction(id: editing.id)
            dismiss()
        } catch {
            issue = FormIssue(error)
        }
    }

    private func save() {
        switch Money.parse(amountText) {
        case .failure(let e):
            issue = FormIssue(.amount, message(for: e))
            return
        case .success(let sen):
            guard let items = receiptLines else {
                issue = FormIssue(.items, "Check the amounts of the items.")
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
                extra.take(draft.categoryID == nil ? nil : pick)
                draft.extra = extra
                if let editing { try repository.updateTransaction(id: editing.id, draft) } else { try repository.addTransaction(draft) }
                dismiss()
            } catch {
                issue = FormIssue(error, .amount, .account, .destination)
            }
        }
    }
}

extension TransactionType {
    /// What the field for the other side of a payment is called.
    var merchantTitle: String { self == .income ? "Received from (optional)" : "Merchant (optional)" }
}
