import SwiftData
import SwiftUI

/// Keep the text while typing, including a trailing decimal point. Invalid input blocks reconciliation.
struct SplitAmount: View {
    let label: String
    @Binding var value: Int
    var rate: Bool
    var signed: Bool
    var centered: Bool
    var detail: String?
    @State private var text: String

    init(_ label: String, _ value: Binding<Int>, rate: Bool = false, signed: Bool = false, centered: Bool = false, detail: String? = nil) {
        self.label = label
        _value = value
        self.rate = rate
        self.signed = signed
        self.centered = centered
        self.detail = detail
        _text = State(initialValue: moneyText(value.wrappedValue))
    }

    var body: some View {
        let entry = MoneyField(text: $text, allowsNegative: signed, large: centered, showsClear: false,
                               compact: true, percent: rate, emphasized: centered, label: label)
        Group {
            if centered {
                entry
            } else {
                LabeledContent {
                    entry
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(label)
                        if let detail { Text(detail).font(Theme.font(.caption)).foregroundStyle(Theme.muted) }
                    }
                }
            }
        }
        .onChange(of: text) { _, input in
            let filtered = Money.limitDecimals(input)
            if filtered != input { text = filtered; return }
            value = parsed(filtered)
        }
        .onChange(of: value) { _, new in
            // Keep in-progress decimals when the field itself produced this value.
            if parsed(text) != new { text = moneyText(new) }
        }
    }

    private func parsed(_ input: String) -> Int {
        let number = input.hasSuffix(".") ? input + "0" : input
        if number.isEmpty { return 0 }
        if case .success(let sen) = Money.parseBalance(number), signed || sen >= 0 { return sen }
        return Money.maxSen + 1
    }
}

private struct SplitDraft: Codable {
    let bill: SharedBill
    let original: SharedBill?
    let payer: UUID?
}

