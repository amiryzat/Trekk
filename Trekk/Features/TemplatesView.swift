import SwiftData
import SwiftUI

/// Entries kept for reuse. Tapping one opens the transaction form filled in; nothing is recorded until it is saved.
struct TemplatesView: View {
    let repository: Repository
    @Query(filter: #Predicate<ItemModel> { $0.kind == "template" }) private var models: [ItemModel]
    @Query(sort: \AccountModel.name) private var accountModels: [AccountModel]
    @Query(sort: \CategoryModel.name) private var categoryModels: [CategoryModel]
    @State private var using: Template?
    @State private var form: TemplateForm?
    @State private var errorMessage: String?

    private struct TemplateForm: Identifiable {
        let template: Template
        let isNew: Bool
        var id: UUID { template.id }
    }

    var body: some View {
        let templates = models.values(Template.self).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let accounts = accountModels.map(\.value), categories = categoryModels.map(\.value)
        List {
            ForEach(templates) { template in
                Button { using = template } label: { TemplateRow(template: template, accounts: accounts, categories: categories) }
                    .buttonStyle(.press)
                    .accessibilityHint("Opens a new transaction")
                    .swipeToDelete { delete(template) }
                    .cardListRow()
                    .contextMenu {
                        Button("Edit", glyph: "pencil") { form = TemplateForm(template: template, isNew: false) }
                        Button("Delete", glyph: "trash", role: .destructive) { delete(template) }
                    }
            }
        }
        .listStyle(.plain)
        .themedScroll()
        .emptyPage(templates.isEmpty, "No templates", glyph: "square.on.square")
        .navigationTitle("Templates")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add template", glyph: "plus") { form = TemplateForm(template: Template(name: "", type: .expense), isNew: true) }
            }
        }
        .sheet(item: $using) {
            TransactionFormView(repository: repository, accounts: accounts, categories: categories, editing: nil, template: $0)
        }
        .sheet(item: $form) {
            TemplateFormView(repository: repository, accounts: accounts, categories: categories, template: $0.template, isNew: $0.isNew)
        }
        .alert("Couldn't delete", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func delete(_ template: Template) {
        do { try repository.deleteItem(template.id) } catch { errorMessage = userMessage(for: error) }
    }
}

/// A template as it is listed: its category's icon, what it is for and its amount.
struct TemplateRow: View {
    let template: Template
    let accounts: [Account]
    let categories: [Category]

    private var category: Category? { categories.first { $0.id == template.categoryID } }
    private func name(_ id: UUID?) -> String? { accounts.first { $0.id == id }?.name }

