import SwiftData
import SwiftUI

/// Names to tap, those chosen first. More than one only with `many`.
private struct PeopleField: View {
    let known: [String]
    @Binding var chosen: [String]
    /// Typed, and not among the chips yet. It counts all the same.
    @Binding var typed: String
    var many = false
    @Binding var issue: FormIssue?

    private func same(_ a: String, _ b: String) -> Bool { DebtLedger.key(a) == DebtLedger.key(b) }

    var body: some View {
        let typed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        let chosen = many ? self.chosen : typed.isEmpty ? Array(self.chosen.prefix(1)) : []
        let others = known.filter { name in !chosen.contains { same($0, name) } && (typed.isEmpty || DebtLedger.key(name).contains(DebtLedger.key(typed))) }
        VStack(alignment: .leading, spacing: 10) {
            ClearableTextField(title: many && !chosen.isEmpty ? "Add someone" : "Name", text: $typed)
                .submitLabel(.done)
                .onSubmit { if !typed.isEmpty { add(typed) } }
            if !chosen.isEmpty || !others.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(chosen + others.prefix(12), id: \.self) { name in
                            let on = chosen.contains(name)
                            Button { if !on { add(name) } else if many { self.chosen.removeAll { $0 == name } } else { self.chosen = [] } } label: {
                                Text(name).font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(on ? Theme.onSelected : Theme.text)
                                    .lineLimit(1).padding(.horizontal, 14).frame(minHeight: 40)
                                    .choiceBackground(on, in: .capsule, idle: Theme.raised)
                            }
                            .buttonStyle(.press)
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 2)
                }
                .scrollClipDisabled()
            }
        }
        .formField(.person, $issue, self.chosen + [typed])
    }

    private func add(_ name: String) {
        let known = known.first { same($0, name) } ?? name
        if !many { chosen = [known] } else if !chosen.contains(where: { same($0, known) }) { chosen.append(known) }
        typed = ""
    }

    /// Where only one fits, a typed name takes the place of the chosen one.
    static func names(_ chosen: [String], _ typed: String, many: Bool = false) -> [String] {
        let typed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if !many { return typed.isEmpty ? Array(chosen.prefix(1)) : [typed] }
        return chosen + (typed.isEmpty || chosen.contains { DebtLedger.key($0) == DebtLedger.key(typed) } ? [] : [typed])
    }
}

/// The transaction that is already there for it: likely ones to tap, or any other. Without one a new record is made.
private struct RecordSection: View {
    let rows: [Transaction]
    let matches: [Transaction]
    let accounts: [Account]
    @Binding var selection: UUID?
    let choose: () -> Void

    var body: some View {
        let chosen = rows.filter { $0.id == selection }
        Section {
            BillMatchPicker(rows: chosen.isEmpty ? Array(matches.prefix(3)) : chosen, accounts: accounts, selection: $selection)
            if chosen.isEmpty, !rows.isEmpty {
                Button(action: choose) {
                    HStack {
                        Text("Choose from Transactions").foregroundStyle(Theme.text)
                        Spacer()
                        TrekkGlyph("chevron.right").font(Theme.font(.footnote, weight: .semibold)).foregroundStyle(Theme.muted)
                    }
                    .contentShape(.rect)
                }
            }
        } header: {
            if chosen.isEmpty, !matches.isEmpty { Text("Already recorded?").foregroundStyle(Theme.muted) }
        }
        .listRowBackground(Theme.card)
    }
}

private func freeRows(_ payments: [Transaction], _ type: TransactionType) -> [Transaction] { payments.filter { $0.availableForSplit && $0.type == type } }

/// Something that makes one owe the other: paid for them, paid by them, or a loan.
struct PaybackForm: View {
    enum Kind: String, Codable, CaseIterable { case paid = "I paid", they = "They paid", loan = "Loan" }
    enum Share: String, Codable, CaseIterable { case all = "All theirs", equal = "Split equally", amounts = "Amounts" }

    let repository: Repository
    let ledger: PaybackLedger
    let debt: Debt?
    /// The transaction this was opened from.
    let given: Transaction?
    var onSaved: (() -> Void)?