struct SharedBillEditor: View {
    let repository: Repository
    let initial: SharedBill
    let original: SharedBill?
    var onSaved: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \AccountModel.name) private var accountModels: [AccountModel]
    @Query private var categories: [CategoryModel]
    @Query private var records: [ItemModel]
    @Query private var transactions: [TransactionModel]
    @State private var bill: SharedBill
    @State private var payer: UUID?
    @State private var issue: FormIssue?
    @State private var problem: String?
    @State private var discard = false
    @State private var confirm = false
    @State private var draftEnded = false
    @State private var addingAccount = false
    @State private var restore: SplitDraft?
    @State private var match: UUID?
    @State private var removing: BillPerson?
    @State private var expanded: UUID?
    @State private var scanning = false

    init(repository: Repository, initial: SharedBill, original: SharedBill? = nil, onSaved: (() -> Void)? = nil) {
        self.repository = repository
        var initial = initial
        if original == nil, !initial.linked, !initial.merchant.isEmpty {
            let pick = try? repository.suggestedCategory(for: initial.merchant, type: .expense)
            initial.categoryID = pick?.categoryID
            initial.take(pick)
        }
        self.initial = initial
        self.original = original
        self.onSaved = onSaved
        _bill = State(initialValue: initial)
        let paid = initial.people.filter { $0.paidSen > 0 }
        _payer = State(initialValue: paid.count > 1 ? nil : (paid.first ?? initial.me)?.id)
    }

    private var draftKey: String { "trekk.split.draft." + ((original?.id ?? initial.expenseID)?.uuidString ?? "new") }
    private var accounts: [Account] { moneyAccounts(accountModels) }
    private var matches: [Transaction] {
        guard !bill.linked else { return [] }
        if let original, original.me?.paidSen == bill.me?.paidSen, original.accountID == bill.accountID,
           original.date == bill.date { return [] }
        return Transaction.billMatches(transactions.map(\.value), type: .expense, sen: bill.me?.paidSen ?? 0,
                                      date: bill.date, account: bill.accountID, merchant: bill.merchant)
    }
    /// Where the form goes to say why it can't be saved.
    private func spot(of message: String) -> FormSpot {
        if bill.totalSen <= 0 { return .amount }
        if message.hasPrefix("Choose the account") { return bill.linked ? .summary : .account }
        if message.hasPrefix("Contributions") || message.hasPrefix("Your contribution") { return .person }
        if message.hasPrefix("Include yourself") || message == "Enter a name for each person." { return .people }
        if message.hasPrefix("Percentages") && bill.method == .percentage || message.hasPrefix("Shares") && bill.method == .uneven { return .shares }
        return bill.method == .items && message.contains("item") ? .items : .summary
    }

    /// Why Save did nothing, where no single row is to blame.
    @ViewBuilder private func refusal(_ spot: FormSpot) -> some View {
        if let issue, issue.at == spot {
            Text(issue.text).font(Theme.font(.caption)).foregroundStyle(Theme.error).id(spot)
        }
    }

    private var changed: Bool {
        let originalPayers = initial.people.filter { $0.paidSen > 0 }
        let originalPayer = originalPayers.count > 1 ? nil : (originalPayers.first ?? initial.me)?.id
        return bill != initial || payer != originalPayer || match != nil ||
            (original == nil && !initial.linked && (!initial.lines.isEmpty || !initial.charges.isEmpty || !initial.receipt.isEmpty))
    }
    private var linkedAmount: Int? {
        guard bill.linked else { return nil }
        return transactions.first { $0.id == bill.expenseID }?.value.amountSen
    }
    private var validation: String? {
        if bill.linked {
            guard let linkedAmount else { return "The linked expense is unavailable." }
            if linkedAmount != bill.me?.paidSen { return "Your contribution must match the linked expense." }
            if bill.method == .items, let total = bill.receiptTotal, total != bill.totalSen,
               bill.me?.paidSen == bill.totalSen {
                return "Your receipt totals \(Money.format(total)), but the linked expense is \(Money.format(linkedAmount))."
            }
        }
        do { _ = try bill.calculate() } catch { return userMessage(for: error) }
        if (bill.me?.paidSen ?? 0) > 0 && bill.accountID == nil && match == nil { return "Choose the account you paid from." }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form(issue: $issue) {
                amountHeader
                details
                participants
                payment
                KindSelector("Split method", selection: $bill.method, options: BillMethod.allCases, title: \.title)
                if bill.method == .uneven || bill.method == .percentage { shares }
                if bill.method == .items { items }
                summary
            }
            .themedForm().tint(Theme.amber)
            .onChange(of: bill) { issue = nil }
            .navigationTitle(original == nil ? "New Split" : "Edit split").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { if changed { discard = true } else { finish() } } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if let validation { issue = FormIssue(spot(of: validation), validation) }
                        else if original != nil || (!matches.isEmpty && match == nil) { confirm = true } else { save() }
                    }
                }
            }
            .interactiveDismissDisabled(changed)
            .sheet(isPresented: $scanning) {
                SplitReceiptScan { receipt in
                    let imported = SharedBill.start(scan: receipt)
                    bill.lines += imported.lines
                    bill.charges += imported.charges
                    if !imported.receipt.isEmpty && imported.receipt != bill.receipt {
                        bill.receipt = [bill.receipt, imported.receipt].filter { !$0.isEmpty }.joined(separator: "\n")
                    }
                    if bill.totalSen == 0 && !bill.linked { bill.totalSen = imported.totalSen }
                }
            }
            .sheet(isPresented: $addingAccount) { AccountEditView(repository: repository, account: nil) }
            .onAppear {
                if let data = repository.defaults.data(forKey: draftKey),
                   let draft = try? JSONDecoder().decode(SplitDraft.self, from: data), draft.original?.including(original?.payments ?? []) == original {
                    restore = draft
                } else if changed { persist() }
            }
            .onChange(of: bill) { persist() }
            .onChange(of: bill.totalSen) { updatePayer() }
            .onChange(of: payer) { updatePayer(); persist() }
            .onChange(of: matches.map(\.id)) { if let match, !matches.contains(where: { $0.id == match }) { self.match = nil } }
            .alert("Discard changes?", isPresented: $discard) {
                Button("Keep draft", role: .cancel) { persist(); draftEnded = true; dismiss() }
                Button("Discard", role: .destructive) { finish() }
            } message: {
                Text("Your unsaved changes will be lost if you discard this split.")
            }
            .alert("Remove participant?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                   presenting: removing) { person in
                Button("Cancel", role: .cancel) {}
                Button("Remove", role: .destructive) { remove(person) }
            } message: { person in
                Text("Remove \(person.name) and their assignments from this split?")
            }
            .alert("Resume your draft?", isPresented: Binding(get: { restore != nil }, set: { if !$0 { restore = nil } }),
                   presenting: restore) { draft in
                Button("Resume") { bill = draft.bill.including(original?.payments ?? []); payer = draft.payer }
                Button("Discard draft", role: .destructive) { repository.defaults.removeObject(forKey: draftKey) }
            }
            .alert(original == nil ? "Record another expense?" : "Review changes", isPresented: $confirm) {
                Button("Save") { save() }
                Button("Cancel", role: .cancel) {}
            } message: {
                if let original {
                    Text("Before\n\(original.duesText)\n\nAfter\n\(bill.duesText)\n\nYour contribution \(Money.format(original.me?.paidSen ?? 0)) → \(Money.format(bill.me?.paidSen ?? 0)). All recorded repayments stay. Reversed amounts may need a refund.")
                } else { Text("A similar transaction already exists. Save separately only if this was another purchase.") }
            }
            .alert("Couldn’t save", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK") {}
            } message: { Text(problem ?? "") }
        }
        .onDisappear(perform: endDraft)
    }

    private var amountHeader: some View {
        Section {
            VStack(spacing: 10) {
                Text("BILL TOTAL")
                    .font(Theme.font(.caption, weight: .semibold)).tracking(1).foregroundStyle(Theme.muted)
                SplitAmount("Bill total", $bill.totalSen, centered: true)
                if bill.linked {
                    let link = if let linkedAmount {
                        linkedAmount == bill.totalSen ? "Linked expense" : "Linked expense · " + Money.format(linkedAmount)
                    } else { "Linked expense unavailable" }
                    Label(link, glyph: "link").font(Theme.font(.subheadline)).foregroundStyle(Theme.muted)
                }
            }.frame(maxWidth: .infinity).padding(.vertical, 6)
            .formField(.amount, $issue, bill.totalSen, centered: true)
        }.listRowBackground(Color.clear)
    }

    private var details: some View {
        Section("Bill details") {
            ClearableTextField(title: "Bill title", text: $bill.title)
            ClearableTextField(title: "Merchant", text: $bill.merchant)
            DatePicker("Date", selection: $bill.date).environment(\.timeZone, Ledger.timeZone)
            if !bill.linked && match == nil { CategoryPicker(categories: categories.map(\.value), selection: .pick($bill.categoryID, $bill)) }
        }.listRowBackground(Theme.card)
    }

    private var recent: [BillPerson] {
        // A person is a name here, and has another id in every bill.
        var seen = Set(bill.people.map { DebtLedger.key($0.name) })
        let history = records.values(SharedBill.self).sorted { $0.date > $1.date }.flatMap(\.people)
        let previous = history.filter { !$0.isMe && seen.insert(DebtLedger.key($0.name)).inserted }
        let others = ((try? repository.paybacks())?.people ?? []).filter { seen.insert(DebtLedger.key($0.name)).inserted }.map { BillPerson(name: $0.name) }
        return previous.filter(\.favourite) + previous.filter { !$0.favourite } + others
    }

    private var participants: some View {
        Section("People") {
            ForEach($bill.people) { $person in
                HStack {
                    TextField(person.isMe ? "Me" : "Name", text: $person.name).foregroundStyle(Theme.text)
                    if !person.isMe {
                        Button { person.favourite.toggle() } label: {
                            TrekkGlyph(person.favourite ? "star.fill" : "star", size: 20).frame(minWidth: 44, minHeight: 44)
                        }
                        .accessibilityLabel(person.favourite ? "Unfavourite \(person.name)" : "Favourite \(person.name)")
                        .accessibilityAddTraits(person.favourite ? .isSelected : [])
                        Button {
                            if bill.charges.contains(where: { $0.people == [person.id] }) {
                                problem = "Change the selected people on the adjustment before removing this person."
                            } else { removing = person }
                        } label: {
                            TrekkGlyph("minus.circle", size: 20).frame(minWidth: 44, minHeight: 44)
                        }
                        .accessibilityLabel("Remove \(person.name)")
                        .disabled(!canRemove(person))
                    }
                }.buttonStyle(.borderless)
            }
            Button("Add person", glyph: "person.badge.plus") { bill.people.append(BillPerson()) }
                .formField(.people, $issue, bill.people)
            if !recent.isEmpty {
                Menu("Recent & favourites", glyph: "person.2") {
                    ForEach(recent) { person in
                        Button(person.name, glyph: person.favourite ? "star.fill" : "person") {
                            bill.people.append(BillPerson(id: person.id, name: person.name, favourite: person.favourite))
                        }
                    }
                }
            }
        }.listRowBackground(Theme.card)
    }

    private var shares: some View {
        let percent = bill.method == .percentage
        let preview = percent ? try? bill.calculate(partial: true) : nil
        return Section("Shares") {
            ForEach($bill.people) { $person in
                if percent {
                    let amount = preview.flatMap { $0.shares[person.id] }.map { Money.format($0) }
                    SplitAmount(bill.name(person.id), $person.basisPoints, rate: true, detail: amount)
                } else {
                    SplitAmount(bill.name(person.id), $person.amountSen)
                }
            }
            if percent { assigned(bill.people.map(\.basisPoints).reduce(0, +), of: 10_000, rate: true) }
            else { assigned(bill.people.map(\.amountSen).reduce(0, +), of: bill.totalSen) }
            refusal(.shares)
        }.listRowBackground(Theme.card)
    }

    @ViewBuilder private var payment: some View {
        Section("Payment") {
            Picker("Paid by", selection: $payer) {
                ForEach(bill.people) { p in Text(bill.name(p.id)).tag(Optional(p.id)) }
                Text("Multiple people").tag(UUID?.none)
            }.tint(Theme.muted)
            if payer == nil {
                ForEach($bill.people) { $p in SplitAmount(bill.name(p.id), $p.paidSen) }
                assigned(bill.people.map(\.paidSen).reduce(0, +), of: bill.totalSen)
            }
            refusal(.person)
            if bill.linked, let account = accounts.first(where: { $0.id == bill.accountID }) {
                LabeledContent("Paid from", value: account.name)
            } else if !bill.linked && (bill.me?.paidSen ?? 0) > 0 && match == nil {
                AccountPicker(accounts: accounts, selection: $bill.accountID)
                    .formField(.account, $issue, bill.accountID)
                if accounts.isEmpty {
                    Button("Add account") { addingAccount = true }
                }
            }
        }.listRowBackground(Theme.card)
        if !matches.isEmpty && original != nil {
            Text("Another recorded payment matches your contribution. Check Transactions before updating this expense.").foregroundStyle(Theme.warning)
        } else if !matches.isEmpty {
            Section("Link an existing purchase") {
                BillMatchPicker(rows: matches, accounts: accounts, selection: $match)
            }.listRowBackground(Theme.card)
        }
    }

    @ViewBuilder private var items: some View {
        Section("Items") {
            if bill.method == .items && !bill.lines.isEmpty && bill.people.count > 1 {
                ReceiptAssignment(people: bill.people.map { bill.name($0.id) }, items: bill.lines.map(\.name), quantities: bill.lines.map(\.quantity)) { weights in
                    for (i, values) in weights.enumerated() where bill.lines.indices.contains(i) && values.count == bill.people.count && values.contains(where: { $0 > 0 }) {
                        bill.lines[i].weights = Dictionary(uniqueKeysWithValues: zip(bill.people.map { $0.id.uuidString }, values).filter { $0.1 > 0 })
                        bill.lines[i].byQuantity = bill.lines[i].quantity > 1 && values.reduce(0, +) == bill.lines[i].quantity
                    }
                }
            }
            ForEach($bill.lines) { $line in
                let lineID = line.id
                SplitLineEditor(line: $line, bill: bill, expanded: binding(line.id)) {
                    guard !bill.charges.contains(where: { $0.lines == [lineID] }) else {
                        problem = "Change the eligible items on the adjustment before removing this item."
                        return
                    }
                    bill.lines.removeAll { $0.id == lineID }
                    for i in bill.charges.indices { bill.charges[i].lines.removeAll { $0 == lineID } }
                }
            }
            if !initial.receipt.isEmpty || !bill.receipt.isEmpty {
                DisclosureGroup("Receipt details") {
                    ClearableTextField(title: "Receipt details", text: $bill.receipt, axis: .vertical)
                }
            }
            Button(bill.lines.isEmpty ? "Scan receipt" : "Scan and add items", glyph: "doc.viewfinder") { scanning = true }
            Button("Add item", glyph: "plus") {
                let line = BillLine()
                expanded = line.id
                bill.lines.append(line)
            }
            refusal(.items)
        }.listRowBackground(Theme.card)
        Section("Discounts & charges") {
            ForEach($bill.charges) { $charge in
                SplitChargeEditor(charge: $charge, bill: bill, expanded: binding(charge.id)) {
                    bill.charges.removeAll { $0.id == charge.id }
                }
            }.onMove { bill.charges.move(fromOffsets: $0, toOffset: $1) }
            Menu("Add adjustment", glyph: "plus") {
                ForEach(BillChargeType.allCases, id: \.self) { type in
                    Button(type.rawValue) {
                        let charge = BillCharge(name: type.rawValue)
                        expanded = charge.id
                        bill.charges.append(charge)
                    }
                }
            }
            let subtotal = bill.lines.map(\.amountSen).reduce(0, +)
            LabeledContent("Subtotal", value: Money.format(subtotal))
            if let total = bill.receiptTotal {
                if total != subtotal { LabeledContent("Adjustments", value: Money.format(total - subtotal)) }
                LabeledContent("Receipt total", value: Money.format(total)).font(.headline)
                if !bill.linked && total > 0 && total != bill.totalSen {
                    Button("Use receipt total") { bill.totalSen = total }
                }
            }
        }.listRowBackground(Theme.card)
    }

    private func binding(_ id: UUID) -> Binding<Bool> {
        Binding(get: { expanded == id }, set: { if $0 { expanded = id } else if expanded == id { expanded = nil } })
    }

    @ViewBuilder private func assigned(_ value: Int, of total: Int, rate: Bool = false) -> some View {
        if total != value {
            let left = abs(total - value)
            let amount = rate ? Money.plain(left) + "%" : Money.format(left)
            Text(amount + (value > total ? " overallocated" : " unallocated"))
                .font(Theme.font(.subheadline)).foregroundStyle(Theme.warning)
        }
    }

    @ViewBuilder private var summary: some View {
        let issue = validation
        let preview = try? bill.calculate(partial: true)
        let me = bill.me?.id
        let inlineIssue = issue == "Percentages must add up to 100%." ||
            (bill.method == .uneven && issue?.hasPrefix("Shares must be zero or more") == true)
        if !inlineIssue {
            Section("Summary") {
                if let me, let share = preview?.shares[me], issue == nil || bill.method == .equal {
                    LabeledContent("Your share", value: Money.format(share)).font(.headline)
                }
                if let issue {
                    Text(issue).foregroundStyle(self.issue?.at == .summary ? Theme.error : Theme.warning).id(FormSpot.summary)
                } else if let result = try? bill.calculate() {
                    let dues = result.dues.filter { $0.from == me || $0.to == me }
                    if dues.isEmpty { Text("You have nothing to settle.").foregroundStyle(Theme.muted) }
                    ForEach(dues) { due in
                        LabeledContent(due.from == me ? "You owe \(bill.name(due.to))" : "\(bill.name(due.from)) owes you",
                                       value: Money.format(due.amountSen))
                    }
                }
            }.listRowBackground(Theme.card)
        }
    }

    private func updatePayer() {
        guard let payer else { return }
        for i in bill.people.indices { bill.people[i].paidSen = bill.people[i].id == payer ? bill.totalSen : 0 }
    }

    private func canRemove(_ person: BillPerson) -> Bool {
        !person.isMe && payer != person.id &&
            !bill.payments.contains { $0.from == person.id || $0.to == person.id }
    }

    private func remove(_ p: BillPerson) {
        guard canRemove(p), !bill.charges.contains(where: { $0.people == [p.id] }) else { return }
        bill.people.removeAll { $0.id == p.id }
        for i in bill.lines.indices { bill.lines[i].weights.removeValue(forKey: p.id.uuidString) }
        for i in bill.charges.indices {
            bill.charges[i].people.removeAll { $0 == p.id }
            bill.charges[i].manual.removeValue(forKey: p.id.uuidString)
        }
    }

    private func persist() {
        guard !draftEnded else { return }
        let draft = SplitDraft(bill: bill, original: original, payer: payer)
        if let data = try? JSONEncoder().encode(draft) { repository.defaults.set(data, forKey: draftKey) }
    }

    private func save() {
        do {
            var next = bill
            if let match, original == nil {
                guard let tx = matches.first(where: { $0.id == match }) else { throw RepositoryError.notFound }
                next.linked = true
                next.accountID = tx.accountID
                next.expenseID = tx.id
                next.categoryID = tx.categoryID
                next.take(CategoryPick(tx.categoryID, tx.extra))
            }
            try repository.saveSharedBill(next, replacing: original)
            finish()
            onSaved?()
        } catch { problem = userMessage(for: error) }
    }

    private func endDraft() {
        guard !draftEnded else { return }
        draftEnded = true
        repository.defaults.removeObject(forKey: draftKey)
    }

    private func finish() {
        endDraft()
        dismiss()
    }
}

