import SwiftData
import SwiftUI

struct BillSplitView: View {
    let repository: Repository

    @Query private var items: [ItemModel]
    @Payments private var payments
    var focus: UUID?
    @State private var editing: SharedBill?
    @State private var scanning = false
    @State private var picking = false
    @State private var scan: SplitReceipt?

    var body: some View {
        let splits = items.values(BillSplit.self).sorted { ($0.date, $0.id.uuidString) > ($1.date, $1.id.uuidString) }
        let rows = Dictionary(uniqueKeysWithValues: payments.map { ($0.id, $0) })
        let ledger = PaybackLedger(items, payments)
        let payments = items.values(BillPayment.self)
        let bills = items.values(SharedBill.self).map { $0.including(payments) }.sorted { $0.date > $1.date }
        let dues = Dictionary(uniqueKeysWithValues: bills.map { ($0.id, ledger.dues(of: $0)) })
        let open = bills.filter { dues[$0.id]??.isEmpty != true }
        let done = bills.filter { dues[$0.id]??.isEmpty == true }
        CardPage {
            VStack(spacing: 6) {
                Button { scanning = true } label: {
                    Label("Scan Receipt", glyph: "doc.viewfinder")
                        .font(Theme.font(.headline, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .foregroundStyle(Theme.onAction).background(Theme.actionFill, in: .capsule)
                }
                Button("New Split", glyph: "plus.circle") { editing = .start() }
                    .frame(maxWidth: .infinity, minHeight: 44)
                Divider()
                Button("Split Existing Transaction", glyph: "list.bullet.rectangle") { picking = true }
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.press).foregroundStyle(Theme.apricot).padding(14).card(radius: 22).cardListRow()
            if let focus, let bill = bills.first(where: { $0.id == focus }) {
                SharedBillCard(repository: repository, bill: bill, rows: rows, dues: dues[focus] as? [BillDue] ?? [], expanded: true)
            }
            ForEach([false, true], id: \.self) { settled in
                let group = (settled ? done : open).filter { $0.id != focus }
                if !group.isEmpty {
                    Section {
                        ForEach(group) { bill in SharedBillCard(repository: repository, bill: bill, rows: rows, dues: dues[bill.id] as? [BillDue] ?? []) }
                    } header: { Text(settled ? "Completed" : "Outstanding").foregroundStyle(Theme.muted).cardAlignedHeader() }
                }
            }
            if !splits.isEmpty { Text("Earlier splits").foregroundStyle(Theme.muted).cardListRow() }
            ForEach(splits) { split in
                let state = split.state(in: rows)
                NavigationLink { SplitDetailView(repository: repository, splitID: split.id) } label: {
                    CardRow(symbol: state.waitingSen > 0 ? "divide" : "checkmark", highlighted: state.waitingSen == 0,
                            title: split.name(expense: state.expense), subtitle: "\(PayLaterFormat.dayYear(split.date)) · \(split.parts.count) people",
                            amount: Money.format(state.waitingSen > 0 ? state.waitingSen : split.totalSen),
                            amountColor: state.waitingSen > 0 ? Theme.text : Theme.muted, caption: state.waitingSen > 0 ? "to come back" : "all paid")
                }
                .buttonStyle(.press)
                .cardListRow()
            }
        }
        .navigationTitle("Bill Splits")
        .navigationLinkIndicatorVisibility(.hidden)
        .themedScroll()
        .toolbar { ToolbarItem(placement: .primaryAction) { Button("Split a bill", glyph: "plus") { editing = .start() } } }
        .sheet(item: $editing) { SharedBillEditor(repository: repository, initial: $0) }
        .sheet(isPresented: $scanning, onDismiss: {
            if let scan { editing = .start(scan: scan); self.scan = nil }
        }) { SplitReceiptScan { scan = $0 } }
        .sheet(isPresented: $picking) {
            NavigationStack {
                SpendingPicker(title: "Choose an expense", rows: rows.values.filter { $0.availableForSplit && $0.type == .expense },
                               isOn: { _ in false }) { row in
                    picking = false
                    editing = .start(row: row)
                }.toolbar { Button("Cancel") { picking = false } }
            }
        }
    }
}

private extension BillSplit {
    func name(expense: Transaction?) -> String { title ?? expense?.merchant ?? "Shared bill" }
}
private extension BillSplit.Part {
    var label: String { isMe == true ? "You" : name }
}

private struct SplitDetailView: View {
    let repository: Repository
    let splitID: UUID

    @Environment(\.dismiss) private var dismiss
    @Query private var items: [ItemModel]
    @Payments private var payments
    @Query(sort: \AccountModel.name) private var accountModels: [AccountModel]
    @Query(sort: \CategoryModel.name) private var categoryModels: [CategoryModel]
    @State private var editing = false
    @State private var openRow: Transaction?
    @State private var paying: BillSplit.Part?
    @State private var deleting = false
    @State private var errorMessage: String?

    var body: some View {
        let split = items.first { $0.id == splitID }?.value(BillSplit.self)
        let state = split?.state(in: Dictionary(uniqueKeysWithValues: payments.map { ($0.id, $0) }))
        CardPage {
            if let split, let state {
                HStack(alignment: .top, spacing: 12) {
                    PeopleFigure(title: "Total", sen: split.totalSen)
                    PeopleFigure(title: "Your part", sen: split.parts.first { $0.isMe == true }?.amountSen ?? 0)
                    PeopleFigure(title: "To come back", sen: state.waitingSen, color: state.waitingSen > 0 ? Theme.financialHighlight : Theme.income)
                }
                .padding(18)
                .card(radius: 22)
                .cardListRow()
                if let changed = state.changedSen {
                    notice("The expense is now \(Money.format(changed)), but this split adds up to \(Money.format(split.totalSen)).", action: "Split it again")
                } else if state.expenseIsGone {
                    notice("The expense of this split was deleted.", action: nil)
                }
                Section { people(split, state) } header: { Text("People").foregroundStyle(Theme.muted).cardAlignedHeader() }
                Text(split.expenseID == nil ? "This split has no expense, so ticks don't change your balance or spending."
                     : "A share received in an account is a refund of the expense, so your spending drops to your own part.")
                    .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                    .cardListRow()
                if let expense = state.expense {
                    Section {
                        Button { openRow = expense } label: {
                            TransactionRow(transaction: expense, accounts: accountModels.map(\.value), categories: categoryModels.map(\.value),
                                           showDate: true, grouped: true, compact: true, smallText: true)
                        }
                        .buttonStyle(.press)
                        .swipeToDelete(inCard: true) { run { try repository.deleteTransaction(id: expense.id) } }
                        .padding(.horizontal, 18).padding(.vertical, 6).rowsCard()
                        .cardListRow()
                    } header: { Text("Expense").foregroundStyle(Theme.muted).cardAlignedHeader() }
                }
            }
        }
        .navigationTitle(split.map { $0.name(expense: state?.expense) } ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .themedScroll()
        .toolbar {
            if let split {
                ToolbarItem(placement: .primaryAction) { ShareLink(item: split.shareText) }
                ToolbarItem(placement: .primaryAction) {
                    Menu("Options", glyph: "ellipsis") {
                        Button("Edit", glyph: "pencil") { editing = true }
                        Button("Delete", glyph: "trash", role: .destructive) { deleting = true }
                    }
                }
            }
        }
        .onChange(of: split == nil) { _, gone in if gone { dismiss() } }
        .sheet(isPresented: $editing) { SplitForm(repository: repository, split: split, expense: state?.expense) }
        .sheet(item: $openRow) { row in
            TransactionFormView(repository: repository, accounts: accountModels.map(\.value), categories: categoryModels.map(\.value), editing: row)
        }
        .confirmationDialog("Where did it go?", isPresented: Binding(get: { paying != nil }, set: { if !$0 { paying = nil } }),
                            titleVisibility: .visible, presenting: paying) { part in
            ForEach(moneyAccounts(accountModels)) { account in
                Button(account.name) { run { try repository.markPaid(splitID: splitID, partID: part.id, accountID: account.id) } }
            }
            Button("Just tick it") { run { try repository.markPaid(splitID: splitID, partID: part.id, accountID: nil) } }
        } message: { part in
            Text("An account gets \(Money.format(part.amountSen)) from \(part.name) as a refund. If a bank alert already logged it as income, delete that entry. A tick alone changes no balance.")
        }
        .alert("Delete this split?", isPresented: $deleting) {
            Button("Cancel", role: .cancel) {}
            if state?.refunds.isEmpty == false {
                Button("Delete split, keep refunds") { run { try repository.deleteSplit(id: splitID, withRefunds: false) } }
                Button("Delete both", role: .destructive) { run { try repository.deleteSplit(id: splitID, withRefunds: true) } }
            } else {
                Button("Delete split", role: .destructive) { run { try repository.deleteSplit(id: splitID, withRefunds: false) } }
            }
        } message: {
            Text(state?.refunds.isEmpty == false ? "Your expense stays. Kept refunds stay in the account's balance and keep your spending down."
                 : "Your expense stays.")
        }
        .alert("Couldn't save", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }

    private func notice(_ text: String, action: String?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(text, glyph: "exclamationmark.circle").font(Theme.font(.subheadline)).foregroundStyle(Theme.text)
            if let action {
                Button(action) { editing = true }.buttonStyle(.press).font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(Theme.amber)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.amberWash, in: .rect(cornerRadius: 16))
        .cardListRow()
    }

    private func people(_ split: BillSplit, _ state: BillSplit.State) -> some View {
        VStack(spacing: 0) {
            ForEach(split.parts) { part in
                if part.id != split.parts.first?.id { Rectangle().fill(Theme.divider).frame(height: 0.5).padding(.leading, 40) }
                let refund = state.refunds[part.id]
                let isMe = part.isMe == true, paid = isMe || refund != nil || part.paidOutside == true
                let status = isMe ? "Your own part"
                    : refund.map { row in "Paid back \(Money.format(row.amountSen ?? 0)) to \(accountModels.first { $0.id == row.accountID }?.name ?? "an account")" }
                    ?? (paid ? "Paid outside Trekk" : "Not paid yet")
                Button {
                    if paid { run { try repository.unmarkPaid(splitID: splitID, partID: part.id) } }
                    else if state.expense == nil { run { try repository.markPaid(splitID: splitID, partID: part.id, accountID: nil) } }
                    else { paying = part }
                } label: {
                    HStack(spacing: 14) {
                        TrekkGlyph(isMe ? "person.fill" : paid ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 22)).foregroundStyle(isMe ? Theme.muted : paid ? Theme.income : Theme.financialHighlight).frame(width: 26)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(part.label).font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(Theme.text)
                            Text(status).font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                        }
                        .lineLimit(1)
                        Spacer(minLength: 8)
                        Text(Money.format(part.amountSen)).font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1).layoutPriority(1)
                    }
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.press)
                .disabled(isMe)
                .accessibilityHint(isMe ? "" : paid ? "Takes the tick back" : "Marks as paid")
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 6)
        .card(radius: 24)
        .cardListRow()
    }

    private func run(_ action: () throws -> Void) { do { try action() } catch { errorMessage = userMessage(for: error) } }
}

private struct SplitForm: View {
    private struct Person: Identifiable {
        var id = UUID()
        var name = ""
        var isMe = false
        var amount = ""
        var shares = 1
    }
    private struct Item: Identifiable {
        var id = UUID()
        var name = ""
        var amount = ""
        var people: Set<UUID> = []
    }

    let repository: Repository
    private let split: BillSplit?

    @Environment(\.dismiss) private var dismiss
    @Query private var items: [ItemModel]
    @Payments private var payments
    @State private var expense: Transaction?
    @State private var title: String
    @State private var totalText: String
    @State private var method: BillSplit.Method
    @State private var people: [Person]
    @State private var lines: [Item]
    @State private var serviceText: String
    @State private var taxText: String
    @State private var discountText: String
    @State private var picking = false
    @State private var issue: FormIssue?

    init(repository: Repository, split: BillSplit?, expense: Transaction?) {
        self.repository = repository
        self.split = split
        _expense = State(initialValue: expense)
        _title = State(initialValue: split?.title ?? "")
        // A total that came from the items stays theirs.
        let own = split.map { $0.method == .items && $0.totalSen == $0.linesSen } ?? false
        _totalText = State(initialValue: own ? "" : moneyText(split?.totalSen))
        _method = State(initialValue: split?.method ?? .equal)
        _people = State(initialValue: split?.parts.map { Person(id: $0.id, name: $0.name, isMe: $0.isMe == true, amount: Money.plain($0.amountSen), shares: $0.shares ?? 1) }
                        ?? [Person(name: "You", isMe: true), Person()])
        _lines = State(initialValue: split?.lines?.map { Item(name: $0.name, amount: Money.plain($0.amountSen), people: Set($0.people ?? [])) } ?? [])
        _serviceText = State(initialValue: moneyText(split?.serviceSen))
        _taxText = State(initialValue: moneyText(split?.taxSen))
        _discountText = State(initialValue: moneyText(split?.discountSen))
    }

    var body: some View {
        NavigationStack {
            Form(issue: $issue) {
                Section {
                    Button { picking = true } label: {
                        LabeledContent("Expense") { Text(expense.map { $0.rowTitle(categoryName: nil) } ?? "None").foregroundStyle(Theme.apricot).lineLimit(1) }
                    }
                    .foregroundStyle(Theme.text)
                    if expense != nil {
                        LabeledContent("Total", value: Money.format(expense?.amountSen ?? 0))
                        Button("Use another total") { expense = nil }
                    } else {
                        MoneyField(title: "Total", text: $totalText).formField(.amount, $issue, totalText)
                    }
                    ClearableTextField(title: "Title (optional)", text: $title)
                } footer: {
                    FormFooterNote(text: expense == nil ? "Pick the expense you paid, or type a total. With an expense, friends' shares can come back as refunds." : "The expense stays yours in full until friends pay you back.")
                }
                .listRowBackground(Theme.card)
                Section {
                    SegmentedSelector("Split", selection: $method, options: BillSplit.Method.allCases) { $0.title }
                }
                .listRowBackground(Theme.card)
                peopleSection
                if method == .items { itemSections }
                Section { result }.listRowBackground(Theme.card)
            }
            .themedForm()
            .tint(Theme.amber)
            .navigationTitle(split == nil ? "Split a bill" : "Edit split")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
            }
            .navigationDestination(isPresented: $picking) {
                let taken = Set(items.values(BillSplit.self).filter { $0.id != split?.id }.compactMap(\.expenseID))
                SpendingPicker(title: "Choose an expense", rows: payments.filter {
                    $0.type == .expense && $0.spendingSen > 0 && $0.extra.groupID == nil && !taken.contains($0.id)
                }, isOn: { $0.id == expense?.id }) { pick($0); picking = false }
            }
        }
    }

    private var peopleSection: some View {
        Section("People") {
            ForEach($people) { $person in
                HStack(spacing: 10) {
                    if person.isMe { Text("You").foregroundStyle(Theme.text) } else { ClearableTextField(title: "Name", text: $person.name) }
                    Spacer(minLength: 0)
                    switch method {
                    case .amounts: MoneyField(title: "0.00", text: $person.amount).frame(maxWidth: 150)
                    case .shares:
                        Stepper("\(person.shares) share\(person.shares == 1 ? "" : "s")", value: $person.shares, in: 0...100).fixedSize()
                    default: EmptyView()
                    }
                }
                .deleteDisabled(person.isMe)
            }
            .onDelete { offsets in
                let gone = offsets.map { people[$0].id }
                people.remove(atOffsets: offsets)
                for i in lines.indices { lines[i].people.subtract(gone) }
            }
            Button("Add person", glyph: "plus") { people.append(Person()) }
                .formField(.people, $issue, people.map(\.name))
        }
        .listRowBackground(Theme.card)
    }

    @ViewBuilder private var itemSections: some View {
        Section {
            ForEach($lines) { $line in
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        ClearableTextField(title: "Item", text: $line.name)
                        MoneyField(title: "0.00", text: $line.amount).frame(maxWidth: 150)
                    }
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(people) { person in
                                let on = line.people.contains(person.id)
                                Button { if on { line.people.remove(person.id) } else { line.people.insert(person.id) } } label: {
                                    Text(person.isMe ? "You" : person.name.isEmpty ? "Unnamed" : person.name).font(Theme.font(.caption, weight: .semibold))
                                        .foregroundStyle(on ? Theme.onSelected : Theme.text)
                                        .padding(.horizontal, 12).padding(.vertical, 7)
                                        .choiceBackground(on, in: .capsule, idle: Theme.raised)
                                }
                                .buttonStyle(.press)
                                .accessibilityAddTraits(on ? .isSelected : [])
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
                .padding(.vertical, 4)
            }
            .onDelete { lines.remove(atOffsets: $0) }
            Button("Add item", glyph: "plus") { lines.append(Item()) }
        } header: { Text("Items").foregroundStyle(Theme.muted) } footer: { FormFooterNote(text: "Tap who had it. Nobody chosen means everybody.") }
        .listRowBackground(Theme.card)
        Section {
            LabeledContent("Service charge") { MoneyField(title: "0.00", text: $serviceText).frame(maxWidth: 150) }
            LabeledContent("Tax") { MoneyField(title: "0.00", text: $taxText).frame(maxWidth: 150) }
            LabeledContent("Discount") { MoneyField(title: "0.00", text: $discountText).frame(maxWidth: 150) }
        } header: { Text("Charges (optional)").foregroundStyle(Theme.muted) } footer: { FormFooterNote(text: "Shared in proportion to what each person had.") }
        .listRowBackground(Theme.card)
    }

    /// What everybody pays, or what is missing.
    @ViewBuilder private var result: some View {
        switch draft().flatMap({ $0.sharedOut() }) {
        case .success(let done):
            ForEach(done.parts) { part in
                LabeledContent(part.isMe == true ? "You" : part.name.isEmpty ? "Unnamed" : part.name, value: Money.format(part.amountSen))
            }
            LabeledContent("Total", value: Money.format(done.totalSen)).font(Theme.font(.body, weight: .semibold))
            if done.method == .items, done.linesSen != done.totalSen {
                Text("The items and charges come to \(Money.format(done.linesSen)). The difference to the total is shared in proportion too.")
                    .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
            }
        case .failure(let problem):
            Text(problem.message).font(Theme.font(.subheadline)).foregroundStyle(issue?.at == .summary ? Theme.error : Theme.muted)
                .id(FormSpot.summary)
        }
    }

    private func pick(_ row: Transaction) {
        expense = row
        issue = nil
        // The receipt's items, unless some were typed already. A discount line becomes the discount.
        guard lines.isEmpty, let receipt = row.extra.items, !receipt.isEmpty else { return }
        lines = receipt.filter { $0.amountSen > 0 }.map { Item(name: $0.name, amount: Money.plain($0.amountSen)) }
        discountText = moneyText(-receipt.filter { $0.amountSen < 0 }.reduce(0) { $0 + $1.amountSen })
        method = .items
    }

    private func draft() -> Result<BillSplit, PeopleProblem> {
        func sen(_ text: String) -> Int? { optionalSen(text) }
        let wrong = Result<BillSplit, PeopleProblem>.failure(PeopleProblem("Enter amounts like 12.50."))
        guard let total = expense?.amountSen ?? sen(totalText), let service = sen(serviceText), let tax = sen(taxText), let discount = sen(discountText) else { return wrong }
        var parts: [BillSplit.Part] = []
        for person in people {
            guard let amount = method == .amounts ? sen(person.amount) : 0 else { return wrong }
            parts.append(BillSplit.Part(id: person.id, name: person.name, isMe: person.isMe ? true : nil, amountSen: amount, shares: method == .shares ? person.shares : nil))
        }
        var typed: [BillSplit.Line] = []
        for line in lines where method == .items {
            guard let amount = sen(line.amount) else { return wrong }
            if amount > 0 { typed.append(BillSplit.Line(name: line.name, amountSen: amount, people: line.people.isEmpty ? nil : people.map(\.id).filter(line.people.contains))) }
        }
        let byItem = method == .items
        return .success(BillSplit(id: split?.id ?? UUID(), title: title, date: expense?.occurredAt ?? split?.date ?? .now, expenseID: expense?.id, totalSen: total,
                                  method: method, parts: parts, lines: byItem ? typed : nil, serviceSen: byItem && service > 0 ? service : nil,
                                  taxSen: byItem && tax > 0 ? tax : nil, discountSen: byItem && discount > 0 ? discount : nil))
    }

    private func save() {
        do {
            if expense == nil, (optionalSen(totalText) ?? 0) <= 0 { return issue = FormIssue(.amount, "Enter the total.") }
            try repository.saveSplit(draft().get())
            dismiss()
        } catch {
            let message = userMessage(for: error)
            if case .invalidName = error as? RepositoryError { issue = FormIssue(.people, "Enter a name for each person.") }
            else if case .failure = draft().flatMap({ $0.sharedOut() }) { issue = FormIssue(.summary, message) }
            else { issue = FormIssue(.form, message) }
        }
    }
}

/// Payments to tick, newest first.
struct SpendingPicker: View {
    let title: String
    let rows: [Transaction]
    let isOn: (Transaction) -> Bool
    let onTap: (Transaction) -> Void