    @State private var draft: FormDraft?
    @Environment(\.dismiss) private var dismiss
    @Payments private var payments
    @Query(sort: \AccountModel.name) private var accountModels: [AccountModel]
    @Query(sort: \CategoryModel.name) private var categoryModels: [CategoryModel]
    @Kept private var kind: Kind
    @Kept private var direction: Debt.Direction
    @Kept private var amountText: String
    @Kept private var people: [String]
    @Kept private var typed: String
    @Kept private var share: Share
    /// By name.
    @Kept private var amounts: [String: String]
    @Kept private var what: String
    @Kept private var date: Date
    @Kept private var pick: CategoryPick
    @Kept private var picked: Bool
    @Kept private var accountID: UUID?
    @Kept private var hasDue: Bool
    @Kept private var due: Date
    @Kept private var rowID: UUID?
    @State private var choosing = false
    @State private var issue: FormIssue?

    init(repository: Repository, ledger: PaybackLedger, person: String? = nil, debt: Debt? = nil, start: PaybackLedger.Entry? = nil,
         row: Transaction? = nil, onSaved: (() -> Void)? = nil) {
        (self.repository, self.ledger, self.debt, given, self.onSaved) = (repository, ledger, debt, row, onSaved)
        let draft = row == nil ? FormDraft("payback", debt?.id.uuidString ?? "new" + (person ?? ""), of: debt, in: repository.defaults) : nil
        _draft = State(initialValue: draft)
        _kind = Kept(debt == nil ? .paid : .loan, "kind", draft)
        _direction = Kept(debt?.direction ?? .lent, "direction", draft)
        _amountText = Kept(moneyText(start?.amountSen ?? debt?.amountSen ?? row?.amountSen), "amountText", draft)
        _people = Kept([debt?.person ?? person].compactMap { $0 }, "people", draft)
        _typed = Kept("", "typed", draft)
        _share = Kept(.all, "share", draft)
        _amounts = Kept([:], "amounts", draft)
        _what = Kept(debt?.note ?? row?.note ?? "", "what", draft)
        _date = Kept(start?.date ?? debt?.date ?? row?.occurredAt ?? .now, "date", draft)
        _pick = Kept(CategoryPick(), "pick", draft)
        _picked = Kept(false, "picked", draft)
        _accountID = Kept(start?.transaction?.accountID, "accountID", draft)
        _hasDue = Kept(debt?.dueDate != nil, "hasDue", draft)
        _due = Kept(debt?.dueDate ?? Ledger.calendar.date(byAdding: .month, value: 1, to: .now) ?? .now, "due", draft)
        _rowID = Kept(row?.id ?? (start?.transaction?.extra.linkedPerson == true ? start?.transaction?.id : nil), "rowID", draft)
    }

    /// Only the accountless share is recorded when a friend paid, so there is nothing to choose.
    private var type: TransactionType? { kind == .paid ? .expense : kind == .loan ? direction.start : nil }
    private var row: Transaction? { type == nil ? nil : payments.first { $0.id == rowID } }
    private var sen: Int { row?.amountSen ?? (try? Money.parse(amountText).get()) ?? 0 }
    /// As they are written in Paybacks, or an amount typed for them is lost once their chip is there.
    private var names: [String] {
        PeopleField.names(people, typed, many: kind == .paid).map { one in ledger.people.first { DebtLedger.key($0.name) == DebtLedger.key(one) }?.name ?? one }
    }
    /// Its transaction is the bank's, so only the rest of the loan can change.
    private var isFixed: Bool { given != nil || (debt != nil && row?.extra.linkedPerson == true) }

    /// What each of them owes, and the user's own part last. Nil while the amounts don't fit.
    private var parts: [Int]? {
        guard !names.isEmpty else { return nil }
        switch share {
        case .all: return BillSplit.allocate(sen, names.map { _ in 1 }) + [0]
        case .equal:
            let parts = BillSplit.allocate(sen, (names + [""]).map { _ in 1 })  // the user first, as in SharedBill
            return Array(parts.dropFirst()) + [parts[0]]
        case .amounts:
            var typed: [Int] = []
            for name in names {
                let text = amounts[name] ?? ""
                guard let one = text.isEmpty ? 0 : try? Money.parseBalance(text).get(), one >= 0 else { return nil }
                typed.append(one)
            }
            let mine = sen - typed.reduce(0, +)
            return mine < 0 ? nil : typed + [mine]
        }
    }