private struct SplitLineEditor: View {
    @Binding var line: BillLine
    let bill: SharedBill
    @Binding var expanded: Bool
    let remove: () -> Void
    @State private var custom = false

    var body: some View {
        let assigned = line.weights.values.reduce(0, +)
        let names = bill.people.filter { (line.weights[$0.id.uuidString] ?? 0) > 0 }.map { bill.name($0.id) }
        let complete = line.byQuantity ? assigned == line.quantity : assigned > 0
        DisclosureGroup(isExpanded: $expanded) {
            ClearableTextField(title: "Item name", text: $line.name)
            SplitAmount("Unit price", $line.unitSen)
            SplitQuantity("Quantity", value: $line.quantity, minimum: 1)
            Text("Who had this item?")
            ScrollView(.horizontal) {
                HStack {
                    ForEach(bill.people) { p in
                        let key = p.id.uuidString
                        let on = (line.weights[key] ?? 0) > 0
                        Button { line.weights[key] = on ? nil : 1 } label: {
                            Text(bill.name(p.id)).font(Theme.font(.subheadline, weight: .semibold))
                                .foregroundStyle(on ? Theme.onSelected : Theme.text)
                                .padding(.horizontal, 14).frame(minHeight: 44)
                                .choiceBackground(on, in: .capsule, idle: Theme.raised)
                        }.buttonStyle(.press).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }.scrollIndicators(.hidden)
            Button("Share with everyone") {
                line.byQuantity = false
                custom = false
                line.weights = Dictionary(uniqueKeysWithValues: bill.people.map { ($0.id.uuidString, 1) })
            }
            LabeledContent("Item total", value: Money.format(line.amountSen)).font(.headline)
            DisclosureGroup("More options") {
                SplitAmount("Item discount", $line.discountSen)
                Picker("Allocation", selection: Binding(get: {
                    line.byQuantity ? 1 : custom || line.weights.values.contains(where: { $0 > 1 }) ? 2 : 0
                }, set: { mode in
                    line.byQuantity = mode == 1
                    custom = mode == 2
                    if mode == 0 { line.weights = line.weights.mapValues { _ in 1 } }
                })) {
                    Text("Split equally").tag(0)
                    Text("Split by quantity").tag(1)
                    Text("Weighted shares").tag(2)
                }.tint(Theme.muted)
                if line.byQuantity || custom || line.weights.values.contains(where: { $0 > 1 }) {
                    ForEach(bill.people) { p in
                        let key = p.id.uuidString
                        SplitQuantity(bill.name(p.id), value: Binding(get: { line.weights[key] ?? 0 }, set: {
                            line.weights[key] = $0 == 0 ? nil : $0
                        }), minimum: 0)
                    }
                }
            }
            Button("Remove item", role: .destructive, action: remove)
        } label: {
            let owners = names.isEmpty ? "Unassigned" : names.joined(separator: ", ")
            let allocation = line.byQuantity ? "\(assigned) of \(line.quantity) assigned · " + owners : owners
            SplitDisclosureLabel(title: "\(line.name.isEmpty ? "New item" : line.name) ×\(line.quantity)",
                                 value: Money.format(line.amountSen), detail: allocation,
                                 warning: !complete, expanded: expanded)
        }.disclosureGroupStyle(SplitEditorDisclosureStyle())
    }
}

private struct SplitQuantity: View {
    let title: String
    @Binding var value: Int
    let minimum: Int

    init(_ title: String, value: Binding<Int>, minimum: Int) {
        self.title = title
        _value = value
        self.minimum = minimum
    }

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 4) {
                Button { value -= 1 } label: {
                    Image(systemName: "minus").frame(width: 44, height: 44)
                }.disabled(value <= minimum).accessibilityLabel("Decrease \(title)")
                TextField(title, text: Binding(get: { String(value) }, set: { input in
                    let number = Int(input) ?? (input.isEmpty ? minimum : value)
                    if (minimum...Money.maxSen).contains(number) { value = number }
                }))
                .keyboardType(.numberPad).multilineTextAlignment(.center).monospacedDigit()
                .frame(minWidth: 30, maxWidth: 64)
                Button { value += 1 } label: {
                    Image(systemName: "plus").frame(width: 44, height: 44)
                }.disabled(value >= Money.maxSen).accessibilityLabel("Increase \(title)")
            }
            .buttonStyle(.borderless)
            .padding(.horizontal, 2)
            .background(Theme.raised, in: .rect(cornerRadius: 12))
        }
    }
}