    var subtitle: String {
        let transfer = [name(template.accountID), name(template.destinationAccountID)].compactMap { $0 }.joined(separator: " → ")
        let parts = template.type == .transfer ? ["Transfer", transfer]
            : [category?.name ?? template.type.rawValue.capitalized, category?.subcategory(of: template)?.name ?? "", name(template.accountID) ?? ""]
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        CardRow(symbol: template.type == .transfer ? "arrow.left.arrow.right" : category?.symbol(of: template) ?? "square.on.square",
                iconColor: category.map { Theme.categoryIcon($0.displayColor) } ?? Theme.financialHighlight, title: template.name,
                subtitle: subtitle, amount: template.amountSen.map(Money.format))
    }
}

/// The page a new transaction is filled in from: it slides in, and back once one is chosen.
struct TemplatePicker: View {
    let templates: [Template]
    let accounts: [Account]
    let categories: [Category]
    let use: (Template) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    var body: some View {
        let typed = SearchText(search)
        let found = templates.filter { template in
            let row = TemplateRow(template: template, accounts: accounts, categories: categories)
            return typed.finds([template.name, row.subtitle, template.merchant, template.note, template.amountSen.map(Money.format)].compactMap { $0 }.joined(separator: " "))
        }
        ScrollView {
            VStack(spacing: 12) {
                SearchField(text: $search).padding(.bottom, 6)
                ForEach(found) { template in
                    Button {
                        use(template)
                        dismiss()
                    } label: {
                        TemplateRow(template: template, accounts: accounts, categories: categories)
                    }
                    .buttonStyle(.press)
                }
                if found.isEmpty { Text("No templates found").font(Theme.font(.subheadline)).foregroundStyle(Theme.muted).padding(.top, 40) }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .scrollDismissesKeyboard(.immediately)
        .background(Theme.background)
        .navigationTitle("Templates")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Adds or edits a template. Only the name is needed.
struct TemplateFormView: View {
    let repository: Repository
    let accounts: [Account]
    let categories: [Category]
    let isNew: Bool

    @State private var draft: FormDraft?
    @Environment(\.dismiss) private var dismiss
    @Kept private var template: Template
    @Kept private var amountText: String
    @Kept private var merchant: String
    @Kept private var note: String
    @State private var issue: FormIssue?

    init(repository: Repository, accounts: [Account], categories: [Category], template: Template, isNew: Bool) {
        self.repository = repository
        self.accounts = accounts
        self.categories = categories
        self.isNew = isNew
        var start = template
        // An account or category that is gone counts as none.
        if !accounts.contains(where: { $0.id == start.accountID }) { start.accountID = nil }
        if !accounts.contains(where: { $0.id == start.destinationAccountID }) { start.destinationAccountID = nil }
        if !categories.contains(where: { $0.id == start.categoryID }) { start.categoryID = nil; start.take(nil) }
        let draft = isNew && !template.name.isEmpty ? nil : FormDraft("template", isNew ? nil : template.id.uuidString, of: isNew ? nil : template, in: repository.defaults)
        _draft = State(initialValue: draft)
        _template = Kept(start, "template", draft)
        _amountText = Kept(template.amountSen.map(Money.plain) ?? "", "amountText", draft)
        _merchant = Kept(template.merchant ?? "", "merchant", draft)
        _note = Kept(template.note ?? "", "note", draft)
    }

    var body: some View {
        NavigationStack {
            Form(issue: $issue) {
                KindSelector("Type", selection: $template.type, options: [.expense, .income, .transfer, .refund]) { $0.rawValue.capitalized }
                Section("Name") { ClearableTextField(title: "Template name", text: $template.name).formField(.name, $issue, template.name) }
                    .listRowBackground(Theme.card)
                Section {
                    MoneyField(text: $amountText).formField(.amount, $issue, amountText)
                } header: {
                    Text("Amount (optional)").foregroundStyle(Theme.muted)
                } footer: {
                    FormFooterNote(text: "Leave it empty if it changes every time.")
                }
                .listRowBackground(Theme.card)
                Section {
                    if template.type == .transfer {
                        TransferAccounts(accounts: accounts, from: $template.accountID, to: $template.destinationAccountID, none: "Not set")
                    } else {
                        AccountPicker(title: template.type == .expense ? "Paid from" : "Received in", accounts: accounts, selection: $template.accountID, none: "Not set")
                        CategoryPicker(categories: categories, selection: .pick($template.categoryID, $template), income: template.type == .income)
                    }
                }
                .listRowBackground(Theme.card)
                Section("Details") {
                    if template.type != .transfer { ClearableTextField(title: template.type.merchantTitle, text: $merchant) }
                    ClearableTextField(title: "Note (optional)", text: $note)
                    if template.type != .transfer {
                        PaymentMethodPicker(selection: $template.paymentMethod)
                    }
                }
                .listRowBackground(Theme.card)
            }
            .tint(Theme.amber)
            .themedForm()
            .navigationTitle(isNew ? "New template" : "Edit template")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss.discarding(draft) } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
            }
        }
        .ends(draft)
    }

    private func save() {
        var result = template
        result.amountSen = nil
        if !amountText.isEmpty {
            switch Money.parse(amountText) {
            case .success(let sen): result.amountSen = sen
            case .failure(let error): issue = FormIssue(.amount, message(for: error)); return
            }
        }
        if result.type == .transfer { result.categoryID = nil } else { result.destinationAccountID = nil }
        if result.categoryID == nil { result.take(nil) }
        result.merchant = repository.clean(merchant)
        result.note = repository.clean(note)
        do {
            result.name = try repository.validName(result.name, existing: [])
            try repository.save(result)
            dismiss()
        } catch { issue = FormIssue(error, .name, .amount) }
    }
}