    var body: some View {
        let accounts = moneyAccounts(accountModels), free = type.map { freeRows(payments, $0) } ?? []
        NavigationStack {
            Form(issue: $issue) {
                if debt == nil, given == nil { KindSelector("Kind", selection: $kind, options: Kind.allCases, title: \.rawValue) }
                Section {
                    HeroAmount(title: kind == .they ? "YOUR SHARE" : "AMOUNT") {
                        if let row { Text(Money.format(row.amountSen ?? 0)).font(Theme.font(.largeTitle, weight: .bold)).foregroundStyle(Theme.text) }
                        else { MoneyField(text: $amountText, large: true, slides: true).fixedSize() }
                    }
                    .formField(.amount, $issue, amountText, centered: true)
                }
                .listRowBackground(Color.clear)
                if kind == .loan, debt == nil || !isFixed {
                    KindSelector("Direction", selection: $direction, options: [.lent, .borrowed]) { $0 == .lent ? "I lent" : "I borrowed" }
                }
                Section(kind == .paid ? "Paid for" : kind == .they ? "Paid by" : direction == .lent ? "Who owes you" : "Who you owe") {
                    PeopleField(known: ledger.people.map(\.name), chosen: $people, typed: $typed, many: kind == .paid, issue: $issue)
                }
                .listRowBackground(Theme.card)
                if kind == .paid { shares }
                Section {
                    ClearableTextField(title: kind == .loan ? "Note (optional)" : "What for (optional)", text: $what)
                    if kind != .loan, row == nil { CategoryPicker(categories: categoryModels.map(\.value), selection: categoryChoice) }
                    if row == nil { DatePicker("Date", selection: $date) }
                    if kind == .loan {
                        Toggle("Due date", isOn: $hasDue)
                        if hasDue { DatePicker("Due", selection: $due, displayedComponents: .date) }
                    }
                    if row == nil, kind != .they {
                        AccountPicker(title: type == .income ? "Received in" : "Paid from", accounts: accounts, selection: $accountID, none: kind == .loan ? "No account" : nil)
                            .formField(.account, $issue, accountID)
                    }
                }
                .environment(\.calendar, Ledger.calendar)
                .environment(\.timeZone, Ledger.timeZone)
                .listRowBackground(Theme.card)
                if let type, !isFixed {
                    RecordSection(rows: free, matches: Transaction.billMatches(free, type: type, sen: sen, date: date, account: accountID, merchant: what),
                                  accounts: accounts, selection: $rowID) { choosing = true }
                }
            }
            .themedForm()
            .tint(Theme.amber)
            .onChange(of: what) { if !picked { pick = (try? repository.suggestedCategory(for: nil, note: what, type: .expense)) ?? CategoryPick() } }
            .onChange(of: type) { if !isFixed { rowID = nil } }
            .navigationTitle(debt != nil ? "Edit loan" : given != nil ? "Paid for someone" : "New payback")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $choosing) {
                SpendingPicker(title: "Choose a transaction", rows: free, isOn: { $0.id == rowID }) { rowID = $0.id; choosing = false }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss.discarding(draft) } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
            }
        }
        .ends(draft)
    }

    private var categoryChoice: Binding<CategoryPick> { Binding(get: { pick }, set: { pick = $0; picked = true }) }

    @ViewBuilder private var shares: some View {
        KindSelector("Shares", selection: $share, options: Share.allCases, title: \.rawValue)
        if !names.isEmpty {
            Section {
                ForEach(Array(names.enumerated()), id: \.element) { i, name in
                    if share == .amounts {
                        LabeledContent(name) { MoneyField(text: Binding(get: { amounts[name] ?? "" }, set: { amounts[name] = $0 }), showsClear: false, compact: true, label: name) }
                    } else {
                        LabeledContent(name, value: Money.format(parts?[i] ?? 0))
                    }
                }
                LabeledContent("You", value: parts.map { Money.format($0.last ?? 0) } ?? "—")
                    .formField(.shares, $issue, amounts)
            }
            .listRowBackground(Theme.card)
        }
    }

    private func save() {
        if row == nil, case .failure(let error) = Money.parse(amountText) { return issue = FormIssue(.amount, message(for: error)) }
        guard let first = names.first else { return issue = FormIssue(.person, "Choose or type a name.") }
        do {
            if kind == .loan {
                var saved = debt ?? Debt(person: "", direction: direction, amountSen: sen, date: date)
                (saved.person, saved.direction, saved.amountSen, saved.date, saved.note) = (first, direction, sen, date, what)
                saved.dueDate = hasDue ? Ledger.calendar.startOfDay(for: due) : nil
                try repository.saveDebt(saved, accountID: accountID, transactionID: isFixed && debt != nil ? nil : row?.id)
            } else {
                var bill = SharedBill.start(row: row)
                let title = what.trimmingCharacters(in: .whitespacesAndNewlines)
                bill.title = title.isEmpty ? row.map { $0.note ?? $0.merchant ?? "" } ?? "Paid \(kind == .paid ? "for" : "by") \(names.joined(separator: ", "))" : title
                bill.totalSen = sen
                bill.lines = []; bill.charges = []
                if kind == .paid {
                    guard let parts, parts.dropLast().contains(where: { $0 > 0 }) else {
                        return issue = FormIssue(.shares, parts == nil ? "The amounts are more than the total." : "Enter what each of them owes.")
                    }
                    if row == nil, accountID == nil { return issue = FormIssue(.account, "Choose the account you paid from.") }
                    bill.method = share == .equal ? .equal : .uneven
                    bill.people[0].paidSen = sen
                    bill.people[0].amountSen = parts.last ?? 0
                    bill.people += zip(names, parts).map { BillPerson(name: $0, amountSen: $1) }
                } else {
                    bill.method = .uneven
                    bill.people[0].paidSen = 0
                    bill.people[0].amountSen = sen
                    bill.people.append(BillPerson(name: first, paidSen: sen))
                }
                if row == nil {
                    bill.date = date
                    bill.accountID = kind == .paid ? accountID : nil
                    bill.categoryID = pick.categoryID
                    bill.take(pick)
                }
                try repository.saveSharedBill(bill)
            }
            draft?.clear()
            if let onSaved { onSaved() }
            dismiss()
        } catch { issue = FormIssue(error, .person, .amount, .account) }
    }
}