private struct SplitEditorDisclosureStyle: DisclosureGroupStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(reduceMotion ? nil : .snappy) { configuration.isExpanded.toggle() }
            } label: {
                configuration.label.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.press)
            .accessibilityValue(configuration.isExpanded ? "Expanded" : "Collapsed")
            if configuration.isExpanded {
                VStack(alignment: .leading, spacing: 12) { configuration.content }
                    .disclosureGroupStyle(.automatic)
            }
        }
    }
}

private struct SplitDisclosureLabel: View {
    let title: String
    let value: String
    var detail: String?
    var warning = false
    let expanded: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title).foregroundStyle(Theme.text).frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 8) {
                    Text(value).font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(Theme.text)
                        .lineLimit(1).minimumScaleFactor(0.75)
                    TrekkGlyph("chevron.down", size: 16)
                        .foregroundStyle(Theme.muted)
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                        .accessibilityHidden(true)
                }.layoutPriority(1)
            }
            if let detail {
                Text(detail).font(Theme.font(.caption)).foregroundStyle(warning ? Theme.warning : Theme.muted)
            }
        }
    }
}

private struct SplitChargeEditor: View {
    @Binding var charge: BillCharge
    let bill: SharedBill
    @Binding var expanded: Bool
    let remove: () -> Void
    @State private var rate: Bool?
    @State private var subtract = false