    private static let limit = 50
    @Query(sort: \AccountModel.name) private var accountModels: [AccountModel]
    @Query(sort: \CategoryModel.name) private var categoryModels: [CategoryModel]
    @State private var search = ""

    var body: some View {
        let accounts = accountModels.map(\.value), categories = categoryModels.map(\.value)
        let found = Ledger.filter(rows, query: search, dateRange: nil, accounts: accounts, categories: categories)
            .sorted { ($0.occurredAt ?? .distantPast) > ($1.occurredAt ?? .distantPast) }
        List {
            HStack(spacing: 8) {
                TrekkGlyph("magnifyingglass").foregroundStyle(Theme.muted)
                ClearableTextField(title: "Search", text: $search)
            }
            .padding(14)
            .card(radius: 24)
            .cardListRow()
            if !found.isEmpty { card(Array(found.prefix(Self.limit)), accounts, categories) }
            if found.isEmpty { Text("No payments found").font(Theme.font(.subheadline)).foregroundStyle(Theme.muted).frame(maxWidth: .infinity).cardListRow() }
            if found.count > Self.limit { Text("Search to find older ones.").font(Theme.font(.caption)).foregroundStyle(Theme.muted).cardListRow() }
        }
        .listStyle(.plain)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .themedScroll()
    }

    private func card(_ rows: [Transaction], _ accounts: [Account], _ categories: [Category]) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(rows) { row in
                let on = isOn(row)
                if row.id != rows.first?.id { Rectangle().fill(Theme.divider).frame(height: 0.5).padding(.leading, 36) }
                Button { onTap(row) } label: {
                    HStack(spacing: 10) {
                        TrekkGlyph(on ? "checkmark.circle.fill" : "circle", size: 20).font(.system(size: 20)).foregroundStyle(on ? Theme.controlAccent : Theme.muted)
                        TransactionRow(transaction: row, accounts: accounts, categories: categories, showDate: true, grouped: true, compact: true, smallText: true)
                    }
                }
                .buttonStyle(.press)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .card(radius: 24)
        .cardListRow()
    }
}