/// Money that settles what is open, or a part of it.
struct RepayForm: View {
    let repository: Repository
    let ledger: PaybackLedger
    let person: PaybackLedger.Person?
    /// Only this loan is paid back. Without it, whatever is open is.
    let debt: Debt?
    let given: Transaction?
    var onSaved: (() -> Void)?

    @State private var draft: FormDraft?
    @Environment(\.dismiss) private var dismiss
    @Payments private var payments
    @Query(sort: \AccountModel.name) private var accountModels: [AccountModel]
    @Kept private var incoming: Bool
    @Kept private var amountText: String
    @Kept private var people: [String]
    @Kept private var typed: String
    @Kept private var date: Date
    @Kept private var accountID: UUID?
    @Kept private var rowID: UUID?
    @State private var choosing = false
    @State private var issue: FormIssue?

    init(repository: Repository, ledger: PaybackLedger, person: PaybackLedger.Person?, debt: Debt? = nil, row: Transaction? = nil, onSaved: (() -> Void)? = nil) {
        (self.repository, self.ledger, self.person, self.debt, given, self.onSaved) = (repository, ledger, person, debt, row, onSaved)
        let open = debt.map(ledger.leftSen) ?? abs(person?.netSen ?? 0)
        let draft = row == nil ? FormDraft("repay", (debt?.id ?? person?.id)?.uuidString, of: [open], in: repository.defaults) : nil
        _draft = State(initialValue: draft)
        _incoming = Kept(row.map { $0.type == .income } ?? debt.map { $0.direction == .lent } ?? ((person?.netSen ?? 0) >= 0), "incoming", draft)
        _amountText = Kept(open > 0 ? moneyText(open) : "", "amountText", draft)
        // The bank often writes their whole name.
        let bank = " \(DebtLedger.key(row?.detectedName ?? "")) "
        let known = ledger.open.first { bank.contains(" \(DebtLedger.key($0.name)) ") }?.name
        _people = Kept([person?.name ?? known].compactMap { $0 }, "people", draft)
        _typed = Kept("", "typed", draft)
        _date = Kept(.now, "date", draft)
        _accountID = Kept(nil, "accountID", draft)
        _rowID = Kept(row?.id, "rowID", draft)
    }

