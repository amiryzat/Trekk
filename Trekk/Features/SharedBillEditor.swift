import SwiftData
import SwiftUI

/// Keep the text while typing, including a trailing decimal point. Invalid input blocks reconciliation.
struct SplitAmount: View {
    let label: String
    @Binding var value: Int
    var rate: Bool
    var signed: Bool
    @State private var text: String
    @FocusState private var focused: Bool

    init(_ label: String, _ value: Binding<Int>, rate: Bool = false, signed: Bool = false) {
        self.label = label
        _value = value
        self.rate = rate
        self.signed = signed
        _text = State(initialValue: moneyText(value.wrappedValue))
    }

    var body: some View {
        LabeledContent(label) {
            HStack(spacing: 5) {
                if !rate { Text("RM").foregroundStyle(Theme.apricot) }
                TextField(label, text: $text, prompt: Text("0.00").foregroundStyle(Theme.muted))
                    .multilineTextAlignment(.trailing).keyboardType(signed ? .numbersAndPunctuation : .decimalPad)
                    .focused($focused)
                    .foregroundStyle(abs(value) > Money.maxSen ? Theme.error : Theme.text)
                    .onChange(of: text) { _, input in
                        let filtered = Money.limitDecimals(input)
                        if filtered != input { text = filtered; return }
                        let number = filtered.hasSuffix(".") ? filtered + "0" : filtered
                        if number.isEmpty { value = 0 }
                        else if case .success(let sen) = Money.parseBalance(number), signed || sen >= 0 { value = sen }
                        else { value = Money.maxSen + 1 }
                    }
                    .onChange(of: value) { if !focused { text = moneyText(value) } }
                    .accessibilityLabel(rate ? "\(label) percent" : "\(label) in ringgit")
                if rate { Text("%") }
            }.frame(minWidth: 95, maxWidth: 165)
        }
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
    @State private var problem: String?
    @State private var discard = false
    @State private var confirm = false
    @State private var saved = false
    @State private var addingAccount = false
    @State private var restore: SplitDraft?
    @State private var match: UUID?
    @State private var removing: BillPerson?
    @State private var expanded: Set<UUID> = []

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
    private var changed: Bool { bill != initial || match != nil || (!initial.lines.isEmpty && original == nil && !initial.linked) }
    private var validation: String? {
        do { _ = try bill.calculate() } catch { return userMessage(for: error) }
        if (bill.me?.paidSen ?? 0) > 0 && bill.accountID == nil && match == nil { return "Choose the account you paid from." }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                details
                participants
                payment
                if bill.method == .items || !bill.lines.isEmpty || !bill.charges.isEmpty { items }
                summary
            }
            .themedForm().tint(Theme.amber)
            .navigationTitle(original == nil ? "New Split" : "Edit split").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { if changed { discard = true } else { dismiss() } } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if original != nil || (!matches.isEmpty && match == nil) { confirm = true } else { save() }
                    }.disabled(validation != nil)
                }
            }
            .interactiveDismissDisabled(changed)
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
            .confirmationDialog("Discard changes?", isPresented: $discard, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { finish() }
                Button("Keep draft") { persist(); dismiss() }
            }
            .confirmationDialog("Remove this person and their assignments?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                                titleVisibility: .visible, presenting: removing) { p in
                Button("Remove \(p.name)", role: .destructive) { remove(p) }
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
    }

    private var details: some View {
        Section {
            ClearableTextField(title: "Bill title", text: $bill.title)
            ClearableTextField(title: "Merchant", text: $bill.merchant)
            SplitAmount("Total", $bill.totalSen)
            DatePicker("Date", selection: $bill.date).environment(\.timeZone, Ledger.timeZone)
            if !bill.linked && match == nil { CategoryPicker(categories: categories.map(\.value), selection: .pick($bill.categoryID, $bill)) }
            if !initial.receipt.isEmpty || !bill.receipt.isEmpty { ClearableTextField(title: "Receipt details", text: $bill.receipt, axis: .vertical) }
            Picker("Split", selection: $bill.method) {
                ForEach(BillMethod.allCases, id: \.self) { Text($0.title).tag($0) }
            }.tint(Theme.muted)
        }.listRowBackground(Theme.card)
    }

    private var recent: [BillPerson] {
        var seen = Set(bill.people.map(\.id))
        let history = records.values(SharedBill.self).sorted { $0.date > $1.date }.flatMap(\.people)
        let previous = history.filter { !$0.isMe && seen.insert($0.id).inserted }
        let debts = records.values(Debt.self).map { BillPerson(id: $0.id, name: $0.person) }.filter { seen.insert($0.id).inserted }
        return previous.filter(\.favourite) + previous.filter { !$0.favourite } + debts
    }

    private var participants: some View {
        Section("People") {
            ForEach($bill.people) { $person in
                VStack(alignment: .leading) {
                    HStack {
                        ClearableTextField(title: person.isMe ? "Me" : "Name", text: $person.name)
                        if !person.isMe {
                            Button(person.favourite ? "Unfavourite" : "Favourite", systemImage: person.favourite ? "star.fill" : "star") {
                                person.favourite.toggle()
                            }.labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44)
                            Button("Remove", systemImage: "minus.circle") { removing = person }
                                .labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44)
                                .disabled(bill.payments.contains { $0.from == person.id || $0.to == person.id })
                        }
                    }.buttonStyle(.press).foregroundStyle(Theme.apricot)
                    if bill.method == .uneven { SplitAmount("Share", $person.amountSen) }
                    if bill.method == .percentage { SplitAmount("Share", $person.basisPoints, rate: true) }
                }
            }
            Button("Add person", systemImage: "person.badge.plus") { bill.people.append(BillPerson()) }
            if !recent.isEmpty {
                Menu("Recent & favourites", systemImage: "person.2") {
                    ForEach(recent) { person in
                        Button(person.name, systemImage: person.favourite ? "star.fill" : "person") {
                            bill.people.append(BillPerson(id: person.id, name: person.name, favourite: person.favourite))
                        }
                    }
                }
            }
            if bill.method == .percentage { assigned(bill.people.map(\.basisPoints).reduce(0, +), of: 10000, rate: true) }
            if bill.method == .uneven { assigned(bill.people.map(\.amountSen).reduce(0, +), of: bill.totalSen) }
        }.listRowBackground(Theme.card)
    }

    @ViewBuilder private var payment: some View {
        Section {
            Picker("Paid by", selection: $payer) {
                ForEach(bill.people) { p in Text(bill.name(p.id)).tag(Optional(p.id)) }
                Text("Multiple people").tag(UUID?.none)
            }.tint(Theme.muted)
            if payer == nil {
                ForEach($bill.people) { $p in SplitAmount(bill.name(p.id), $p.paidSen) }
                assigned(bill.people.map(\.paidSen).reduce(0, +), of: bill.totalSen)
            }
            if bill.linked {
                Label("Linked to the original expense", systemImage: "link")
            } else if (bill.me?.paidSen ?? 0) > 0 && match == nil {
                AccountPicker(accounts: accounts, selection: $bill.accountID)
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
                    bill.lines.removeAll { $0.id == lineID }
                    for i in bill.charges.indices { bill.charges[i].lines.removeAll { $0 == lineID } }
                }
            }
            Button("Add item", systemImage: "plus") {
                let line = BillLine()
                expanded.insert(line.id)
                bill.lines.append(line)
            }
        }.listRowBackground(Theme.card)
        Section("Discounts & charges") {
            ForEach($bill.charges) { $charge in
                SplitChargeEditor(charge: $charge, bill: bill, expanded: binding(charge.id)) {
                    bill.charges.removeAll { $0.id == charge.id }
                }
            }.onMove { bill.charges.move(fromOffsets: $0, toOffset: $1) }
            Menu("Add adjustment", systemImage: "plus") {
                ForEach(["Discount", "Service charge", "SST", "Tax", "Delivery", "Packaging", "Tip", "Rounding", "Other"], id: \.self) { name in
                    Button(name) {
                        let charge = BillCharge(name: name)
                        expanded.insert(charge.id)
                        bill.charges.append(charge)
                    }
                }
            }
            LabeledContent("Items with charges", value: Money.format(bill.linesSen))
            if bill.linesSen > 0 && bill.linesSen != bill.totalSen {
                Button("Use \(Money.format(bill.linesSen)) as total") { bill.totalSen = bill.linesSen }
            }
        }.listRowBackground(Theme.card)
    }

    private func binding(_ id: UUID) -> Binding<Bool> {
        Binding(get: { expanded.contains(id) }, set: { if $0 { expanded.insert(id) } else { expanded.remove(id) } })
    }

    private func assigned(_ value: Int, of total: Int, rate: Bool = false) -> some View {
        func format(_ n: Int) -> String { rate ? Money.plain(n) + "%" : Money.format(n) }
        let label = value == total ? "Fully assigned" : format(abs(total - value)) + (value > total ? " excess" : " remaining")
        return Text("\(format(value)) assigned · \(label)").font(Theme.font(.subheadline)).foregroundStyle(value == total ? Theme.income : Theme.warning)
    }

    private var summary: some View {
        Section("Each share") {
            if let result = try? bill.calculate(partial: true) {
                ForEach(bill.people) { person in
                    LabeledContent(bill.name(person.id), value: Money.format(result.shares[person.id] ?? 0))
                }
            }
            if let validation { Text(validation).foregroundStyle(Theme.warning) }
            else { Text(bill.duesText).foregroundStyle(Theme.apricot) }
        }.listRowBackground(Theme.card)
    }

    private func updatePayer() {
        guard let payer else { return }
        for i in bill.people.indices { bill.people[i].paidSen = bill.people[i].id == payer ? bill.totalSen : 0 }
    }

    private func remove(_ p: BillPerson) {
        bill.people.removeAll { $0.id == p.id }
        if payer == p.id { payer = bill.me?.id }
        for i in bill.lines.indices { bill.lines[i].weights.removeValue(forKey: p.id.uuidString) }
        for i in bill.charges.indices {
            bill.charges[i].people.removeAll { $0 == p.id }
            bill.charges[i].manual.removeValue(forKey: p.id.uuidString)
        }
    }

    private func persist() {
        guard !saved else { return }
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

    private func finish() {
        saved = true
        repository.defaults.removeObject(forKey: draftKey)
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
            Stepper("Quantity · \(line.quantity)", value: $line.quantity, in: 1...Money.maxSen)
            SplitAmount("Item discount", $line.discountSen)
            if bill.method == .items {
                SegmentedSelector("Assign", selection: Binding(get: {
                    line.byQuantity ? 1 : custom || line.weights.values.contains(where: { $0 > 1 }) ? 2 : 0
                }, set: { mode in
                    line.byQuantity = mode == 1
                    custom = mode == 2
                    if mode == 0 { line.weights = line.weights.mapValues { _ in 1 } }
                }), options: [0, 1, 2]) { ["Share", "Quantities", "Weights"][$0] }
                if line.byQuantity || custom || line.weights.values.contains(where: { $0 > 1 }) {
                    ForEach(bill.people) { p in
                        let key = p.id.uuidString
                        let count = Binding(get: { line.weights[key] ?? 0 }, set: { line.weights[key] = $0 == 0 ? nil : $0 })
                        Stepper("\(bill.name(p.id)) · \(count.wrappedValue)", value: count, in: 0...Money.maxSen)
                    }
                } else {
                    ScrollView(.horizontal) {
                        HStack {
                            ForEach(bill.people) { p in
                                let key = p.id.uuidString
                                let on = line.weights[key] != nil
                                Button { line.weights[key] = on ? nil : 1 } label: {
                                    Text(bill.name(p.id)).font(Theme.font(.subheadline, weight: .semibold))
                                        .foregroundStyle(on ? Theme.onSelected : Theme.text)
                                        .padding(.horizontal, 14).frame(minHeight: 44)
                                        .background(on ? Theme.selected : Theme.raised, in: .capsule)
                                }.buttonStyle(.press).accessibilityAddTraits(on ? .isSelected : [])
                            }
                        }
                    }.scrollIndicators(.hidden)
                }
                Button("Share with everyone") {
                    line.byQuantity = false
                    custom = false
                    line.weights = Dictionary(uniqueKeysWithValues: bill.people.map { ($0.id.uuidString, 1) })
                }
            }
            Button("Remove item", role: .destructive, action: remove)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                LabeledContent("\(line.name.isEmpty ? "New item" : line.name) ×\(line.quantity)", value: Money.format(line.amountSen))
                if bill.method == .items {
                    let info = line.byQuantity ? "\(assigned) of \(line.quantity) assigned · " : ""
                    Text(info + (names.isEmpty ? "Unassigned" : names.joined(separator: ", ")))
                        .font(Theme.font(.caption)).foregroundStyle(complete ? Theme.muted : Theme.warning)
                }
            }
        }
    }
}