    var body: some View {
        let type = BillChargeType(rawValue: charge.name) ?? .other
        let useRate = rate ?? (charge.basisPoints != 0)
        let current = useRate ? charge.basisPoints : charge.amountSen
        let negative = current == 0 ? (subtract || type == .discount) : current < 0
        let amount = Binding<Int>(get: { abs(useRate ? charge.basisPoints : charge.amountSen) }, set: { value in
            subtract = negative
            rate = useRate
            if useRate { charge.basisPoints = negative ? -value : value }
            else { charge.amountSen = negative ? -value : value }
        })
        DisclosureGroup(isExpanded: $expanded) {
            Picker("Type", selection: Binding(get: { type }, set: { next in
                guard next != type else { return }
                charge.name = next.rawValue
                changeDirection(next == .discount || next.allowsEitherDirection && negative)
            })) {
                ForEach(BillChargeType.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.tint(Theme.muted)
            if type == .other {
                ClearableTextField(title: "Adjustment name", text: Binding(get: { charge.name }, set: { name in
                    charge.name = name
                    if let known = BillChargeType(rawValue: name), !known.allowsEitherDirection {
                        changeDirection(known == .discount)
                    }
                }))
            }
            if type.allowsEitherDirection {
                Picker("Effect", selection: Binding(get: { negative }, set: { changeDirection($0) })) {
                    Text("Add").tag(false)
                    Text("Subtract").tag(true)
                }.tint(Theme.muted)
            }
            Picker("Amount type", selection: Binding(get: { useRate }, set: { on in
                guard on != useRate else { return }
                rate = on
                charge.amountSen = 0
                charge.basisPoints = 0
                subtract = negative
            })) {
                Text("Fixed amount").tag(false)
                Text("Percentage").tag(true)
            }.tint(Theme.muted)
            SplitAmount(useRate ? "Rate" : "Amount", amount, rate: useRate).id(useRate)
            if useRate {
                Text("Based on eligible item costs after earlier discounts.").font(Theme.font(.caption)).foregroundStyle(Theme.muted)
            }
            DisclosureGroup("More options") {
                Toggle("Already included in prices", isOn: $charge.included)
                if !charge.included && bill.method == .items {
                    Picker("Distribution", selection: Binding(get: { !charge.manual.isEmpty ? 2 : charge.equal ? 1 : 0 }, set: { mode in
                        charge.equal = mode == 1
                        if mode == 2 { charge.people = [] }
                        charge.manual = mode == 2 ? Dictionary(uniqueKeysWithValues: bill.people.map { ($0.id.uuidString, 0) }) : [:]
                    })) {
                        Text("Based on each person’s spending").tag(0)
                        Text("Split equally").tag(1)
                        Text("Enter amounts").tag(2)
                    }.tint(Theme.muted)
                    if !charge.manual.isEmpty {
                        ForEach(bill.people) { p in
                            SplitAmount(bill.name(p.id), Binding(get: { charge.manual[p.id.uuidString] ?? 0 }, set: { charge.manual[p.id.uuidString] = $0 }))
                        }
                    } else {
                        choices("People", bill.people.map { ($0.id, bill.name($0.id)) }, $charge.people)
                    }
                    choices("Eligible items", bill.lines.map { ($0.id, $0.name + " · " + Money.format($0.amountSen)) }, $charge.lines)
                }
            }
            Button("Remove adjustment", role: .destructive, action: remove)
        } label: {
            let value = useRate ? Money.plain(charge.basisPoints) + "%" : Money.format(charge.amountSen)
            SplitDisclosureLabel(title: charge.name.isEmpty ? "Adjustment" : charge.name, value: value,
                                 detail: charge.included ? "Included in prices" : nil, expanded: expanded)
        }.disclosureGroupStyle(SplitEditorDisclosureStyle())
    }

    private func changeDirection(_ negative: Bool) {
        subtract = negative
        charge.amountSen = negative ? -abs(charge.amountSen) : abs(charge.amountSen)
        charge.basisPoints = negative ? -abs(charge.basisPoints) : abs(charge.basisPoints)
    }

    private func choices(_ title: String, _ options: [(UUID, String)], _ ids: Binding<[UUID]>) -> some View {
        DisclosureGroup("\(title) · \(ids.wrappedValue.isEmpty ? "All" : String(ids.wrappedValue.count))") {
            ForEach(options, id: \.0) { id, name in
                Toggle(name, isOn: Binding(get: { ids.wrappedValue.contains(id) }, set: { on in
                    if on { ids.wrappedValue.append(id) } else { ids.wrappedValue.removeAll { $0 == id } }
                }))
            }
        }
    }
}