    private var row: Transaction? { payments.first { $0.id == rowID } }
    private var sen: Int { row?.amountSen ?? (try? Money.parse(amountText).get()) ?? 0 }
    private var names: [String] { PeopleField.names(people, typed) }

    var body: some View {
        let accounts = moneyAccounts(accountModels), type: TransactionType = incoming ? .income : .expense, free = freeRows(payments, type)
        NavigationStack {
            Form(issue: $issue) {
                if debt == nil, given == nil {
                    KindSelector("Direction", selection: $incoming, options: [true, false]) { $0 ? "They paid me" : "I paid them" }
                }
                Section {
                    HeroAmount(title: "AMOUNT") {
                        if let row { Text(Money.format(row.amountSen ?? 0)).font(Theme.font(.largeTitle, weight: .bold)).foregroundStyle(Theme.text) }
                        else { MoneyField(text: $amountText, large: true, slides: true).fixedSize() }
                        if let after { Text(after).font(Theme.font(.caption)).foregroundStyle(Theme.muted) }
                    }
                    .formField(.amount, $issue, amountText, centered: true)
                }
                .listRowBackground(Color.clear)
                if person == nil {
                    Section(incoming ? "Who paid you back" : "Who you paid back") {
                        PeopleField(known: byAmount, chosen: $people, typed: $typed, issue: $issue)
                    }
                    .listRowBackground(Theme.card)
                }
                if row == nil {
                    Section {
                        DatePicker("Date", selection: $date)
                            .environment(\.calendar, Ledger.calendar)
                            .environment(\.timeZone, Ledger.timeZone)
                        AccountPicker(title: incoming ? "Received in" : "Paid from", accounts: accounts, selection: $accountID, none: "No account")
                    }
                    .listRowBackground(Theme.card)
                }
                if given == nil {
                    RecordSection(rows: free, matches: Transaction.billMatches(free, type: type, sen: sen, date: date, account: accountID, merchant: names.first ?? ""),
                                  accounts: accounts, selection: $rowID) { choosing = true }
                }
            }
            .themedForm()
            .tint(Theme.amber)
            .onChange(of: incoming) { if given == nil { rowID = nil } }
            .navigationTitle("Paid back")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $choosing) {
                SpendingPicker(title: "Choose a transaction", rows: free, isOn: { $0.id == rowID }) { rowID = $0.id; choosing = false }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss.discarding(draft) } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
            }
        }
        .ends(draft)
    }

    /// Who owes exactly this first.
    private var byAmount: [String] {
        let wanted = incoming ? sen : -sen
        return (ledger.people.filter { $0.netSen == wanted && sen > 0 } + ledger.people.filter { $0.netSen != wanted || sen == 0 }).map(\.name)
    }

    /// What is open afterwards, when it isn't simply settled.
    private var after: String? {
        guard sen > 0, let name = names.first, let person = person ?? ledger.people.first(where: { DebtLedger.key($0.name) == DebtLedger.key(name) }) else { return nil }
        let left = person.netSen - (incoming ? sen : -sen)
        return left == 0 ? "Settled" : left > 0 ? "\(person.name) then owes you \(Money.format(left))" : "You then owe \(person.name) \(Money.format(-left))"
    }

    private func save() {
        if row == nil, case .failure(let error) = Money.parse(amountText) { return issue = FormIssue(.amount, message(for: error)) }
        guard let name = names.first else { return issue = FormIssue(.person, "Choose or type a name.") }
        do {
            if let debt { try repository.payBack(debtID: debt.id, amountSen: sen, date: date, accountID: accountID, transactionID: row?.id) }
            else { try repository.settleUp(with: name, incoming: incoming, amountSen: sen, date: date, accountID: accountID, transactionID: row?.id) }
            draft?.clear()
            if let onSaved { onSaved() }
            dismiss()
        } catch { issue = FormIssue(error, .person, .amount) }
    }
}