private struct SplitChargeEditor: View {
    @Binding var charge: BillCharge
    let bill: SharedBill
    @Binding var expanded: Bool
    let remove: () -> Void
    @State private var rate = false
    @State private var subtract = false

    var body: some View {
        let useRate = rate || charge.basisPoints != 0
        let negative = subtract || charge.amountSen < 0 || charge.basisPoints < 0 || charge.name == "Discount"
        let amount = Binding<Int>(get: { abs(useRate ? charge.basisPoints : charge.amountSen) }, set: { value in
            if useRate { charge.basisPoints = negative ? -value : value }
            else { charge.amountSen = negative ? -value : value }
        })
        DisclosureGroup(isExpanded: $expanded) {
            ClearableTextField(title: "Name", text: $charge.name)
            if charge.name != "Discount" {
                Toggle("Subtract", isOn: Binding(get: { negative }, set: { on in
                    subtract = on
                    charge.amountSen = on ? -abs(charge.amountSen) : abs(charge.amountSen)
                    charge.basisPoints = on ? -abs(charge.basisPoints) : abs(charge.basisPoints)
                }))
            }
            Toggle("Percentage", isOn: Binding(get: { useRate }, set: { on in
                rate = on
                charge.amountSen = 0
                charge.basisPoints = 0
                subtract = negative
            }))
            SplitAmount(useRate ? "Rate" : "Amount", amount, rate: useRate).id(useRate)
            Toggle("Included in prices", isOn: $charge.included)
            if !charge.included && bill.method == .items {
                Picker("Distribution", selection: Binding(get: { !charge.manual.isEmpty ? 2 : charge.equal ? 1 : 0 }, set: { mode in
                    charge.equal = mode == 1
                    if mode == 2 { charge.people = [] }
                    charge.manual = mode == 2 ? Dictionary(uniqueKeysWithValues: bill.people.map { ($0.id.uuidString, 0) }) : [:]
                })) {
                    Text("Proportional").tag(0)
                    Text("Equal").tag(1)
                    Text("Manual").tag(2)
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
            Button("Remove adjustment", role: .destructive, action: remove)
        } label: {
            let value = useRate ? Money.plain(charge.basisPoints) + "%" : Money.format(charge.amountSen)
            LabeledContent(charge.name, value: value + (charge.included ? " included" : ""))
        }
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
