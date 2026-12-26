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
                Button { using = template } label: { row(template, accounts, categories) }
                    .buttonStyle(.press)
                    .cardListRow()
                    .accessibilityHint("Opens a new transaction")
                    .swipeActions(allowsFullSwipe: false) {
                        Button("Delete", systemImage: "trash", role: .destructive) { delete(template) }
                        Button("Edit", systemImage: "pencil") { form = TemplateForm(template: template, isNew: false) }
                    }
                    .contextMenu {
                        Button("Edit", systemImage: "pencil") { form = TemplateForm(template: template, isNew: false) }
                        Button("Delete", systemImage: "trash", role: .destructive) { delete(template) }
                    }
            }
        }
        .listStyle(.plain)
        .themedScroll()
        .emptyPage(templates.isEmpty, "No templates", systemImage: "square.on.square")
        .navigationTitle("Templates")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add template", systemImage: "plus") { form = TemplateForm(template: Template(name: "", type: .expense), isNew: true) }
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

    private func row(_ template: Template, _ accounts: [Account], _ categories: [Category]) -> some View {
        let category = categories.first { $0.id == template.categoryID }
        func name(_ id: UUID?) -> String? { accounts.first { $0.id == id }?.name }
        let transfer = [name(template.accountID), name(template.destinationAccountID)].compactMap { $0 }.joined(separator: " → ")
        let parts = template.type == .transfer ? ["Transfer", transfer]
            : [category?.name ?? template.type.rawValue.capitalized, template.detail ?? "", name(template.accountID) ?? ""]
        return CardRow(symbol: template.type == .transfer ? "arrow.left.arrow.right" : category?.displaySymbol ?? "square.on.square",
                       iconColor: category.map { Theme.categoryIcon($0.displayColor) } ?? Theme.accentIcon, title: template.name,
                       subtitle: parts.filter { !$0.isEmpty }.joined(separator: " · "), amount: template.amountSen.map(Money.format))
    }

    private func delete(_ template: Template) {
        do { try repository.deleteItem(template.id) } catch { errorMessage = userMessage(for: error) }
    }
}

/// Adds or edits a template. Only the name is needed.
struct TemplateFormView: View {
    let repository: Repository
    let accounts: [Account]
    let categories: [Category]
    let isNew: Bool

    private let draft: FormDraft?
    @Environment(\.dismiss) private var dismiss
    @Kept private var template: Template
    @Kept private var amountText: String
    @Kept private var merchant: String
    @Kept private var note: String
    @State private var errorMessage: String?

    init(repository: Repository, accounts: [Account], categories: [Category], template: Template, isNew: Bool) {
        self.repository = repository
        self.accounts = accounts
        self.categories = categories
        self.isNew = isNew
        var start = template
        // An account or category that is gone counts as none.
        if !accounts.contains(where: { $0.id == start.accountID }) { start.accountID = nil }
        if !accounts.contains(where: { $0.id == start.destinationAccountID }) { start.destinationAccountID = nil }
        if !categories.contains(where: { $0.id == start.categoryID }) { start.categoryID = nil; start.detail = nil }
        let draft = isNew && !template.name.isEmpty ? nil : FormDraft("template", isNew ? nil : template.id.uuidString, of: isNew ? nil : template, in: repository.defaults)
        self.draft = draft
        _template = Kept(start, "template", draft)
        _amountText = Kept(template.amountSen.map(Money.plain) ?? "", "amountText", draft)
        _merchant = Kept(template.merchant ?? "", "merchant", draft)
        _note = Kept(template.note ?? "", "note", draft)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") { ClearableTextField(title: "Template name", text: $template.name) }
                    .listRowBackground(Theme.card)
                Section {
                    Picker("Type", selection: $template.type) {
                        ForEach([TransactionType.expense, .income, .transfer, .refund], id: \.self) {
                            Text($0.rawValue.capitalized).tag($0)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                .listRowBackground(Theme.card)
                Section {
                    MoneyField(text: $amountText)
                } header: {
                    Text("Amount (optional)").foregroundStyle(Theme.muted)
                } footer: {
                    Text("Leave it empty if it changes every time.").foregroundStyle(Theme.muted)
                }
                .listRowBackground(Theme.card)
                Section {
                    accountPicker(template.type == .transfer ? "From account" : "Account", $template.accountID)
                    if template.type == .transfer {
                        accountPicker("To account", $template.destinationAccountID)
                    } else {
                        CategoryPicker(categories: categories, selection: $template.categoryID, detail: $template.detail, income: template.type == .income)
                        SubcategoryPicker(category: category, detail: $template.detail)
                    }
                }
                .listRowBackground(Theme.card)
                Section("Details") {
                    ClearableTextField(title: "Merchant (optional)", text: $merchant)
                    ClearableTextField(title: "Note (optional)", text: $note)
                    Picker("Payment method", selection: $template.paymentMethod) {
                        Text("None").tag(PaymentMethod?.none)
                        ForEach(PaymentMethod.allCases, id: \.self) { Text($0.displayName).tag(PaymentMethod?.some($0)) }
                    }
                }
                .listRowBackground(Theme.card)
                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(Theme.error) }
                        .listRowBackground(Theme.card)
                }
            }
            .onChange(of: template.categoryID) {
                if let detail = template.detail, category?.extra.details?.contains(detail) != true { template.detail = nil }
            }
            .tint(Theme.amber)
            .themedForm()
            .navigationTitle(isNew ? "New template" : "Edit template")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
            }
        }
        .ends(draft)
    }

    private var category: Category? { categories.first { $0.id == template.categoryID } }

    private func accountPicker(_ title: String, _ selection: Binding<UUID?>) -> some View {
        Picker(title, selection: selection) {
            Text("Not set").tag(UUID?.none)
            ForEach(accounts) { Text($0.name).tag(UUID?.some($0.id)) }
        }
    }

    private func save() {
        var result = template
        result.amountSen = nil
        if !amountText.isEmpty {
            switch Money.parse(amountText) {
            case .success(let sen): result.amountSen = sen
            case .failure(let error): errorMessage = message(for: error); return
            }
        }
        if result.type == .transfer { result.categoryID = nil } else { result.destinationAccountID = nil }
        if result.categoryID == nil { result.detail = nil }
        result.merchant = repository.clean(merchant)
        result.note = repository.clean(note)
        do {
            result.name = try repository.validName(result.name, existing: [])
            try repository.save(result)
            dismiss()
        } catch { errorMessage = userMessage(for: error) }
    }
}
